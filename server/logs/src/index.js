// SPDX-License-Identifier: AGPL-3.0-only
// CouchSubs "Günlüğü gönder" (Cloudflare Worker + R2). GitHub hesabı olmayan kullanıcı günlüğünü uygulamadan tek dokunuşla
// gönderir, karşılığında kısa bir kod alır (CS-7F3K9Q); kodu X'te ya da GitHub'da yazar, biz günlüğü kodla indiririz.
//
// POST /v1/logs       : gövde gzip'li düz metin (Content-Type: application/gzip), sıkıştırılmış en çok 5 MB. Günlük
//                       uygulamada maskelenmiştir (LogShare). IP başına saatte en çok 5 yükleme. Yanıt 201 {"code"}.
// GET  /v1/logs/<kod> : yalnız `Authorization: Bearer <LOGS_ADMIN_TOKEN>` ile; gzip'li gövde aynen döner. Anahtarsız,
//                       yanlış anahtarlı ya da bilinmeyen kod 404 (uç var mı yok mu belli olmaz).
// Cron (günde bir)    : 30 günden eski günlükler ve eski IP sayaçları silinir (R2 yaşam döngüsü kuralına ek olarak).
// IP adresi saklanmaz: sayaç anahtarı IP'nin tuzlu SHA-256 özetinin ilk 16 karakteridir ve en geç iki saatte silinir.

export const MAX_BYTES = 5 * 1024 * 1024;
/** Açılmış günlüğün sınırı: gzip bombasına karşı (gerçek günlükler birkaç MB). */
export const MAX_INFLATED = 64 * 1024 * 1024;
export const HOURLY_LIMIT = 5;
export const KEEP_DAYS = 30;
/** Karışmayan harfler ve rakamlar: 0/O, 1/I/L yok. */
export const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export const CODE_LENGTH = 6;
export const CODE = /^CS-[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$/;
const TYPES = new Set(["application/gzip", "application/x-gzip"]);
const PLATFORMS = new Set(["windows", "mac", "ios", "android"]);

const json = (body, status = 200, extra = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", ...extra } });
const notFound = () => json({ error: "not_found" }, 404);

/** Rastgele kod: crypto ile, alfabe uzunluğuna göre reddederek (yanlılık yok). */
export function newCode(random = (n) => crypto.getRandomValues(new Uint8Array(n))) {
  const limit = 256 - (256 % ALPHABET.length);
  let out = "";
  while (out.length < CODE_LENGTH) {
    for (const byte of random(CODE_LENGTH * 2)) {
      if (byte >= limit) continue;
      out += ALPHABET[byte % ALPHABET.length];
      if (out.length === CODE_LENGTH) break;
    }
  }
  return `CS-${out}`;
}

/** Kullanıcının yazdığı kod: boşluk ve küçük harf tolere edilir ("cs-7f3k9q", "7F3K9Q"); geçersizse null. */
export function normalizeCode(value) {
  let t = String(value ?? "").trim().toUpperCase().replace(/\s+/g, "");
  if (!t.startsWith("CS-")) t = `CS-${t}`;
  return CODE.test(t) ? t : null;
}

export const objectKey = (code) => `logs/${code}.gz`;

/** Saat dilimi (UTC, "2026112914") ve bir sonraki saate kalan saniye. */
export function hourWindow(now) {
  const d = new Date(now);
  const hour = d.toISOString().slice(0, 13).replace(/[-T]/g, "");
  const next = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), d.getUTCHours() + 1);
  return { hour, retryAfter: Math.max(1, Math.ceil((next - now) / 1000)) };
}

async function ipDigest(ip, salt) {
  const data = new TextEncoder().encode(`${salt}\u001f${ip}`);
  const d = await crypto.subtle.digest("SHA-256", data);
  return [...new Uint8Array(d)].slice(0, 8).map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Gövde en çok `limit` bayt okunur; aşarsa null (büyük gövde belleğe alınmaz). */
export async function readCapped(stream, limit) {
  if (!stream) return new Uint8Array(0);
  const reader = stream.getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel().catch(() => {});
      return null;
    }
    parts.push(value);
  }
  const out = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.byteLength;
  }
  return out;
}

/** Geçerli gzip mi: sihirli baytlar ve sonuna kadar açılabiliyor mu (açılmış boyut sınırla). Açılmış boyutu ya da null döner. */
export async function inflatedSize(bytes, limit = MAX_INFLATED) {
  if (bytes.length < 18 || bytes[0] !== 0x1f || bytes[1] !== 0x8b || bytes[2] !== 8) return null;
  try {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
    const reader = stream.getReader();
    let size = 0;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) return size;
      size += value.byteLength;
      if (size > limit) {
        await reader.cancel().catch(() => {});
        return null;
      }
    }
  } catch {
    return null;
  }
}

function isAdmin(req, env) {
  const token = env.LOGS_ADMIN_TOKEN;
  if (!token) return false;
  const given = req.headers.get("authorization") || "";
  const expected = `Bearer ${token}`;
  if (given.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < given.length; i++) diff |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

const clean = (value, max) => String(value ?? "").replace(/[^\w .()+-]/g, "").slice(0, max);

async function upload(req, env, now) {
  const type = (req.headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
  if (!TYPES.has(type)) return json({ error: "unsupported_type" }, 415);
  const declared = Number(req.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > MAX_BYTES) return json({ error: "too_large", max: MAX_BYTES }, 413);

  const ip = req.headers.get("cf-connecting-ip") || "unknown";
  const { hour, retryAfter } = hourWindow(now);
  const rateKey = `rate/${hour}/${await ipDigest(ip, env.RATE_SALT || "couchsubs-logs")}`;
  const counter = await env.LOGS.get(rateKey);
  const used = counter ? Number(await counter.text()) || 0 : 0;
  if (used >= HOURLY_LIMIT) return json({ error: "rate_limited", retryAfter }, 429, { "retry-after": String(retryAfter) });

  const body = await readCapped(req.body, MAX_BYTES);
  if (body === null) return json({ error: "too_large", max: MAX_BYTES }, 413);
  const inflated = await inflatedSize(body);
  if (inflated === null) return json({ error: "bad_gzip" }, 400);

  // Sayaç yüklemeden önce artar: aynı anda gelen istekler de sınıra sayılır (sayaç kesin değil, kaba kesmedir).
  await env.LOGS.put(rateKey, String(used + 1));

  let code = null;
  for (let attempt = 0; attempt < 8 && !code; attempt++) {
    const candidate = newCode();
    if (!(await env.LOGS.head(objectKey(candidate)))) code = candidate;
  }
  if (!code) return json({ error: "busy" }, 503);
  const platform = clean(req.headers.get("x-couchsubs-platform"), 16).toLowerCase();
  await env.LOGS.put(objectKey(code), body, {
    httpMetadata: { contentType: "application/gzip" },
    customMetadata: {
      platform: PLATFORMS.has(platform) ? platform : "unknown",
      version: clean(req.headers.get("x-couchsubs-version"), 40),
      size: String(inflated),
      uploaded: new Date(now).toISOString(),
    },
  });
  console.log(JSON.stringify({ log: code, platform, bytes: body.length, inflated }));
  return json({ code }, 201);
}

async function download(code, req, env) {
  if (!isAdmin(req, env)) return notFound();
  const key = normalizeCode(code);
  if (!key) return notFound();
  const object = await env.LOGS.get(objectKey(key));
  if (!object) return notFound();
  const meta = object.customMetadata || {};
  return new Response(object.body, {
    headers: {
      "content-type": "application/gzip",
      "cache-control": "no-store",
      "x-couchsubs-platform": meta.platform || "",
      "x-couchsubs-version": meta.version || "",
      "x-couchsubs-uploaded": meta.uploaded || (object.uploaded ? new Date(object.uploaded).toISOString() : ""),
    },
  });
}

/** 30 günden eski günlükleri ve iki saatten eski IP sayaçlarını siler. Silinen sayısını döner. */
export async function cleanup(env, now = Date.now()) {
  let removed = 0;
  const sweep = async (prefix, maxAge) => {
    let cursor;
    do {
      const page = await env.LOGS.list({ prefix, cursor, limit: 1000 });
      const old = page.objects.filter((o) => now - new Date(o.uploaded).getTime() > maxAge).map((o) => o.key);
      if (old.length) {
        await env.LOGS.delete(old);
        removed += old.length;
      }
      cursor = page.truncated ? page.cursor : undefined;
    } while (cursor);
  };
  await sweep("logs/", KEEP_DAYS * 24 * 3600 * 1000);
  await sweep("rate/", 2 * 3600 * 1000);
  return removed;
}

export default {
  async fetch(req, env, ctx, now = Date.now()) {
    const { pathname } = new URL(req.url);
    if (pathname === "/v1/logs") {
      if (req.method !== "POST") return json({ error: "method" }, 405, { allow: "POST" });
      return upload(req, env, now);
    }
    const match = pathname.match(/^\/v1\/logs\/([^/]+)$/);
    if (match && req.method === "GET") return download(decodeURIComponent(match[1]), req, env);
    return notFound();
  },

  async scheduled(_event, env, ctx) {
    ctx.waitUntil(cleanup(env).then((removed) => console.log(JSON.stringify({ cleanup: removed }))));
  },
};
