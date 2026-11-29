import assert from "node:assert/strict";
import { after, before, beforeEach, describe, test } from "node:test";

process.env.PASS_CHALLENGE_SECRET = "s".repeat(32);
delete process.env.DATABASE_URL;
delete process.env.POSTGRES_URL;

const { default: app, useDatabaseForTests, clientDataHash, pruneStale, screenPasses, MAX_BODY_BYTES, MAX_PASSES_PER_CURVE_PER_BATCH } =
  await import("../server.ts");
const { curveKnown } = await import("../curveindex.ts");
const { issueChallenge } = await import("../challenge.ts");
const { LIMITS } = await import("../ratelimit.ts");
const { SECRET, APP_ID, assertion, freshDatabase, passFor, realCurveIds, register, softwareKey } = await import("./harness.ts");

type Fresh = Awaited<ReturnType<typeof freshDatabase>>;
let database: Fresh;
let key: ReturnType<typeof softwareKey>;
let counter = 0;

const rows = async (sql: string, params: unknown[] = []) => (await database.pg.query(sql, params)).rows as Array<Record<string, any>>;

const total = async () => Number((await rows("SELECT COALESCE(SUM(n), 0)::int AS t FROM pass_cells"))[0].t);

function post(path: string, body: unknown, headers: Record<string, string> = {}) {
  return app.request(path, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

interface SendOptions {
  counter?: number;
  challenge?: string;
  ip?: string;
  headers?: Record<string, string>;
  appId?: string;
  as?: ReturnType<typeof softwareKey>;
}

function send(passes: unknown[], options: SendOptions = {}) {
  const signer = options.as ?? key;
  const challenge = options.challenge ?? issueChallenge(SECRET);
  const payload = Buffer.from(JSON.stringify({ passes }));
  const n = options.counter ?? ++counter;
  const signed = assertion(signer.privateKey, clientDataHash(challenge, payload), n, options.appId);
  return post(
    "/api/pass",
    { key_id: signer.keyId, assertion: signed.toString("base64"), challenge, payload: payload.toString("base64") },
    options.headers ?? { "x-vercel-forwarded-for": options.ip ?? "203.0.113.7" },
  );
}

const curves = realCurveIds(2_100);

before(async () => {
  database = await freshDatabase();
  useDatabaseForTests(database.db);
});
after(() => useDatabaseForTests(undefined));

beforeEach(async () => {
  await database.pg.exec("DROP TABLE IF EXISTS passes, pass_cells, app_keys, batch_seen, rate_limits");
  useDatabaseForTests(database.db);
  key = softwareKey();
  counter = 0;
  const ready = await app.request("/api/health");
  assert.equal(ready.status, 200);
  await send([passFor(curves[0])], { as: softwareKey() });
  counter = 0;
  await register(database.db, key);
});

describe("assertions and replay", () => {
  test("a signed batch is stored as day counts, and nothing links it to the key", async () => {
    const response = await send([passFor(curves[0]), passFor(curves[1], { direction: "SE" })]);
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { stored: 2 });
    const stored = await rows("SELECT * FROM pass_cells");
    assert.deepEqual(Object.keys(stored[0]).sort(), ["app_version", "curve_id", "day", "direction", "hour_bucket", "n", "speed_mph"]);
    for (const row of stored) {
      assert.equal(new Date(row.day).getTime() % 86_400_000, 0, "day is a date");
      assert.ok(!JSON.stringify(row).includes(key.keyHash));
    }
  });

  test("the same assertion cannot be replayed", async () => {
    const challenge = issueChallenge(SECRET);
    assert.equal((await send([passFor(curves[0])], { challenge, counter: 5 })).status, 200);
    assert.equal((await send([passFor(curves[0])], { challenge, counter: 5 })).status, 401);
    assert.equal((await send([passFor(curves[0])], { challenge, counter: 4 })).status, 401);
    assert.equal(await total(), 1);
  });

  test("two concurrent assertions with one counter store exactly one batch", async () => {
    const [a, b] = await Promise.all([
      send([passFor(curves[0])], { counter: 9 }),
      send([passFor(curves[1])], { counter: 9 }),
    ]);
    assert.deepEqual([a.status, b.status].sort(), [200, 409]);
    assert.equal(await total(), 1);
  });

  test("the same batch under a fresh assertion is stored once", async () => {
    const first = await send([passFor(curves[0])]);
    const again = await send([passFor(curves[0])]);
    assert.equal(first.status, 200);
    assert.equal(again.status, 200);
    assert.deepEqual(await again.json(), { stored: 0 });
    assert.equal(await total(), 1);
    assert.equal(Number((await rows("SELECT counter FROM app_keys WHERE key_hash = $1", [key.keyHash]))[0].counter), 2);
  });

  test("a stale, forged, or foreign challenge is refused", async () => {
    const old = issueChallenge(SECRET, Date.now() - 11 * 60_000);
    assert.equal((await send([passFor(curves[0])], { challenge: old })).status, 401);
    assert.equal((await send([passFor(curves[0])], { challenge: issueChallenge("t".repeat(32)) })).status, 401);
  });

  test("a signature made for another app id or another key is refused", async () => {
    assert.equal((await send([passFor(curves[0])], { appId: "ABCDEFGHIJ.com.example.other" })).status, 401);
    assert.equal((await send([passFor(curves[0])], { as: { ...softwareKey(), keyId: key.keyId, keyHash: key.keyHash } })).status, 401);
    assert.equal(await total(), 0);
  });

  test("an unregistered key gets 403 so the app registers again", async () => {
    assert.equal((await send([passFor(curves[0])], { as: softwareKey() })).status, 403);
  });
});

describe("what a pass may contain", () => {
  test("unknown curves are dropped; a batch of only unknown curves is refused", async () => {
    assert.equal(await curveKnown(curves[0]), true);
    assert.equal(await curveKnown("007-9999999-9999999"), false);
    const mixed = await send([passFor(curves[0]), passFor("007-9999999-9999999")]);
    assert.deepEqual(await mixed.json(), { stored: 1 });
    assert.equal((await send([passFor("007-9999999-9999999")])).status, 400);
  });

  test("one curve and direction counts at most MAX_PASSES_PER_CURVE_PER_BATCH times per batch", async () => {
    const flood = Array.from({ length: 400 }, () => passFor(curves[0]));
    assert.equal((await screenPasses(flood as never)).length, MAX_PASSES_PER_CURVE_PER_BATCH);
    const response = await send(flood);
    assert.deepEqual(await response.json(), { stored: MAX_PASSES_PER_CURVE_PER_BATCH });
  });

  test("values outside the contract are refused", async () => {
    const bad: Array<Record<string, unknown>> = [
      { speed_band_mph: -1 },
      { speed_band_mph: 151 },
      { speed_band_mph: "40" },
      { speed_band_mph: null },
      { hour_bucket: 24 },
      { hour_bucket: 1.5 },
      { direction: "up" },
      { app_version: "1.0'; DROP TABLE passes;--" },
      { app_version: "" },
      { app_version: "9".repeat(33) },
      { curve_id: "002-1-1" },
      { curve_id: "007-1-1\n" },
      { curve_id: "007-１-1" },
    ];
    for (const change of bad) {
      assert.equal((await send([passFor(curves[0], change)])).status, 400, JSON.stringify(change));
    }
    assert.equal(await total(), 0);
  });
});

describe("rate limits", () => {
  test("a network address gets a burst, then 429 with Retry-After; others are unaffected", async () => {
    const outcomes: number[] = [];
    for (let i = 0; i < LIMITS.ipRequests.capacity + 3; i++) {
      outcomes.push((await send([passFor(curves[0])], { ip: "198.51.100.9", as: softwareKey() })).status);
    }
    assert.deepEqual(outcomes.slice(0, LIMITS.ipRequests.capacity).filter((s) => s !== 403), []);
    assert.deepEqual(outcomes.slice(LIMITS.ipRequests.capacity), [429, 429, 429]);
    const limited = await send([passFor(curves[0])], { ip: "198.51.100.9" });
    assert.equal(limited.status, 429);
    assert.equal(limited.headers.get("retry-after"), "10");
    assert.equal((await send([passFor(curves[0])], { ip: "198.51.100.10" })).status, 200);
  });

  test("a client cannot pick its bucket with X-Forwarded-For", async () => {
    const statuses: number[] = [];
    for (let i = 0; i < LIMITS.ipRequests.capacity + 2; i++) {
      const headers = { "x-forwarded-for": `10.${i}.0.1, 192.0.2.50` };
      statuses.push((await send([passFor(curves[0])], { headers, as: softwareKey() })).status);
    }
    assert.deepEqual(statuses.slice(-2), [429, 429]);
  });

  test("buckets never hold an IP address or a key hash, and rows are keyed by a daily HMAC", async () => {
    await send([passFor(curves[0])], { ip: "203.0.113.77" });
    const stored = await rows("SELECT bucket FROM rate_limits");
    assert.ok(stored.length >= 2);
    const text = JSON.stringify(stored);
    assert.ok(!text.includes("203.0.113.77"));
    assert.ok(!text.includes(key.keyHash));
    for (const row of stored) assert.match(row.bucket, /^(ip-pass|key-passes):[A-Za-z0-9_-]{22}$/);
  });

  test("a key can add 5,000 passes a day, no more, and a refused batch moves no counter", async () => {
    let n = 0;
    const batch = () => curves.slice(0, 2_000).map((id) => passFor(id, { speed_band_mph: 10 + ++n / 10_000 }));
    assert.equal((await send(batch())).status, 200);
    assert.equal((await send(batch())).status, 200);
    const before = (await rows("SELECT counter FROM app_keys WHERE key_hash = $1", [key.keyHash]))[0].counter;
    const refused = await send(batch());
    assert.equal(refused.status, 429);
    assert.equal((await rows("SELECT counter FROM app_keys WHERE key_hash = $1", [key.keyHash]))[0].counter, before);
    assert.equal(await total(), 4_000);
    const smaller = await send(curves.slice(0, 900).map((id) => passFor(id, { speed_band_mph: 99 })));
    assert.equal(smaller.status, 200);
  });

  test("another key is unaffected by the first key's budget", async () => {
    const other = softwareKey();
    await register(database.db, other);
    for (let i = 0; i < 3; i++) await send(curves.slice(0, 2_000).map((id) => passFor(id, { speed_band_mph: 20 + i })));
    assert.equal((await send([passFor(curves[0])], { as: other })).status, 200);
  });
});

describe("transport and errors", () => {
  test("API responses carry security headers and no CORS grant", async () => {
    for (const response of [
      await app.request("/api/challenge"),
      await app.request("/api/export/benton.csv"),
      await post("/api/pass", "{}"),
      await app.request("/api/pass", { method: "OPTIONS", headers: { origin: "https://evil.example", "access-control-request-method": "POST" } }),
    ]) {
      assert.equal(response.headers.get("x-content-type-options"), "nosniff");
      assert.equal(response.headers.get("referrer-policy"), "no-referrer");
      assert.match(response.headers.get("content-security-policy") ?? "", /default-src 'none'/);
      assert.equal(response.headers.get("access-control-allow-origin"), null);
    }
  });

  test("posts must be JSON", async () => {
    const response = await app.request("/api/pass", { method: "POST", headers: { "content-type": "text/plain" }, body: "{}" });
    assert.equal(response.status, 415);
  });

  test("a body over the limit is cut off while streaming, even without Content-Length", async () => {
    const chunk = new Uint8Array(64 * 1024).fill(120);
    let sent = 0;
    const body = new ReadableStream({
      pull(controller) {
        if (sent > MAX_BODY_BYTES * 4) return controller.close();
        sent += chunk.length;
        controller.enqueue(chunk);
      },
    });
    const response = await app.request("/api/pass", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body,
      duplex: "half",
    } as RequestInit);
    assert.equal(response.status, 413);
    assert.ok(sent <= MAX_BODY_BYTES + 2 * chunk.length, "stopped reading soon after the limit: " + sent);
  });

  test("a database failure answers with a bare 500 and leaks nothing", async () => {
    const secretish = "postgres://user:hunter2@db.internal/rydar";
    useDatabaseForTests({
      async query() {
        throw new Error(`connection to ${secretish} refused`);
      },
    });
    const logged: unknown[][] = [];
    const original = console.error;
    console.error = (...args: unknown[]) => void logged.push(args);
    try {
      const response = await send([passFor(curves[0])]);
      assert.equal(response.status, 500);
      const text = await response.text();
      assert.equal(text, '{"error":"server error"}');
      assert.ok(!JSON.stringify(logged).includes("hunter2"));
    } finally {
      console.error = original;
    }
  });

  test("the service refuses uploads with a short challenge secret", async () => {
    process.env.PASS_CHALLENGE_SECRET = "short";
    try {
      assert.equal((await app.request("/api/challenge")).status, 503);
      assert.equal((await send([passFor(curves[0])])).status, 503);
    } finally {
      process.env.PASS_CHALLENGE_SECRET = SECRET;
    }
  });
});

describe("export and housekeeping", () => {
  test("export counts per curve, is cacheable, and is rate limited per address", async () => {
    await send([passFor(curves[0]), passFor(curves[0], { hour_bucket: 10 }), passFor(curves[0], { hour_bucket: 10, speed_band_mph: 40 }), passFor(curves[1])]);
    assert.equal(curves[0].slice(0, 3), "101");
    const response = await app.request("/api/export/newton.csv", { headers: { "x-vercel-forwarded-for": "192.0.2.1" } });
    assert.equal(response.status, 200);
    assert.match(response.headers.get("cache-control") ?? "", /s-maxage=300/);
    assert.equal(await response.text(), `curve_id,n,hour_buckets\n${curves[0]},3,2\n`);
    let limited = 0;
    for (let i = 0; i < LIMITS.ipExports.capacity + 5; i++) {
      const next = await app.request("/api/export/newton.csv", { headers: { "x-vercel-forwarded-for": "192.0.2.1" } });
      if (next.status === 429) limited++;
    }
    assert.ok(limited >= 5);
  });

  test("hostile county names never reach the database", async () => {
    await send([passFor(curves[0])]);
    for (const name of ["benton'; DROP TABLE passes;--", "constructor", "__proto__", "%", "benton%", "..%2f..%2fetc", "%E0%A4%A", "toString"]) {
      const response = await app.request(`/api/export/${name}`);
      assert.equal(response.status, 404, name);
    }
    assert.equal(await total(), 1);
  });

  test("idle keys, old batch tags, and old rate buckets are deleted; fresh ones stay", async () => {
    await database.db.query(`INSERT INTO app_keys (key_hash, public_key, seen_on) VALUES ('old', 'k', current_date - 181), ('fresh', 'k', current_date - 179)`);
    await database.db.query(`INSERT INTO batch_seen (tag, seen_on) VALUES ('old', current_date - 16), ('fresh', current_date - 14)`);
    await database.db.query(`INSERT INTO rate_limits (bucket, tokens, updated_at) VALUES ('old', 1, now() - interval '3 days'), ('fresh', 1, now() - interval '1 day')`);
    await pruneStale(database.db);
    assert.deepEqual((await rows("SELECT key_hash FROM app_keys WHERE key_hash IN ('old','fresh')")).map((r) => r.key_hash), ["fresh"]);
    assert.deepEqual((await rows("SELECT tag FROM batch_seen")).map((r) => r.tag), ["fresh"]);
    assert.deepEqual((await rows("SELECT bucket FROM rate_limits WHERE bucket IN ('old','fresh')")).map((r) => r.bucket), ["fresh"]);
  });

  test("key last-use is kept to the week, not the day", async () => {
    await send([passFor(curves[0])]);
    const [row] = await rows("SELECT extract(isodow FROM seen_on)::int AS dow FROM app_keys WHERE key_hash = $1", [key.keyHash]);
    assert.equal(row.dow, 1);
  });

  test("the schema can be applied again on a database that already has it, without touching the data", async () => {
    await send([passFor(curves[0])]);
    useDatabaseForTests(database.db);
    assert.equal((await send([passFor(curves[1])])).status, 200);
    assert.equal(await total(), 2);
  });

  test("an old one-row-per-pass table is folded into day counts and dropped", async () => {
    await database.pg.exec("DROP TABLE pass_cells");
    await database.pg.exec("CREATE TABLE passes (id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, curve_id TEXT NOT NULL, direction TEXT NOT NULL, speed_band_mph DOUBLE PRECISION NOT NULL, hour_bucket INTEGER NOT NULL, app_version TEXT NOT NULL, created_at TIMESTAMPTZ NOT NULL DEFAULT now())");
    await database.pg.exec(`INSERT INTO passes (curve_id, direction, speed_band_mph, hour_bucket, app_version, created_at) VALUES
      ('${curves[0]}', 'N', 31.2, 9, '1.0.0', '2026-11-01 00:00:00+00'),
      ('${curves[0]}', 'N', 30.9, 9, '1.0.0', '2026-11-01 00:00:00+00'),
      ('${curves[1]}', 'S', 55, 14, '1.0.0', '2026-11-02 00:00:00+00')`);
    useDatabaseForTests(database.db);
    assert.equal((await send([passFor(curves[0])])).status, 200);
    assert.equal(await total(), 4);
    const old = await rows("SELECT n FROM pass_cells WHERE day = '2026-11-01'");
    assert.deepEqual(old.map((r) => r.n), [2]);
    assert.equal((await rows("SELECT to_regclass('passes') AS t"))[0].t, null);
  });

  test("the stored key hash is not the key id the app sends", async () => {
    const stored = await rows("SELECT key_hash FROM app_keys WHERE key_hash = $1", [key.keyHash]);
    assert.equal(stored.length, 1);
    assert.notEqual(stored[0].key_hash, Buffer.from(key.keyId, "base64").toString("hex"));
  });
});
