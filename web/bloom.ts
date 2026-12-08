// A Bloom filter over curve ids. "Possibly present" is wrong for a fraction of ids that were never
// added (the false-positive rate); "absent" is always right. Used so the pass API can refuse ids that
// name no curve without shipping every id of the country inside the serverless function.

import { createHash } from "node:crypto";

export interface SerializedBloom {
  /** Ids added. */
  n: number;
  /** Bits in the table. */
  m: number;
  /** Hash functions. */
  k: number;
  /** The table, base64. */
  bits: string;
}

/** Table size and hash count for `n` ids at false-positive rate `p`: m = -n ln p / (ln 2)^2, k = (m / n) ln 2. */
export function bloomShape(n: number, p: number): { m: number; k: number } {
  const m = Math.max(64, Math.ceil((-n * Math.log(p)) / Math.LN2 ** 2));
  return { m, k: Math.max(1, Math.round((m / n) * Math.LN2)) };
}

/** The false-positive rate the shape gives once `n` ids are in: (1 - e^(-kn/m))^k. */
export function expectedFalsePositiveRate(n: number, m: number, k: number): number {
  return (1 - Math.exp((-k * n) / m)) ** k;
}

function positions(id: string, m: number, k: number): number[] {
  const digest = createHash("sha256").update(id).digest();
  const h1 = digest.readUInt32BE(0);
  const h2 = (digest.readUInt32BE(4) | 1) >>> 0;
  const result: number[] = [];
  for (let i = 0; i < k; i++) result.push((h1 + i * h2) % m);
  return result;
}

export class Bloom {
  readonly m: number;
  readonly k: number;
  readonly bits: Uint8Array;
  n: number;

  constructor(m: number, k: number, bits?: Uint8Array, n = 0) {
    this.m = m;
    this.k = k;
    this.bits = bits ?? new Uint8Array(Math.ceil(m / 8));
    this.n = n;
  }

  static sized(n: number, p: number): Bloom {
    const { m, k } = bloomShape(n, p);
    return new Bloom(m, k);
  }

  add(id: string): void {
    for (const at of positions(id, this.m, this.k)) this.bits[at >> 3] |= 1 << (at & 7);
    this.n++;
  }

  has(id: string): boolean {
    for (const at of positions(id, this.m, this.k)) if ((this.bits[at >> 3] & (1 << (at & 7))) === 0) return false;
    return true;
  }

  serialize(): SerializedBloom {
    return { n: this.n, m: this.m, k: this.k, bits: Buffer.from(this.bits).toString("base64") };
  }

  static from(value: SerializedBloom): Bloom {
    return new Bloom(value.m, value.k, new Uint8Array(Buffer.from(value.bits, "base64")), value.n);
  }
}
