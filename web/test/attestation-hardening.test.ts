import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { AttestationError, sha256, verifyAssertion, verifyAttestation } from "../appattest.ts";

const sample = JSON.parse(readFileSync(new URL("./fixtures/appattest-ios-14.4.json", import.meta.url), "utf8")) as Record<string, string>;
const genuine = {
  attestation: Buffer.from(sample.attestationBase64, "base64"),
  keyId: sample.keyIdBase64,
  clientDataHash: sha256(Buffer.from(sample.clientDataBase64, "base64")),
  appId: `${sample.teamIdentifier}.${sample.bundleIdentifier}`,
  allowDevelopment: true,
  now: new Date("2021-01-23T12:13:35Z"),
};

const bstr = (b: Buffer) => Buffer.concat([b.length < 256 ? Buffer.from([0x58, b.length]) : Buffer.from([0x59, b.length >> 8, b.length & 255]), b]);
const tstr = (s: string) => Buffer.concat([Buffer.from([0x60 + s.length]), Buffer.from(s)]);
function attestationOf(x5c: Buffer[], authData: Buffer): Buffer {
  return Buffer.concat([
    Buffer.from([0xa3]), tstr("fmt"), tstr("apple-appattest"),
    tstr("attStmt"), Buffer.from([0xa1]), tstr("x5c"), Buffer.from([0x80 + x5c.length]), ...x5c.map(bstr),
    tstr("authData"), bstr(authData),
  ]);
}
const reject = (attestation: Buffer) => assert.throws(() => verifyAttestation({ ...genuine, attestation }), AttestationError);

test("certificates that are not certificates are an AttestationError, not a crash", () => {
  const junk = Buffer.alloc(40, 1);
  reject(attestationOf([junk, junk], junk));
  reject(attestationOf([Buffer.alloc(0), Buffer.alloc(0)], junk));
  reject(attestationOf([junk], junk));
});

test("a chain that does not end at Apple's root is rejected", { skip: !hasOpenssl() }, () => {
  const dir = mkdtempSync(join(tmpdir(), "rydar-chain-"));
  const run = (...args: string[]) => execFileSync("openssl", args, { cwd: dir, stdio: "pipe" });
  run("req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-subj", "/CN=Apple App Attestation Root CA/O=Apple Inc./ST=California", "-days", "3000", "-keyout", "root.key", "-out", "root.pem");
  run("req", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-subj", "/CN=Apple App Attestation CA 1/O=Apple Inc./ST=California", "-keyout", "ca.key", "-out", "ca.csr");
  run("x509", "-req", "-in", "ca.csr", "-CA", "root.pem", "-CAkey", "root.key", "-CAcreateserial", "-days", "3000", "-out", "ca.pem");
  run("req", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-subj", "/CN=leaf", "-keyout", "leaf.key", "-out", "leaf.csr");
  run("x509", "-req", "-in", "leaf.csr", "-CA", "ca.pem", "-CAkey", "ca.key", "-CAcreateserial", "-days", "3000", "-out", "leaf.pem");
  const der = (name: string) => run("x509", "-in", `${name}.pem`, "-outform", "DER");
  const authData = Buffer.alloc(100, 0);
  authData[32] = 0x40;
  reject(attestationOf([der("leaf"), der("ca")], authData));
  assert.throws(() => verifyAttestation({ ...genuine, attestation: attestationOf([der("leaf"), der("ca")], authData) }), /does not verify/);
});

test("a certificate list that is too short is rejected", () => {
  reject(attestationOf([], Buffer.alloc(60)));
});

test("fuzz: 3,000 mutated attestations are never accepted unless only the unread receipt changed, and never crash", () => {
  let seed = 0x5eed;
  const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2 ** 32;
  const original = genuine.attestation;
  // Apple's optional receipt is not read by the server, so changing it changes nothing that is trusted.
  const receiptFrom = original.indexOf(Buffer.from("receipt")) - 1;
  const receiptTo = original.indexOf(Buffer.from("authData")) - 1;
  let accepted = 0;
  let acceptedOutsideReceipt = 0;
  let unexpectedErrors = 0;
  for (let i = 0; i < 3_000; i++) {
    const mutated = Buffer.from(original);
    const flips = 1 + Math.floor(random() * 3);
    const positions: number[] = [];
    for (let f = 0; f < flips; f++) {
      const at = Math.floor(random() * mutated.length);
      positions.push(at);
      mutated[at] ^= 1 << Math.floor(random() * 8);
    }
    try {
      verifyAttestation({ ...genuine, attestation: mutated });
      accepted++;
      if (positions.some((at) => at < receiptFrom || at >= receiptTo)) acceptedOutsideReceipt++;
    } catch (error) {
      if (!(error instanceof AttestationError)) unexpectedErrors++;
    }
  }
  assert.equal(unexpectedErrors, 0);
  assert.equal(acceptedOutsideReceipt, 0);
  assert.ok(accepted < 3_000);
});

test("fuzz: random bytes and truncations as an assertion never crash the verifier", () => {
  let seed = 7;
  const random = () => (seed = (Math.imul(seed, 1103515245) + 12345) >>> 0) / 2 ** 32;
  for (let i = 0; i < 2_000; i++) {
    const bytes = Buffer.alloc(Math.floor(random() * 200));
    for (let b = 0; b < bytes.length; b++) bytes[b] = Math.floor(random() * 256);
    assert.throws(
      () => verifyAssertion({ assertion: bytes, clientDataHash: Buffer.alloc(32), publicKeyPem: "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEf+kVNGzDinuYPJPR0ENf2KvaVnAE0yxYhmVRlXq0ePfLKvi6Rff6eOrGLEnk+c3AhLUDFPECM9qbdvpEKiu4cg==\n-----END PUBLIC KEY-----\n", appId: "A.b", previousCounter: 0 }),
      AttestationError,
    );
  }
});

test("a stored key that cannot be parsed is an AttestationError", () => {
  assert.throws(() => verifyAssertion({ assertion: Buffer.from([0xa0]), clientDataHash: Buffer.alloc(32), publicKeyPem: "nope", appId: "A.b", previousCounter: 0 }), AttestationError);
});

function hasOpenssl(): boolean {
  try {
    execFileSync("openssl", ["version"], { stdio: "pipe" });
    return true;
  } catch {
    return false;
  }
}
