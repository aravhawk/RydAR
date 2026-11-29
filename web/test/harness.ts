// Shared by the security tests: an in-process Postgres (PGlite) behind the same query shape the
// server uses for Neon, a software App Attest key, and signed requests built the way the app builds them.
import { createHash, createPublicKey, generateKeyPairSync, sign, type KeyObject } from "node:crypto";
import { PGlite } from "@electric-sql/pglite";
import { CURVE_IDS_BY_COUNTY } from "../curve-ids.ts";

export const SECRET = "s".repeat(32);
export const APP_ID = "XLR6H6DKHH.org.rydar.app";

export async function freshDatabase() {
  const pg = new PGlite();
  const db = {
    async query(text: string, params: unknown[] = []) {
      return (await pg.query(text, params)).rows;
    },
  };
  return { pg, db };
}

const sha = (data: Buffer | string) => createHash("sha256").update(data).digest();

function head(major: number, length: number): Buffer {
  if (length < 24) return Buffer.from([(major << 5) | length]);
  if (length < 256) return Buffer.from([(major << 5) | 24, length]);
  return Buffer.from([(major << 5) | 25, length >> 8, length & 255]);
}
const bytes = (value: Buffer) => Buffer.concat([head(2, value.length), value]);
const text = (value: string) => Buffer.concat([head(3, value.length), Buffer.from(value)]);

/** A key that behaves like an attested Secure Enclave key, whose public half the test stores itself. */
export function softwareKey() {
  const { publicKey, privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const jwk = publicKey.export({ format: "jwk" }) as { x: string; y: string };
  const point = Buffer.concat([Buffer.from([4]), Buffer.from(jwk.x, "base64url"), Buffer.from(jwk.y, "base64url")]);
  return {
    privateKey,
    publicKeyPem: publicKey.export({ type: "spki", format: "pem" }).toString(),
    keyId: sha(point).toString("base64"),
    keyHash: sha(sha(point)).toString("hex"),
  };
}

export type SoftwareKey = ReturnType<typeof softwareKey>;

export function assertion(privateKey: KeyObject, clientDataHash: Buffer, counter: number, appId = APP_ID): Buffer {
  const counterBytes = Buffer.alloc(4);
  counterBytes.writeUInt32BE(counter);
  const authData = Buffer.concat([sha(appId), Buffer.from([0x40]), counterBytes]);
  const signature = sign("sha256", sha(Buffer.concat([authData, clientDataHash])), privateKey);
  return Buffer.concat([Buffer.from([0xa2]), text("signature"), bytes(signature), text("authenticatorData"), bytes(authData)]);
}

export async function register(db: { query(t: string, p?: unknown[]): Promise<unknown> }, key: SoftwareKey, counter = 0) {
  await db.query(`INSERT INTO app_keys (key_hash, public_key, counter) VALUES ($1, $2, $3)`, [key.keyHash, key.publicKeyPem, counter]);
}

/** Real curve ids from the shipped index: odd county codes only, distinct. */
export function realCurveIds(count: number): string[] {
  const ids: string[] = [];
  for (const [county, list] of Object.entries(CURVE_IDS_BY_COUNTY)) {
    for (const rest of list.split(",")) {
      ids.push(`${county}-${rest}`);
      if (ids.length === count) return ids;
    }
  }
  throw new Error("not enough curves");
}

export function passFor(curve_id: string, overrides: Record<string, unknown> = {}) {
  return { curve_id, direction: "N", speed_band_mph: 31.5, hour_bucket: 9, app_version: "1.0.0", ...overrides };
}

export { createPublicKey };
