import { createHmac } from "node:crypto";
import { neon } from "@neondatabase/serverless";
import { Hono, type Context } from "hono";
import { AttestationError, sha256, verifyAssertion, verifyAttestation } from "./appattest.js";
import { checkChallenge, issueChallenge } from "./challenge.js";
import { CURVE_IDS_BY_COUNTY } from "./curve-ids.js";
import {
  LIMITS,
  RATE_LIMIT_SCHEMA,
  bucketName,
  clientAddress,
  deleteStaleBuckets,
  postgresStore,
  type LimitRule,
} from "./ratelimit.js";

const app = new Hono();

const COUNTY_FIPS: Record<string, string> = {
  arkansas: "001", ashley: "003", baxter: "005", benton: "007", boone: "009",
  bradley: "011", calhoun: "013", carroll: "015", chicot: "017", clark: "019",
  clay: "021", cleburne: "023", cleveland: "025", columbia: "027", conway: "029",
  craighead: "031", crawford: "033", crittenden: "035", cross: "037", dallas: "039",
  desha: "041", drew: "043", faulkner: "045", franklin: "047", fulton: "049",
  garland: "051", grant: "053", greene: "055", hempstead: "057", "hot spring": "059",
  howard: "061", independence: "063", izard: "065", jackson: "067", jefferson: "069",
  johnson: "071", lafayette: "073", lawrence: "075", lee: "077", lincoln: "079",
  "little river": "081", logan: "083", lonoke: "085", madison: "087", marion: "089",
  miller: "091", mississippi: "093", monroe: "095", montgomery: "097", nevada: "099",
  newton: "101", ouachita: "103", perry: "105", phillips: "107", pike: "109",
  poinsett: "111", polk: "113", pope: "115", prairie: "117", pulaski: "119",
  randolph: "121", "st. francis": "123", saline: "125", scott: "127", searcy: "129",
  sebastian: "131", sevier: "133", sharp: "135", stone: "137", union: "139",
  "van buren": "141", washington: "143", white: "145", woodruff: "147", yell: "149",
};

const DIRECTIONS = new Set(["N", "NE", "E", "SE", "S", "SW", "W", "NW"]);

const CURVE_ID = /^(\d{3})-\d{1,7}-\d{1,7}$/;
const APP_VERSION = /^[0-9A-Za-z.+-]{1,32}$/;

export interface PassBody {
  curve_id: string;
  direction: string;
  speed_band_mph: number;
  hour_bucket: number;
  app_version: string;
}

function countyPrefix(county: string): string | null {
  const name = county.toLowerCase().replace(/-/g, " ");
  // Own keys only: "constructor" and "__proto__" are not counties.
  return Object.hasOwn(COUNTY_FIPS, name) ? `${COUNTY_FIPS[name]}-` : null;
}

function isArkansasCurveID(id: string): boolean {
  const county = Number(id.slice(0, 3));
  return county >= 1 && county <= 149 && county % 2 === 1;
}

function isPass(value: unknown): value is PassBody {
  if (typeof value !== "object" || value === null) return false;
  const row = value as Record<string, unknown>;
  return (
    typeof row.curve_id === "string" &&
    CURVE_ID.test(row.curve_id) &&
    isArkansasCurveID(row.curve_id) &&
    typeof row.direction === "string" &&
    DIRECTIONS.has(row.direction) &&
    typeof row.speed_band_mph === "number" &&
    Number.isFinite(row.speed_band_mph) &&
    row.speed_band_mph >= 0 &&
    row.speed_band_mph <= 150 &&
    Number.isInteger(row.hour_bucket) &&
    (row.hour_bucket as number) >= 0 &&
    (row.hour_bucket as number) <= 23 &&
    typeof row.app_version === "string" &&
    APP_VERSION.test(row.app_version)
  );
}

type Db = { query(text: string, params?: unknown[]): Promise<unknown> };

let testDatabase: Db | null | undefined;

function database(): Db | null {
  if (testDatabase !== undefined) return testDatabase;
  const url = process.env.DATABASE_URL ?? process.env.POSTGRES_URL;
  if (!url) return null;
  return neon(url);
}

/** Tests swap in an in-process Postgres. Pass undefined to go back to DATABASE_URL. */
export function useDatabaseForTests(db: Db | null | undefined): void {
  testDatabase = db;
  schemaReady = null;
}

let schemaReady: Promise<void> | null = null;

function ensureSchema(sql: Db): Promise<void> {
  schemaReady ??= (async () => {
    try {
      // Passes are stored as counts, never as rows: one row per distinct (curve, direction, hour,
      // whole-mph speed, app version, day), with how many passes fell in that cell. A cell is
      // filled by every batch that day, so no row belongs to one trip and there is no row order,
      // id, or timestamp finer than a day for a reader to group rows by.
      await sql.query(`
        CREATE TABLE IF NOT EXISTS pass_cells (
          curve_id TEXT NOT NULL,
          direction TEXT NOT NULL,
          hour_bucket INTEGER NOT NULL,
          speed_mph INTEGER NOT NULL,
          app_version TEXT NOT NULL,
          day DATE NOT NULL,
          n INTEGER NOT NULL CHECK (n > 0),
          PRIMARY KEY (curve_id, direction, hour_bucket, speed_mph, app_version, day)
        )
      `);
      await sql.query(`CREATE INDEX IF NOT EXISTS pass_cells_curve ON pass_cells (curve_id)`);
      // The earlier one-row-per-pass table, if this database has it: folded into cells and emptied
      // by one statement (atomic), then dropped, so old rows lose their batch adjacency too.
      await sql.query(`
        DO $$ BEGIN
          IF to_regclass('passes') IS NOT NULL THEN
            WITH moved AS (DELETE FROM passes RETURNING curve_id, direction, hour_bucket, speed_band_mph, app_version, created_at)
            INSERT INTO pass_cells (curve_id, direction, hour_bucket, speed_mph, app_version, day, n)
            SELECT curve_id, direction, hour_bucket, round(speed_band_mph)::int, app_version,
                   (created_at AT TIME ZONE 'UTC')::date, count(*)::int
            FROM moved GROUP BY 1, 2, 3, 4, 5, 6
            ON CONFLICT (curve_id, direction, hour_bucket, speed_mph, app_version, day)
              DO UPDATE SET n = pass_cells.n + EXCLUDED.n;
            DROP TABLE passes;
          END IF;
        END $$
      `);
      // One row per registered App Attest key (one per app install). Holds a hash of the key id,
      // its public key, the last assertion counter, and the week it was last used. Passes never
      // reference it. Rows unused for KEY_IDLE_DAYS are deleted; that phone then registers again.
      await sql.query(`
        CREATE TABLE IF NOT EXISTS app_keys (
          key_hash TEXT PRIMARY KEY,
          public_key TEXT NOT NULL,
          counter BIGINT NOT NULL DEFAULT 0,
          seen_on DATE NOT NULL DEFAULT current_date
        )
      `);
      // Keyed fingerprints of batches already stored, so a retry after a lost reply is not counted twice.
      await sql.query(`
        CREATE TABLE IF NOT EXISTS batch_seen (
          tag TEXT PRIMARY KEY,
          seen_on DATE NOT NULL DEFAULT current_date
        )
      `);
      for (const statement of RATE_LIMIT_SCHEMA) await sql.query(statement);
    } catch (error) {
      schemaReady = null;
      throw error;
    }
  })();
  return schemaReady;
}

app.get("/api/health", (c) => c.json({ ok: true }));

/** Real trips stay far below these. They only stop abuse. */
export const MAX_BODY_BYTES = 512 * 1024;
export const MAX_PASSES_PER_BATCH = 2_000;
/** A trip passes one curve in one direction a handful of times. More than this is skew, so the extras are dropped. */
export const MAX_PASSES_PER_CURVE_PER_BATCH = 25;
/** Idle keys are deleted after this many days; last use is kept to the week. */
export const KEY_IDLE_DAYS = 180;
/** The public export leaves out a curve until this many passes are stored for it. */
export const MIN_EXPORT_PASSES = 3;
/** The phone retries a batch for 14 days at most. */
export const BATCH_SEEN_DAYS = 15;
const PASS_PREFIX = "rydar-pass-v1\n";
const ATTEST_PREFIX = "rydar-attest-v1\n";
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;

function challengeSecret(): string | null {
  const secret = process.env.PASS_CHALLENGE_SECRET ?? "";
  return secret.length >= 32 ? secret : null;
}

function appId(): string {
  return process.env.APP_ATTEST_APP_ID ?? "XLR6H6DKHH.org.rydar.app";
}

function isBase64(value: unknown, maxLength: number): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= maxLength && BASE64.test(value);
}

function isKeyId(value: unknown): value is string {
  return isBase64(value, 44) && Buffer.from(value, "base64").length === 32;
}

function isChallengeShaped(value: unknown): value is string {
  return typeof value === "string" && value.length <= 128;
}

interface Registration {
  key_id: string;
  attestation: string;
  challenge: string;
}

export function isRegistration(value: unknown): value is Registration {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return false;
  const row = value as Record<string, unknown>;
  return isKeyId(row.key_id) && isBase64(row.attestation, 64 * 1024) && isChallengeShaped(row.challenge);
}

interface SignedBatch {
  key_id: string;
  assertion: string;
  challenge: string;
  payload: string;
}

export function isSignedBatch(value: unknown): value is SignedBatch {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return false;
  const row = value as Record<string, unknown>;
  return (
    isKeyId(row.key_id) &&
    isBase64(row.assertion, 4 * 1024) &&
    isChallengeShaped(row.challenge) &&
    isBase64(row.payload, MAX_BODY_BYTES)
  );
}

/** The batch the app signed: `{"passes":[...]}` with 1 to MAX_PASSES_PER_BATCH valid passes. */
export function parsePayload(bytes: Buffer): PassBody[] | null {
  let value: unknown;
  try {
    value = JSON.parse(bytes.toString("utf8"));
  } catch {
    return null;
  }
  if (typeof value !== "object" || value === null) return null;
  const passes = (value as Record<string, unknown>).passes;
  if (!Array.isArray(passes) || passes.length < 1 || passes.length > MAX_PASSES_PER_BATCH) return null;
  return passes.every(isPass) ? (passes as PassBody[]) : null;
}

let curveIndex: Map<string, Set<string>> | null = null;

/** True when the phone ships this curve (the ids in curve-ids.ts come from curves.sqlite). */
export function curveExists(id: string): boolean {
  if (!curveIndex) {
    curveIndex = new Map(
      Object.entries(CURVE_IDS_BY_COUNTY).map(([county, ids]) => [county, new Set(ids.split(","))]),
    );
  }
  return curveIndex.get(id.slice(0, 3))?.has(id.slice(4)) ?? false;
}

/** Drops passes for curves that do not exist, then keeps at most MAX_PASSES_PER_CURVE_PER_BATCH per curve and direction. */
export function screenPasses(passes: PassBody[]): PassBody[] {
  const seen = new Map<string, number>();
  return passes.filter((pass) => {
    if (!curveExists(pass.curve_id)) return false;
    const slot = `${pass.curve_id}|${pass.direction}`;
    const count = (seen.get(slot) ?? 0) + 1;
    seen.set(slot, count);
    return count <= MAX_PASSES_PER_CURVE_PER_BATCH;
  });
}

/** What the app signs for a trip: SHA-256 of the prefix, the challenge, a newline, then the payload bytes. */
export function clientDataHash(challenge: string, payload: Buffer): Buffer {
  return sha256(Buffer.concat([Buffer.from(`${PASS_PREFIX}${challenge}\n`, "utf8"), payload]));
}

/** What the app signs when it registers a key. */
export function registrationHash(challenge: string): Buffer {
  return sha256(Buffer.from(`${ATTEST_PREFIX}${challenge}`, "utf8"));
}

function keyHash(keyId: string): string {
  return sha256(Buffer.from(keyId, "base64")).toString("hex");
}

/** HMAC of key hash and payload: lets the server notice a resend without keeping the payload or a readable link. */
function batchTag(secret: string, hash: string, payload: Buffer): string {
  return createHmac("sha256", secret)
    .update(`rydar-batch-v1:${hash}:`)
    .update(payload)
    .digest("base64url");
}

const noStore = { "cache-control": "no-store" };

app.use("/api/*", async (c, next) => {
  await next();
  c.header("x-content-type-options", "nosniff");
  c.header("referrer-policy", "no-referrer");
  c.header("content-security-policy", "default-src 'none'; frame-ancestors 'none'");
  c.header("cross-origin-resource-policy", "same-origin");
  if (!c.res.headers.has("cache-control")) c.header("cache-control", "no-store");
});

// Nothing from an exception (a query, a parameter, a stack) reaches the client or the log.
app.onError((error, c) => {
  console.error("api error:", error instanceof Error ? error.name : "unknown");
  return c.json({ error: "server error" }, 500, noStore);
});

/** Reads a JSON body no larger than MAX_BODY_BYTES, counting bytes as they arrive. */
async function readJson(request: Request, declaredLength: string | undefined): Promise<
  { ok: true; value: unknown } | { ok: false; status: 400 | 413 | 415 }
> {
  if (!(request.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json")) {
    return { ok: false, status: 415 };
  }
  const declared = Number(declaredLength ?? "0");
  if (!Number.isFinite(declared) || declared > MAX_BODY_BYTES) return { ok: false, status: 413 };
  const chunks: Uint8Array[] = [];
  let size = 0;
  const reader = request.body?.getReader();
  while (reader) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > MAX_BODY_BYTES) {
      await reader.cancel();
      return { ok: false, status: 413 };
    }
    chunks.push(value);
  }
  try {
    return { ok: true, value: JSON.parse(Buffer.concat(chunks).toString("utf8")) };
  } catch {
    return { ok: false, status: 400 };
  }
}

/** Housekeeping on the way through: idle keys, old batch tags, old rate buckets. Errors never fail a request. */
export async function pruneStale(sql: Db): Promise<void> {
  await Promise.all([
    sql.query(`DELETE FROM app_keys WHERE seen_on < current_date - $1::int`, [KEY_IDLE_DAYS]),
    sql.query(`DELETE FROM batch_seen WHERE seen_on < current_date - $1::int`, [BATCH_SEEN_DAYS]),
    deleteStaleBuckets(sql.query.bind(sql)),
  ]).catch(() => undefined);
}

/**
 * Rewrites pass_cells in primary-key order, so physical row order carries nothing about which
 * rows arrived together. Bounded to 5 s of lock wait and 5 s of work in one transaction: if it
 * cannot finish it changes nothing and the next try runs later.
 */
export async function compactCells(sql: Db): Promise<void> {
  await sql
    .query(
      `DO $$ BEGIN
         SET LOCAL lock_timeout = '5s';
         SET LOCAL statement_timeout = '5s';
         CLUSTER pass_cells USING pass_cells_pkey;
       EXCEPTION WHEN lock_not_available OR query_canceled THEN NULL;
       END $$`,
    )
    .catch(() => undefined);
}

/** About one successful write in ten prunes; about one in a hundred also compacts. */
export const PRUNE_ODDS = 0.1;
export const COMPACT_ODDS = 0.01;

function maybePrune(sql: Db): Promise<void> {
  if (Math.random() >= PRUNE_ODDS) return Promise.resolve();
  return pruneStale(sql).then(() => (Math.random() < COMPACT_ODDS / PRUNE_ODDS ? compactCells(sql) : undefined));
}

const tooMany = (c: Context, rule: LimitRule) =>
  c.json({ error: "too many requests" }, 429, {
    ...noStore,
    "retry-after": String(Math.min(3600, Math.ceil(1 / rule.refillPerSecond))),
  });

/**
 * Spends from a bucket. A failure of the counter itself lets the request through: the database
 * is needed to store anything, so an outage there stops uploads anyway, and a limiter fault
 * must not turn into a second way to take the service down.
 */
async function allowed(sql: Db, secret: string, kind: string, value: string, cost: number, rule: LimitRule): Promise<boolean> {
  try {
    await ensureSchema(sql);
    return await postgresStore(sql.query.bind(sql)).take(bucketName(secret, kind, value), cost, rule);
  } catch {
    return true;
  }
}

app.get("/api/challenge", (c) => {
  const secret = challengeSecret();
  if (!secret) return c.json({ error: "uploads unavailable" }, 503, noStore);
  return c.json({ challenge: issueChallenge(secret) }, 200, noStore);
});

// Registers one install's App Attest key. Apple's attestation proves the key lives in the
// Secure Enclave of a real iPhone running the genuine RydAR app. Called once per key.
app.post("/api/attest", async (c) => {
  const secret = challengeSecret();
  const client = database();
  if (!secret || !client) return c.json({ error: "uploads unavailable" }, 503, noStore);
  const body = await readJson(c.req.raw, c.req.header("content-length"));
  if (!body.ok) return c.json({ error: "bad request" }, body.status, noStore);
  if (!isRegistration(body.value)) return c.json({ error: "registration required" }, 400, noStore);
  const registration = body.value;
  if (!checkChallenge(secret, registration.challenge)) {
    return c.json({ error: "challenge expired" }, 401, noStore);
  }
  if (!(await allowed(client, secret, "ip-attest", clientAddress(c.req.raw.headers), 1, LIMITS.ipRegistrations))) {
    return tooMany(c, LIMITS.ipRegistrations);
  }
  let publicKeyPem: string;
  try {
    publicKeyPem = verifyAttestation({
      attestation: Buffer.from(registration.attestation, "base64"),
      keyId: registration.key_id,
      clientDataHash: registrationHash(registration.challenge),
      appId: appId(),
      allowDevelopment: process.env.APP_ATTEST_ALLOW_DEVELOPMENT === "1",
    }).publicKeyPem;
  } catch (error) {
    if (error instanceof AttestationError) return c.json({ error: "attestation rejected" }, 401, noStore);
    throw error;
  }
  await ensureSchema(client);
  // A key is registered once. Registering it again keeps the stored counter.
  await client.query(
    `INSERT INTO app_keys (key_hash, public_key, seen_on) VALUES ($1, $2, date_trunc('week', current_date)::date)
     ON CONFLICT (key_hash) DO UPDATE SET seen_on = date_trunc('week', current_date)::date`,
    [keyHash(registration.key_id), publicKeyPem],
  );
  await maybePrune(client);
  return c.json({ registered: true }, 200, noStore);
});

// One trip's passes, signed by an assertion from a registered key. The signature covers every
// byte of the batch, and the counter means each assertion is accepted once.
// No IP address, key, or device detail is stored with the passes, and they are stored as counts.
app.post("/api/pass", async (c) => {
  const secret = challengeSecret();
  const client = database();
  if (!secret || !client) return c.json({ error: "uploads unavailable" }, 503, noStore);
  const body = await readJson(c.req.raw, c.req.header("content-length"));
  if (!body.ok) return c.json({ error: "bad request" }, body.status, noStore);
  if (!isSignedBatch(body.value)) return c.json({ error: "signed batch required" }, 400, noStore);
  const batch = body.value;
  const payload = Buffer.from(batch.payload, "base64");
  const parsed = parsePayload(payload);
  if (!parsed) return c.json({ error: "invalid passes" }, 400, noStore);
  const passes = screenPasses(parsed);
  if (passes.length === 0) return c.json({ error: "invalid passes" }, 400, noStore);
  if (!checkChallenge(secret, batch.challenge)) return c.json({ error: "challenge expired" }, 401, noStore);

  if (!(await allowed(client, secret, "ip-pass", clientAddress(c.req.raw.headers), 1, LIMITS.ipRequests))) {
    return tooMany(c, LIMITS.ipRequests);
  }
  await ensureSchema(client);
  const hash = keyHash(batch.key_id);
  const rows = (await client.query(`SELECT public_key, counter FROM app_keys WHERE key_hash = $1`, [hash])) as Array<{
    public_key: string;
    counter: string | number;
  }>;
  // 403 tells the app to register a new key: this one was never registered, or was idle too long.
  if (rows.length === 0) return c.json({ error: "unknown key" }, 403, noStore);

  let counter: number;
  try {
    counter = verifyAssertion({
      assertion: Buffer.from(batch.assertion, "base64"),
      clientDataHash: clientDataHash(batch.challenge, payload),
      publicKeyPem: rows[0].public_key,
      appId: appId(),
      previousCounter: Number(rows[0].counter),
    }).counter;
  } catch (error) {
    if (error instanceof AttestationError) return c.json({ error: "assertion rejected" }, 401, noStore);
    throw error;
  }
  // Spent only for a signature that verified, so nobody can drain a key's budget without holding the key.
  if (!(await allowed(client, secret, "key-passes", hash, passes.length, LIMITS.keyPasses))) {
    return tooMany(c, LIMITS.keyPasses);
  }

  // Passes are added to day cells (see ensureSchema). Speed is kept to the whole mph.
  const cells = new Map<string, { pass: PassBody; speed: number; n: number }>();
  for (const pass of passes) {
    const speed = Math.round(pass.speed_band_mph);
    const cell = `${pass.curve_id}|${pass.direction}|${pass.hour_bucket}|${speed}|${pass.app_version}`;
    const held = cells.get(cell);
    if (held) held.n++;
    else cells.set(cell, { pass, speed, n: 1 });
  }
  const list = [...cells.values()];

  // One statement: the counter moves forward, the batch tag is recorded, and the counts are
  // added together, or none of it happens. A replayed or out-of-order assertion stores nothing
  // (bumped = 0). A batch sent twice under two assertions is stored once.
  const result = (await client.query(
    `WITH bump AS (
       UPDATE app_keys SET counter = $7, seen_on = date_trunc('week', current_date)::date
       WHERE key_hash = $8 AND counter < $7
       RETURNING 1
     ), fresh AS (
       INSERT INTO batch_seen (tag) SELECT $9 WHERE EXISTS (SELECT 1 FROM bump)
       ON CONFLICT (tag) DO NOTHING
       RETURNING 1
     ), stored AS (
       INSERT INTO pass_cells (curve_id, direction, hour_bucket, speed_mph, app_version, day, n)
       SELECT t.curve_id, t.direction, t.hour, t.speed, t.version, (now() AT TIME ZONE 'UTC')::date, t.n
       FROM unnest($1::text[], $2::text[], $3::int[], $4::int[], $5::text[], $6::int[])
         AS t(curve_id, direction, hour, speed, version, n)
       WHERE EXISTS (SELECT 1 FROM fresh)
       ON CONFLICT (curve_id, direction, hour_bucket, speed_mph, app_version, day)
         DO UPDATE SET n = pass_cells.n + EXCLUDED.n
       RETURNING n
     )
     SELECT (SELECT count(*) FROM bump)::int AS bumped, (SELECT count(*) FROM fresh)::int AS fresh`,
    [
      list.map((cell) => cell.pass.curve_id),
      list.map((cell) => cell.pass.direction),
      list.map((cell) => cell.pass.hour_bucket),
      list.map((cell) => cell.speed),
      list.map((cell) => cell.pass.app_version),
      list.map((cell) => cell.n),
      counter,
      hash,
      batchTag(secret, hash, payload),
    ],
  )) as Array<{ bumped: number; fresh: number }>;
  if (!result[0] || result[0].bumped === 0) return c.json({ error: "assertion already used" }, 409, noStore);
  await maybePrune(client);
  return c.json({ stored: result[0].fresh > 0 ? passes.length : 0 }, 200, noStore);
});

app.get("/api/export/:file", async (c) => {
  let county: string;
  try {
    county = decodeURIComponent(c.req.param("file")).replace(/\.csv$/, "");
  } catch {
    return c.json({ error: "unknown county" }, 404);
  }
  const prefix = countyPrefix(county);
  if (prefix === null) return c.json({ error: "unknown county" }, 404);
  const client = database();
  const headers = {
    "content-type": "text/csv; charset=utf-8",
    "cache-control": "public, s-maxage=300, stale-while-revalidate=600",
  };
  if (!client) return c.text("curve_id,n,hour_buckets\n", 200, headers);
  await ensureSchema(client);
  const secret = challengeSecret();
  if (secret && !(await allowed(client, secret, "ip-export", clientAddress(c.req.raw.headers), 1, LIMITS.ipExports))) {
    return tooMany(c, LIMITS.ipExports);
  }
  const rows = await client.query(
    `SELECT curve_id,
            SUM(n)::int AS n,
            COUNT(DISTINCT hour_bucket)::int AS hours
     FROM pass_cells
     WHERE curve_id LIKE $1
     GROUP BY curve_id
     HAVING SUM(n) >= $2
     ORDER BY curve_id`,
    [`${prefix}%`, MIN_EXPORT_PASSES],
  ) as Array<{ curve_id: string; n: number; hours: number }>;
  const lines = ["curve_id,n,hour_buckets"];
  for (const row of rows) {
    lines.push(`${row.curve_id},${row.n},${row.hours}`);
  }
  return c.text(lines.join("\n") + "\n", 200, headers);
});

export default app;
