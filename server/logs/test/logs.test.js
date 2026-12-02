// SPDX-License-Identifier: AGPL-3.0-only
// Ağ yok: R2 kovası bellekte taklit edilir. Çalıştırma: `npm test` (server/logs).

import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import worker, {
  ALPHABET, CODE, HOURLY_LIMIT, MAX_BYTES, cleanup, hourWindow, inflatedSize, newCode, normalizeCode, objectKey,
} from "../src/index.js";

function fakeR2() {
  const objects = new Map();
  const bucket = {
    objects,
    async put(key, value, options = {}) {
      const bytes = typeof value === "string" ? new TextEncoder().encode(value) : new Uint8Array(value);
      objects.set(key, { bytes, uploaded: options.uploaded ?? new Date(), customMetadata: options.customMetadata ?? {} });
    },
    async head(key) {
      return objects.has(key) ? { key } : null;
    },
    async get(key) {
      const o = objects.get(key);
      if (!o) return null;
      return {
        customMetadata: o.customMetadata,
        uploaded: o.uploaded,
        body: new Blob([o.bytes]).stream(),
        text: async () => new TextDecoder().decode(o.bytes),
      };
    },
    async list({ prefix }) {
      return {
        objects: [...objects].filter(([k]) => k.startsWith(prefix)).map(([key, o]) => ({ key, uploaded: o.uploaded })),
        truncated: false,
      };
    },
    async delete(keys) {
      for (const k of [].concat(keys)) objects.delete(k);
    },
  };
  return bucket;
}

const NOW = Date.UTC(2026, 10, 29, 14, 20, 0);
const env = (extra = {}) => ({ LOGS: fakeR2(), LOGS_ADMIN_TOKEN: "yonetici-anahtari", ...extra });
const gz = (text) => gzipSync(Buffer.from(text, "utf8"));

function post(body, headers = {}) {
  return new Request("https://logs.example/v1/logs", {
    method: "POST",
    body,
    headers: { "content-type": "application/gzip", "cf-connecting-ip": "203.0.113.9", "x-couchsubs-platform": "ios", ...headers },
  });
}

const get = (code, token) =>
  new Request(`https://logs.example/v1/logs/${code}`, { headers: token ? { authorization: `Bearer ${token}` } : {} });

test("kod CS- ve karışmayan alfabeden 6 karakter; yanlı değil", () => {
  for (let i = 0; i < 200; i++) assert.match(newCode(), CODE);
  assert.ok(!/[01ILO]/.test(ALPHABET));
  // 255 alfabe boyunun katı değil: sınırın üstündeki baytlar atlanır.
  const seq = [255, 250, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
  assert.equal(newCode(() => Uint8Array.from(seq)), `CS-${ALPHABET.slice(0, 6)}`);
});

test("kullanıcının yazdığı kod düzeltilir", () => {
  assert.equal(normalizeCode(" cs-7f3k9q "), "CS-7F3K9Q");
  assert.equal(normalizeCode("7F3K9Q"), "CS-7F3K9Q");
  assert.equal(normalizeCode("CS-7F3K0Q"), null);
  assert.equal(normalizeCode("../x"), null);
});

test("saat dilimi ve kalan süre", () => {
  assert.deepEqual(hourWindow(NOW), { hour: "2026112914", retryAfter: 40 * 60 });
});

test("gzip doğrulama: bozuk ve gzip olmayan gövde reddedilir", async () => {
  assert.equal(await inflatedSize(new Uint8Array(gz("merhaba günlük"))), Buffer.byteLength("merhaba günlük"));
  assert.equal(await inflatedSize(new TextEncoder().encode("düz metin, gzip değil, yeterince uzun")), null);
  const broken = new Uint8Array(gz("x".repeat(5000)));
  broken[20] ^= 0xff;
  assert.equal(await inflatedSize(broken), null);
  assert.equal(await inflatedSize(new Uint8Array(gz("a".repeat(2000))), 1000), null, "açılmış boyut sınırı");
});

test("yükleme kod döner, günlük anahtarla aynen indirilir", async () => {
  const e = env();
  const res = await worker.fetch(post(gz("[10:00] PS5 bağlandı\n"), { "x-couchsubs-version": "1.0.15" }), e, {}, NOW);
  assert.equal(res.status, 201);
  const { code } = await res.json();
  assert.match(code, CODE);
  const stored = e.LOGS.objects.get(objectKey(code));
  assert.equal(stored.customMetadata.platform, "ios");
  assert.equal(stored.customMetadata.version, "1.0.15");

  const down = await worker.fetch(get(code.toLowerCase(), "yonetici-anahtari"), e, {}, NOW);
  assert.equal(down.status, 200);
  assert.equal(down.headers.get("content-type"), "application/gzip");
  const { gunzipSync } = await import("node:zlib");
  assert.equal(gunzipSync(Buffer.from(await down.arrayBuffer())).toString("utf8"), "[10:00] PS5 bağlandı\n");
});

test("anahtarsız, yanlış anahtarlı ya da anahtarı kurulmamış indirme 404", async () => {
  const e = env();
  const { code } = await (await worker.fetch(post(gz("günlük")), e, {}, NOW)).json();
  assert.equal((await worker.fetch(get(code), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get(code, "yanlis"), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get(code, "yonetici-anahtari"), { ...e, LOGS_ADMIN_TOKEN: "" }, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(get("CS-AAAAAA", "yonetici-anahtari"), e, {}, NOW)).status, 404);
  assert.equal((await worker.fetch(new Request("https://logs.example/v1/other"), e, {}, NOW)).status, 404);
});

test("içerik türü, boyut ve gövde denetimi", async () => {
  const e = env();
  assert.equal((await worker.fetch(post(gz("x"), { "content-type": "text/plain" }), e, {}, NOW)).status, 415);
  assert.equal((await worker.fetch(post(new Uint8Array(MAX_BYTES + 1)), e, {}, NOW)).status, 413);
  assert.equal((await worker.fetch(post(new TextEncoder().encode("gzip olmayan bir gövde burada")), e, {}, NOW)).status, 400);
  assert.equal((await worker.fetch(new Request("https://logs.example/v1/logs"), e, {}, NOW)).status, 405);
  assert.equal([...e.LOGS.objects.keys()].filter((k) => k.startsWith("logs/")).length, 0);
});

test("IP başına saatte 5 yükleme; sonraki saatte yeniden açılır; IP açık yazılmaz", async () => {
  const e = env();
  for (let i = 0; i < HOURLY_LIMIT; i++) assert.equal((await worker.fetch(post(gz(`g${i}`)), e, {}, NOW)).status, 201);
  const limited = await worker.fetch(post(gz("fazla")), e, {}, NOW);
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get("retry-after"), String(40 * 60));
  assert.equal((await worker.fetch(post(gz("başka ip"), { "cf-connecting-ip": "198.51.100.7" }), e, {}, NOW)).status, 201);
  assert.equal((await worker.fetch(post(gz("yeni saat")), e, {}, NOW + 3600 * 1000)).status, 201);
  for (const key of e.LOGS.objects.keys()) assert.ok(!key.includes("203.0.113.9"), key);
});

test("temizlik 30 günden eski günlükleri ve eski sayaçları siler", async () => {
  const e = env();
  const day = 24 * 3600 * 1000;
  await e.LOGS.put("logs/CS-AAAAAA.gz", "x", { uploaded: new Date(NOW - 31 * day) });
  await e.LOGS.put("logs/CS-BBBBBB.gz", "x", { uploaded: new Date(NOW - 29 * day) });
  await e.LOGS.put("rate/2026112910/abc", "3", { uploaded: new Date(NOW - 4 * 3600 * 1000) });
  await e.LOGS.put("rate/2026112914/abc", "1", { uploaded: new Date(NOW - 60 * 1000) });
  assert.equal(await cleanup(e, NOW), 2);
  assert.deepEqual([...e.LOGS.objects.keys()].sort(), ["logs/CS-BBBBBB.gz", "rate/2026112914/abc"]);
});
