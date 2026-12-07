import assert from "node:assert/strict";
import { after, before, beforeEach, test } from "node:test";
import { Bloom, bloomShape, expectedFalsePositiveRate } from "../bloom.ts";
import { curveKnown, isCurveIdShape, statesWithFilter, useFilterForTests } from "../curveindex.ts";
import { MANIFEST } from "../curve-index/manifest.ts";

process.env.PASS_CHALLENGE_SECRET = "s".repeat(32);
delete process.env.DATABASE_URL;

const { default: app, useDatabaseForTests, clientDataHash, parsePayload } = await import("../server.ts");
const { issueChallenge } = await import("../challenge.ts");
const { SECRET, assertion, freshDatabase, passFor, register, softwareKey } = await import("./harness.ts");

const ids = (state: string, count: number, offset = 0) => Array.from({ length: count }, (_, i) => `${state}-16-${1000 + Math.floor((i + offset) / 7)}-${(i + offset) % 7}`);

test("the manifest lists the states the pack pipeline has built, and only their codes are accepted", () => {
  assert.ok(Object.keys(MANIFEST.states).length >= 40);
  assert.equal(MANIFEST.states.AR, 77_144);
  assert.equal(isCurveIdShape("AL-16-1204-3"), true);
  assert.equal(isCurveIdShape("ZZ-16-1204-3"), false, "not a state");
  assert.equal(isCurveIdShape("al-16-1204-3"), false);
  assert.equal(isCurveIdShape("AL-0-1204-3"), false, "UTM zones are 1 to 60");
  assert.equal(isCurveIdShape("AL-61-1204-3"), false);
  assert.equal(isCurveIdShape("AL-16-1204"), false);
  assert.equal(isCurveIdShape("AL-16-1204-3\n"), false);
  assert.equal(isCurveIdShape("AL-16-١٢٠٤-3"), false);
  assert.equal(isCurveIdShape("AL-16-1234567890-3"), false);
  assert.equal(isCurveIdShape("007-2-3"), true, "Arkansas GIS ids still work");
  assert.equal(isCurveIdShape("002-2-3"), false);
  assert.equal(isCurveIdShape("__proto__-1-1-1"), false);
});

test("a Bloom filter never forgets an id and its measured false-positive rate matches the formula", () => {
  const n = 200_000;
  const p = 0.001;
  const filter = Bloom.sized(n, p);
  for (const id of ids("AL", n)) filter.add(id);
  for (const id of ids("AL", n).filter((_, i) => i % 97 === 0)) assert.equal(filter.has(id), true);
  let hits = 0;
  const probes = 400_000;
  for (const id of ids("AL", probes, n + 10_000)) if (filter.has(id)) hits++;
  const measured = hits / probes;
  const expected = expectedFalsePositiveRate(n, filter.m, filter.k);
  assert.ok(Math.abs(expected - p) / p < 0.1, "formula is near the target: " + expected);
  assert.ok(measured < p * 2, `measured ${measured}`);
  assert.deepEqual(Bloom.from(filter.serialize()).has(ids("AL", 1)[0]), true);
  assert.equal(Bloom.from(filter.serialize()).has("AL-16-9999999-0"), filter.has("AL-16-9999999-0"));
});

test("table sizes at the target rate for the whole manifest", () => {
  const totalBits = Object.values(MANIFEST.states).reduce((sum, n) => sum + bloomShape(n, 0.001).m, 0);
  assert.ok(totalBits / 8 / 1024 / 1024 < 12, "under 12 MiB for every state together");
});

test("a state with a filter accepts its curves and refuses invented ones; a state without one accepts on shape alone", async () => {
  const filter = Bloom.sized(1_000, 0.001);
  for (const id of ids("AL", 1_000)) filter.add(id);
  useFilterForTests("AL", filter);
  try {
    assert.equal(await curveKnown(ids("AL", 1)[0]), true);
    assert.equal(await curveKnown("AL-16-5000000-0"), false);
    assert.equal(await curveKnown("MO-16-5000000-0"), true, "no filter generated for MO yet: shape only");
    assert.equal(await curveKnown("ZZ-16-1-1"), false);
  } finally {
    useFilterForTests("AL", undefined);
  }
  assert.deepEqual(statesWithFilter(), []);
});

test("the API stores a real state curve and drops an invented one in the same batch", async () => {
  const { pg, db } = await freshDatabase();
  useDatabaseForTests(db);
  const filter = Bloom.sized(1_000, 0.0001);
  for (const id of ids("AL", 1_000)) filter.add(id);
  useFilterForTests("AL", filter);
  try {
    await app.request("/api/health");
    const key = softwareKey();
    const send = async (passes: unknown[], n: number) => {
      const challenge = issueChallenge(SECRET);
      const payload = Buffer.from(JSON.stringify({ passes }));
      const signed = assertion(key.privateKey, clientDataHash(challenge, payload), n);
      return app.request("/api/pass", {
        method: "POST",
        headers: { "content-type": "application/json", "x-vercel-forwarded-for": "203.0.113.9" },
        body: JSON.stringify({ key_id: key.keyId, assertion: signed.toString("base64"), challenge, payload: payload.toString("base64") }),
      });
    };
    assert.equal((await send([passFor(ids("AL", 1)[0])], 1)).status, 403);
    await register(db, key);
    const response = await send([passFor(ids("AL", 1)[0]), passFor("AL-16-5000000-0"), passFor("ZZ-16-1-1".replace("ZZ", "AL"))], 2).catch((e) => e);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { stored: 1 });
    assert.equal(parsePayload(Buffer.from(JSON.stringify({ passes: [passFor("ZZ-16-1-1")] }))), null);
    const stored = (await pg.query("SELECT curve_id FROM pass_cells")).rows as Array<{ curve_id: string }>;
    assert.deepEqual(stored.map((r) => r.curve_id), [ids("AL", 1)[0]]);
  } finally {
    useFilterForTests("AL", undefined);
    useDatabaseForTests(undefined);
  }
});
