// Rate limiting that works on serverless, where instances share no memory.
//
// The counters live in Postgres (the same Neon database as the passes). One statement both
// refills and spends a token bucket, so concurrent instances cannot overspend it. Buckets are
// named by a keyed hash, never by the raw IP address or key id:
//
//   name = HMAC(HMAC(PASS_CHALLENGE_SECRET, "rydar-rl-v1:" + UTC day), kind + ":" + value)
//
// The day key changes at 00:00 UTC, so a bucket cannot be followed across days, and rows older
// than two days are deleted. Someone who reads only the database cannot turn a bucket name back
// into an IP address or a key hash. The counters are never joined to passes.

import { createHmac } from "node:crypto";

export interface LimitRule {
  /** Most tokens a bucket holds. */
  capacity: number;
  /** Tokens added per second. */
  refillPerSecond: number;
}

export interface RateLimitStore {
  /** Spends `cost` tokens from the bucket. False when it does not hold enough (nothing is spent). */
  take(bucket: string, cost: number, rule: LimitRule): Promise<boolean>;
}

/** Per-install and per-network ceilings. Real trips stay far below every one of them. */
export const LIMITS = {
  /** Requests to the upload endpoints from one network address: a burst of 30, then one per 10 s. */
  ipRequests: { capacity: 30, refillPerSecond: 0.1 },
  /** Key registrations from one network address: a burst of 20, then 20 per hour. */
  ipRegistrations: { capacity: 20, refillPerSecond: 20 / 3600 },
  /** Passes one App Attest key may add: 5,000 at once, then 5,000 per day. */
  keyPasses: { capacity: 5_000, refillPerSecond: 5_000 / 86_400 },
  /** Reads of the public export from one network address. */
  ipExports: { capacity: 30, refillPerSecond: 0.5 },
} satisfies Record<string, LimitRule>;

export const RATE_LIMIT_RETENTION_DAYS = 2;

export const RATE_LIMIT_SCHEMA = [
  `CREATE TABLE IF NOT EXISTS rate_limits (
     bucket TEXT PRIMARY KEY,
     tokens DOUBLE PRECISION NOT NULL,
     updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
   )`,
  `CREATE INDEX IF NOT EXISTS rate_limits_updated ON rate_limits (updated_at)`,
];

type Query = (text: string, params: unknown[]) => Promise<unknown>;

/** Token bucket in one statement. A denied request changes nothing, so it cannot starve a bucket. */
export function postgresStore(query: Query): RateLimitStore {
  return {
    async take(bucket, cost, rule) {
      if (cost > rule.capacity) return false;
      const rows = (await query(
        `INSERT INTO rate_limits AS r (bucket, tokens, updated_at)
         VALUES ($1, $3::float8 - $2::float8, now())
         ON CONFLICT (bucket) DO UPDATE
           SET tokens = LEAST($3::float8, r.tokens + EXTRACT(EPOCH FROM (now() - r.updated_at)) * $4::float8) - $2::float8,
               updated_at = now()
           WHERE LEAST($3::float8, r.tokens + EXTRACT(EPOCH FROM (now() - r.updated_at)) * $4::float8) >= $2::float8
         RETURNING 1`,
        [bucket, cost, rule.capacity, rule.refillPerSecond],
      )) as unknown[];
      return rows.length > 0;
    },
  };
}

export function deleteStaleBuckets(query: Query): Promise<unknown> {
  return query(`DELETE FROM rate_limits WHERE updated_at < now() - $1::int * interval '1 day'`, [
    RATE_LIMIT_RETENTION_DAYS,
  ]);
}

/** For tests: the same bucket arithmetic against an injected clock. */
export function memoryStore(now: () => number = Date.now): RateLimitStore {
  const buckets = new Map<string, { tokens: number; at: number }>();
  return {
    async take(bucket, cost, rule) {
      if (cost > rule.capacity) return false;
      const t = now();
      const held = buckets.get(bucket);
      const tokens = held
        ? Math.min(rule.capacity, held.tokens + ((t - held.at) / 1000) * rule.refillPerSecond)
        : rule.capacity;
      if (tokens < cost) return false;
      buckets.set(bucket, { tokens: tokens - cost, at: t });
      return true;
    },
  };
}

/** The name a bucket is stored under. `kind` keeps IP buckets and key buckets apart. */
export function bucketName(secret: string, kind: string, value: string, at = new Date()): string {
  const day = at.toISOString().slice(0, 10);
  const dayKey = createHmac("sha256", secret).update(`rydar-rl-v1:${day}`).digest();
  return `${kind}:${createHmac("sha256", dayKey).update(`${kind}:${value}`).digest("base64url").slice(0, 22)}`;
}

/**
 * The caller's network address as the platform saw it. Vercel overwrites these headers, so a
 * client cannot choose them. Behind another proxy the right-most X-Forwarded-For entry is the
 * one that proxy added. IPv6 is grouped by /64, the smallest block a single subscriber owns.
 */
export function clientAddress(headers: { get(name: string): string | null }): string {
  const forwarded = headers.get("x-forwarded-for");
  const raw =
    headers.get("x-vercel-forwarded-for")?.split(",")[0] ??
    headers.get("x-real-ip") ??
    forwarded?.split(",").at(-1) ??
    "unknown";
  const address = raw.trim().toLowerCase().slice(0, 64);
  if (!address.includes(":") || address.includes(".")) return address || "unknown";
  const groups = address.split(":");
  if (address.includes("::")) {
    const [head, tail] = address.split("::");
    const left = head ? head.split(":") : [];
    const right = tail ? tail.split(":") : [];
    const filled = [...left, ...Array(Math.max(0, 8 - left.length - right.length)).fill("0"), ...right];
    return filled.slice(0, 4).join(":");
  }
  return groups.slice(0, 4).join(":");
}
