// SPDX-License-Identifier: AGPL-3.0-only
// Resmi Türkçe altyazısı olan oyunlar: havuzdan bunlara kendiliğinden (auto) paket üretilmez, listede böyle bir paket
// varsa gecenin planında index.json'dan çıkarılır. Oyunun kendi Türkçesi varken onu yeniden Türkçeye çeviren paket
// listede yanlış görünür (The Witcher 3, pool-zaab14811). Elle hazırlanmış (auto olmayan) paketlere dokunulmaz.
//
// Eşleşme oyun adının anahtarıyla (src/games.js gameKey: küçük harf, aksansız, Roma rakamı sayıya, "the" atılır) ve
// isteğe bağlı oyun kimliğiyle (PS/Xbox title ID) yapılır. Adın sonundaki baskı sözcükleri ("Wild Hunt", "Complete
// Edition", "Director's Cut"…) eşleşmeyi bozmaz; başka bir oyunu ayıran sözcük (God of War III'teki "3") bozar.
// Yalnız resmi Türkçe altyazısı kesin bilinen oyunlar buraya girer.

import { EXTRA_SUFFIX, gameKey } from "./games.js";

/** keys: tam ad anahtarları; patterns: yıllık seriler için anahtar kalıbı; titleIds: oyun kimlikleri (büyük harf). */
export const OFFICIAL_TURKISH = Object.freeze([
  { name: "The Witcher 3", keys: ["witcher 3", "witcher 3 wild hunt"], titleIds: ["ZAAB14811"] },
  { name: "Cyberpunk 2077", keys: ["cyberpunk 2077", "cyberpunk 2077 phantom liberty"] },
  { name: "God of War (2018)", keys: ["god of war", "god of war 2018"] },
  { name: "God of War Ragnarök", keys: ["god of war ragnarok"] },
  { name: "Horizon Forbidden West", keys: ["horizon forbidden west", "horizon forbidden west burning shores"] },
  // gameKey tek "I"yı sayıya çevirmez.
  { name: "The Last of Us Part I", keys: ["last of us part 1", "last of us part i"] },
  { name: "The Last of Us Part II", keys: ["last of us part 2"] },
  { name: "Ghost of Tsushima", keys: ["ghost of tsushima"] },
  { name: "Assassin's Creed Mirage", keys: ["assassins creed mirage"] },
  // gameKey "EA SPORTS FC 25" → "fc 25", "FIFA 23" → "fifa 23".
  { name: "EA Sports FC / FIFA", keys: ["fc", "fifa"], patterns: [/^fc \d{2}$/, /^fifa \d{2}$/] },
]);

// Adın sonunda kalabilecek baskı/sürüm sözcükleri: bunlar başka bir oyun anlamına gelmez.
const EDITION_WORDS = new Set(("complete edition game of the year goty directors cut remastered remaster ultimate " +
  "deluxe digital standard definitive gold next gen ps4 ps5 pc enhanced legends").split(" "));

const keyIndex = new Map();
const idIndex = new Map();
for (const game of OFFICIAL_TURKISH) {
  for (const k of game.keys) keyIndex.set(k, game);
  for (const id of game.titleIds ?? []) idIndex.set(id.toUpperCase(), game);
}

function byKey(k) {
  if (!k) return null;
  const exact = keyIndex.get(k);
  if (exact) return exact;
  const pattern = OFFICIAL_TURKISH.find((g) => g.patterns?.some((p) => p.test(k)));
  if (pattern) return pattern;
  // "witcher 3 wild hunt complete edition" → en uzun eşleşen ön ek, kalanı yalnız baskı sözcükleri.
  // gameKey "PS5"i "ps 5" yapar; tek sözcük olarak bakılır ki çıplak "5" baskı sözcüğü sayılmasın.
  const words = k.replace(/\bps ([45])\b/g, "ps$1").split(" ");
  for (let n = words.length - 1; n > 0; n--) {
    const game = keyIndex.get(words.slice(0, n).join(" "));
    if (game) return words.slice(n).every((w) => EDITION_WORDS.has(w)) ? game : null;
  }
  return null;
}

/** Oyun adı (ya da gameKey) resmi Türkçesi olan bir oyunsa o kaydı, değilse null döner. */
export function officialTurkishTitle(title) {
  if (typeof title !== "string") return null;
  const plain = title.endsWith(EXTRA_SUFFIX) ? title.slice(0, -EXTRA_SUFFIX.length) : title;
  return byKey(gameKey(plain));
}

/** Gecenin işi ya da index.json'daki paket girdisi resmi Türkçesi olan bir oyuna mı ait? (titleId, game, gameKey,
 *  games, title alanlarından herhangi biri eşleşirse.) */
export function isOfficialTurkish(item) {
  if (!item || typeof item !== "object") return false;
  if (typeof item.titleId === "string" && idIndex.has(item.titleId.toUpperCase())) return true;
  const names = [item.game, item.gameKey, item.title, ...(Array.isArray(item.games) ? item.games : [])];
  return names.some((name) => officialTurkishTitle(name) !== null);
}
