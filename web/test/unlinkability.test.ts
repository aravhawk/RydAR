import assert from "node:assert/strict";
import { after, before, beforeEach, test } from "node:test";

process.env.PASS_CHALLENGE_SECRET = "s".repeat(32);
delete process.env.DATABASE_URL;
delete process.env.POSTGRES_URL;

const { default: app, useDatabaseForTests, clientDataHash, compactCells } = await import("../server.ts");
const { issueChallenge } = await import("../challenge.ts");
const { SECRET, assertion, freshDatabase, passFor, realCurveIds, register, softwareKey } = await import("./harness.ts");

const curves = realCurveIds(600);
let database: Awaited<ReturnType<typeof freshDatabase>>;
let counter = 0;

async function upload(key: ReturnType<typeof softwareKey>, passes: unknown[], ip: string) {
  const challenge = issueChallenge(SECRET);
  const payload = Buffer.from(JSON.stringify({ passes }));
  const signed = assertion(key.privateKey, clientDataHash(challenge, payload), ++counter);
  const response = await app.request("/api/pass", {
    method: "POST",
    headers: { "content-type": "application/json", "x-vercel-forwarded-for": ip },
    body: JSON.stringify({ key_id: key.keyId, assertion: signed.toString("base64"), challenge, payload: payload.toString("base64") }),
  });
  assert.equal(response.status, 200);
}

before(async () => {
  database = await freshDatabase();
  useDatabaseForTests(database.db);
});
after(() => useDatabaseForTests(undefined));
beforeEach(async () => {
  await database.pg.exec("DROP TABLE IF EXISTS passes, pass_cells, app_keys, batch_seen, rate_limits");
  useDatabaseForTests(database.db);
  counter = 0;
  await app.request("/api/health");
  await upload(softwareKey(), [passFor(curves[0])], "203.0.113.1").catch(() => undefined);
});

const rows = async (sql: string) => (await database.pg.query(sql)).rows as Array<Record<string, any>>;

test("the stored table has no id, serial, timestamp, key, or batch column", async () => {
  const columns = (await rows("SELECT column_name FROM information_schema.columns WHERE table_name = 'pass_cells' ORDER BY ordinal_position")).map((r) => r.column_name);
  assert.deepEqual(columns, ["curve_id", "direction", "hour_bucket", "speed_mph", "app_version", "day", "n"]);
  assert.equal((await rows("SELECT to_regclass('passes') AS t"))[0].t, null);
  const defaults = await rows("SELECT column_name FROM information_schema.columns WHERE table_name = 'pass_cells' AND (column_default IS NOT NULL OR is_identity = 'YES')");
  assert.deepEqual(defaults, []);
});

test("passes from two batches that land in the same cell are one counter, so the cell belongs to neither batch", async () => {
  const a = softwareKey();
  const b = softwareKey();
  await register(database.db, a);
  await register(database.db, b);
  await upload(a, [passFor(curves[0]), passFor(curves[1])], "198.51.100.1");
  await upload(b, [passFor(curves[0], { speed_band_mph: 31.6 }), passFor(curves[2])], "198.51.100.2");
  const shared = await rows(`SELECT n FROM pass_cells WHERE curve_id = '${curves[0]}'`);
  assert.deepEqual(shared.map((r) => r.n), [2], "31.5 and 31.6 mph both land in the 32 mph cell: two batches, one row");
});

test("after compaction, rows next to each other on disk are no more likely to share a batch than chance", async () => {
  const batches = 30;
  const size = 20;
  const key = softwareKey();
  await register(database.db, key);
  const all = realCurveIds(2_000).filter((_, i) => i % 3 === 0).slice(0, batches * size);
  let seed = 99;
  const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2 ** 32;
  for (let i = all.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [all[i], all[j]] = [all[j], all[i]];
  }
  const owner = new Map<string, number>();
  all.forEach((id, i) => owner.set(id, Math.floor(i / size)));
  const realRandom = Math.random;
  Math.random = () => 0.999;
  try {
    for (let b = 0; b < batches; b++) {
      await upload(key, all.slice(b * size, (b + 1) * size).map((id) => passFor(id)), `10.1.${b}.1`);
    }
  } finally {
    Math.random = realRandom;
  }
  const fraction = async () => {
    const order = (await rows("SELECT curve_id FROM pass_cells ORDER BY ctid")).map((r) => r.curve_id);
    assert.equal(order.length, batches * size);
    let same = 0;
    for (let i = 1; i < order.length; i++) if (owner.get(order[i]) === owner.get(order[i - 1])) same++;
    return same / (order.length - 1);
  };
  assert.ok((await fraction()) > 0.9, "before compaction a batch sits together");
  await compactCells(database.db);
  const after = await fraction();
  const chance = (size - 1) / (batches * size - 1);
  assert.ok(after < chance * 3, `after compaction ${after} vs chance ${chance}`);
});

test("before compaction rows sit in arrival order; compaction removes that", async () => {
  const key = softwareKey();
  await register(database.db, key);
  const wanted = [curves[5], curves[3], curves[4], curves[1], curves[2]];
  await upload(key, wanted.map((id) => passFor(id)), "198.51.100.30");
  const before = (await rows("SELECT curve_id FROM pass_cells ORDER BY ctid")).map((r) => r.curve_id);
  assert.equal(before.length, 5);
  await compactCells(database.db);
  const after = (await rows("SELECT curve_id FROM pass_cells ORDER BY ctid")).map((r) => r.curve_id);
  assert.deepEqual(after, [...wanted].sort());
});

test("compaction keeps every count", async () => {
  const key = softwareKey();
  await register(database.db, key);
  await upload(key, [passFor(curves[0]), passFor(curves[0]), passFor(curves[1])], "198.51.100.40");
  const sum = async () => (await rows("SELECT SUM(n)::int AS t FROM pass_cells"))[0].t;
  assert.equal(await sum(), 3);
  await compactCells(database.db);
  assert.equal(await sum(), 3);
});

test("speed is stored to the whole mph", async () => {
  const key = softwareKey();
  await register(database.db, key);
  await upload(key, [passFor(curves[0], { speed_band_mph: 44.7 }), passFor(curves[1], { speed_band_mph: 0.4 })], "198.51.100.50");
  const speeds = (await rows("SELECT speed_mph FROM pass_cells ORDER BY speed_mph")).map((r) => r.speed_mph);
  assert.deepEqual(speeds, [0, 45]);
});
