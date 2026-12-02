import assert from "node:assert/strict";
import test from "node:test";
import { GENERAL, runAutopack } from "../src/autopack.js";
import { isOfficialTurkish, officialTurkishTitle } from "../src/official-tr.js";

test("official Turkish list matches titles by normalized key and edition words only", () => {
  for (const title of [
    "The Witcher 3", "The Witcher 3: Wild Hunt", "THE WITCHER® 3: WILD HUNT – Complete Edition", "Witcher III",
    "The Witcher 3 (ek satırlar)", "Cyberpunk 2077", "Cyberpunk 2077: Phantom Liberty", "God of War",
    "God of War (2018)", "God of War Ragnarök", "God of War Ragnarok PS5", "Horizon Forbidden West Complete Edition",
    "The Last of Us Part I", "The Last of Us Part II Remastered", "Ghost of Tsushima Director's Cut",
    "Assassin's Creed Mirage", "EA SPORTS FC™ 25", "FC 26", "FIFA 23",
  ]) assert.ok(officialTurkishTitle(title), title);
  for (const title of [
    "God of War III", "God of War III Remastered", "Red Dead Redemption 2", "Grand Theft Auto VI",
    "Marvel's Spider-Man 2", "Elden Ring", "Assassin's Creed Valhalla", "The Witcher 2", "Horizon Zero Dawn",
    "Far Cry 6", "Ortak havuz (çeşitli oyunlar)", "", null,
  ]) assert.equal(officialTurkishTitle(title), null, String(title));
  assert.equal(isOfficialTurkish({ titleId: "ZAAB14811", game: null }), true);
  assert.equal(isOfficialTurkish({ titleId: "PPSA1", game: "Witcher 3" }), true);
  assert.equal(isOfficialTurkish({ titleId: null, gameKey: "witcher 3", games: ["The Witcher 3"] }), true);
  assert.equal(isOfficialTurkish({ titleId: GENERAL, game: null }), false);
  assert.equal(isOfficialTurkish({ titleId: "PPSA2", game: "Red Dead Redemption 2" }), false);
});

function planEnv({ packs, titleRows = [], votes = [], nameRows = [] }) {
  const stored = new Map([["index.json", JSON.stringify({ packs })]]);
  const queries = [];
  const env = {
    AI: { run: async () => { throw new Error("must not translate"); } },
    PACKS: {
      get: async (name) => name === "auto/known-keys.bin"
        ? { arrayBuffer: async () => new ArrayBuffer(8) }
        : stored.has(name) ? { text: async () => String(stored.get(name)) } : null,
      head: async (name) => stored.has(name) ? {} : null,
      put: async (name, value) => { stored.set(name, value); },
    },
    DB: {
      prepare: (sql) => ({
        bind: (...args) => ({
          all: async () => {
            queries.push({ sql, args });
            if (sql.includes("game_votes")) return { results: votes };
            if (sql.includes("GROUP BY game ")) return { results: nameRows };
            if (sql.includes("GROUP BY title_id")) return { results: titleRows };
            return { results: [] };
          },
          first: async () => ({ lines: 0 }),
        }),
      }),
    },
  };
  return { env, stored, queries };
}

test("night plan drops a listed auto pack of an official-Turkish game but keeps manual packs", async () => {
  const witcher = { id: "pool-zaab14811", title: "The Witcher 3", version: 1, auto: true, titleId: "ZAAB14811", entries: 304 };
  const manual = { id: "the-witcher-3", title: "The Witcher 3", version: 1, entries: 900 };
  const gta = { id: "pool-gta-6", title: "Grand Theft Auto VI (ek satırlar)", version: 3, auto: true, game: "gta 6" };
  const rdr = { id: "pool-rdr-2", title: "Red Dead Redemption 2 (ek satırlar)", version: 2, auto: true, game: "rdr 2" };
  const { env, stored } = planEnv({
    packs: [gta, rdr, manual, witcher],
    titleRows: [
      { title_id: "ZAAB14811", game: "The Witcher 3", lines: 304 },
      { title_id: "ZAAC22834", game: "The Witcher 3: Wild Hunt", lines: 400 },
      { title_id: "PPSA9", game: "Mafia: The Old Country", lines: 500 },
    ],
  });
  const plan = await runAutopack(env, new Date("2026-12-01T03:02:00Z"));
  assert.equal(plan.phase, "plan");
  const ids = JSON.parse(stored.get("index.json")).packs.map((p) => p.id);
  assert.deepEqual(ids, ["pool-gta-6", "pool-rdr-2", "the-witcher-3"]);
  const state = JSON.parse(stored.get("auto/state.json"));
  assert.deepEqual(state.queue.map((q) => q.titleId ?? q.gameKey), ["PPSA9"]);
  assert.equal(state.titles.some((t) => /witcher/i.test(t.game ?? "")), false);
});

test("named official-Turkish game gets no pack and its rows stay out of the general pack", async () => {
  const { env, stored, queries } = planEnv({
    packs: [],
    votes: [{ game_key: "witcher 3", installs: 6 }],
    nameRows: [{ game: "The Witcher 3", lines: 2000 }, { game: "Witcher 3 Wild Hunt", lines: 50 }],
  });
  const now = new Date("2026-12-01T03:02:00Z");
  await runAutopack(env, now);
  const state = JSON.parse(stored.get("auto/state.json"));
  assert.equal(state.queue.some((q) => q.gameKey === "witcher 3"), false);
  assert.deepEqual(state.officialGames, ["The Witcher 3", "Witcher 3 Wild Hunt"]);
  // Ortak paket sırasını zorla: genel iş, resmi Türkçe adların satırlarını sorgudan süzer.
  state.queue = [{ titleId: GENERAL, game: null, lines: 400 }];
  stored.set("auto/state.json", JSON.stringify(state));
  await runAutopack(env, now);
  const general = queries.find((q) => q.sql.includes("title_id IS NULL") && q.sql.includes("json_each"));
  assert.ok(general, "general query must exclude official-Turkish names");
  assert.deepEqual(JSON.parse(general.args[1]), ["The Witcher 3", "Witcher 3 Wild Hunt"]);
});

test("a stale queued job of an official-Turkish game never publishes a pack", async () => {
  const cache = { lines: Object.fromEntries(Array.from({ length: 400 }, (_, i) => {
    const key = (0x4000000000000000n + BigInt(i)).toString(16);
    return [key, { k: key, en: `Where is Ciri number ${i}?`, tr: `Ciri nerede ${i}?` }];
  })), skip: {}, fail: {}, passNight: "2026-12-01" };
  const { env, stored } = planEnv({ packs: [] });
  stored.set("auto/tr/ZAAB14811.json", JSON.stringify(cache));
  stored.set("auto/state.json", JSON.stringify({
    night: "2026-12-01", translated: 0, done: [], namedGames: [],
    queue: [{ titleId: "ZAAB14811", game: "The Witcher 3", lines: 304 }],
  }));
  const step = await runAutopack(env, new Date("2026-12-01T03:07:00Z"));
  assert.equal(step.phase, "build");
  assert.equal(step.built, false);
  assert.equal(step.official, true);
  assert.equal(stored.has("packs/pool-zaab14811.json.gz"), false);
  assert.deepEqual(JSON.parse(stored.get("index.json")).packs, []);
});
