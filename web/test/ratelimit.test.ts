import assert from "node:assert/strict";
import { test } from "node:test";
import { LIMITS, bucketName, clientAddress, memoryStore, postgresStore } from "../ratelimit.ts";
import { freshDatabase } from "./harness.ts";

const headers = (values: Record<string, string>) => ({ get: (name: string) => values[name.toLowerCase()] ?? null });

test("a bucket holds its capacity, refuses without spending, and refills with time", async () => {
  let now = 0;
  const store = memoryStore(() => now);
  const rule = { capacity: 3, refillPerSecond: 0.5 };
  assert.deepEqual([await store.take("a", 1, rule), await store.take("a", 1, rule), await store.take("a", 1, rule), await store.take("a", 1, rule)], [true, true, true, false]);
  now += 1_000;
  assert.equal(await store.take("a", 1, rule), false, "half a token is not enough");
  now += 1_000;
  assert.equal(await store.take("a", 1, rule), true);
  now += 3_600_000;
  assert.equal(await store.take("a", 3, rule), true, "refill stops at capacity");
  assert.equal(await store.take("a", 1, rule), false);
  assert.equal(await store.take("a", 4, rule), false, "a cost above capacity never succeeds");
  assert.equal(await store.take("b", 1, rule), true, "buckets are independent");
});

test("the Postgres bucket makes the same decisions as the in-memory one", async () => {
  const { pg, db } = await freshDatabase();
  await pg.exec("CREATE TABLE rate_limits (bucket TEXT PRIMARY KEY, tokens DOUBLE PRECISION NOT NULL, updated_at TIMESTAMPTZ NOT NULL DEFAULT now())");
  const sql = postgresStore(db.query);
  const memory = memoryStore(() => 0);
  const rule = { capacity: 5, refillPerSecond: 0 };
  const costs = [1, 2, 1, 3, 1, 1, 5, 1];
  const fromSql: boolean[] = [];
  const fromMemory: boolean[] = [];
  for (const cost of costs) {
    fromSql.push(await sql.take("x", cost, rule));
    fromMemory.push(await memory.take("x", cost, rule));
  }
  assert.deepEqual(fromSql, fromMemory);
  assert.deepEqual(fromSql, [true, true, true, false, true, false, false, false]);
});

test("the Postgres bucket refills from the database clock, and concurrent takes never overspend", async () => {
  const { pg, db } = await freshDatabase();
  await pg.exec("CREATE TABLE rate_limits (bucket TEXT PRIMARY KEY, tokens DOUBLE PRECISION NOT NULL, updated_at TIMESTAMPTZ NOT NULL DEFAULT now())");
  const sql = postgresStore(db.query);
  const rule = { capacity: 10, refillPerSecond: 0 };
  const results = await Promise.all(Array.from({ length: 40 }, () => sql.take("race", 1, rule)));
  assert.equal(results.filter(Boolean).length, 10);
  const fast = { capacity: 1, refillPerSecond: 5 };
  assert.equal(await sql.take("slow", 1, fast), true);
  assert.equal(await sql.take("slow", 1, fast), false);
  await new Promise((resolve) => setTimeout(resolve, 300));
  assert.equal(await sql.take("slow", 1, fast), true);
});

test("bucket names are keyed, per kind, and change every UTC day", () => {
  const secret = "k".repeat(32);
  const day1 = new Date("2026-11-28T10:00:00Z");
  const name = bucketName(secret, "ip", "203.0.113.5", day1);
  assert.match(name, /^ip:[A-Za-z0-9_-]{22}$/);
  assert.equal(name, bucketName(secret, "ip", "203.0.113.5", new Date("2026-11-28T23:59:59Z")));
  assert.notEqual(name, bucketName(secret, "ip", "203.0.113.5", new Date("2026-11-29T00:00:01Z")));
  assert.notEqual(name, bucketName("j".repeat(32), "ip", "203.0.113.5", day1));
  assert.notEqual(name.slice(3), bucketName(secret, "key", "203.0.113.5", day1).slice(4));
  assert.ok(!name.includes("203"));
});

test("the client address comes from the platform header and IPv6 is grouped by /64", () => {
  assert.equal(clientAddress(headers({ "x-vercel-forwarded-for": "198.51.100.4, 10.0.0.1", "x-forwarded-for": "6.6.6.6" })), "198.51.100.4");
  assert.equal(clientAddress(headers({ "x-real-ip": "198.51.100.5" })), "198.51.100.5");
  assert.equal(clientAddress(headers({ "x-forwarded-for": "6.6.6.6, 198.51.100.6" })), "198.51.100.6");
  assert.equal(clientAddress(headers({})), "unknown");
  assert.equal(clientAddress(headers({ "x-real-ip": "2001:db8:1:2:aaaa:bbbb:cccc:dddd" })), "2001:db8:1:2");
  assert.equal(clientAddress(headers({ "x-real-ip": "2001:db8::1" })), "2001:db8:0:0");
  assert.equal(clientAddress(headers({ "x-real-ip": "2001:DB8:1:2::9" })), "2001:db8:1:2");
});

test("the limits are the documented ones", () => {
  assert.equal(LIMITS.keyPasses.capacity, 5_000);
  assert.ok(Math.abs(LIMITS.keyPasses.refillPerSecond * 86_400 - 5_000) < 1e-6);
});
