// Reproduces every number in docs/results/ws7-security.{md,json}:  npm run measure:security  (from web/)
// Writes ../docs/results/ws7-security.json. Takes a few minutes: it runs the whole test suite and
// flips every bit of a real attestation once.
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import { AttestationError, sha256, verifyAssertion, verifyAttestation } from "../appattest.ts";
import { LIMITS, memoryStore } from "../ratelimit.ts";
import { CURVE_IDS_BY_COUNTY } from "../curve-ids.ts";

const root = new URL("../", import.meta.url).pathname;
const out = new URL("../../docs/results/ws7-security.json", import.meta.url).pathname;
const sample = JSON.parse(readFileSync(new URL("../test/fixtures/appattest-ios-14.4.json", import.meta.url), "utf8")) as Record<string, string>;
const genuine = {
  attestation: Buffer.from(sample.attestationBase64, "base64"),
  keyId: sample.keyIdBase64,
  clientDataHash: sha256(Buffer.from(sample.clientDataBase64, "base64")),
  appId: `${sample.teamIdentifier}.${sample.bundleIdentifier}`,
  allowDevelopment: true,
  now: new Date("2021-01-23T12:13:35Z"),
};

// Keeps the hand-written `before` baseline and `findings` table already in the file.
let results: Record<string, unknown> = {};
try {
  results = JSON.parse(readFileSync(out, "utf8"));
} catch {}

// 1. Test suite and dependency audit.
const suite = execFileSync("npm", ["test"], { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
const count = (name: string) => Number(new RegExp(`ℹ ${name} (\\d+)`).exec(suite)?.[1]);
results.tests = { command: "cd web && npm test", total: count("tests"), pass: count("pass"), fail: count("fail") };
let audit: any;
try {
  audit = JSON.parse(execFileSync("npm", ["audit", "--json"], { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }));
} catch (error: any) {
  audit = JSON.parse(error.stdout);
}
results.npm_audit = { command: "cd web && npm audit --json", vulnerabilities: audit.metadata.vulnerabilities, dependencies: audit.metadata.dependencies };

// 2. Exhaustive single-bit flips of a recorded real attestation.
const original = genuine.attestation;
const receiptFrom = original.indexOf(Buffer.from("receipt")) - 1;
const receiptTo = original.indexOf(Buffer.from("authData")) - 1;
let flips = 0, accepted = 0, acceptedOutsideReceipt = 0, notAttestationError = 0;
for (let i = 0; i < original.length; i++) {
  for (let bit = 0; bit < 8; bit++) {
    const mutated = Buffer.from(original);
    mutated[i] ^= 1 << bit;
    flips++;
    try {
      verifyAttestation({ ...genuine, attestation: mutated });
      accepted++;
      if (i < receiptFrom || i >= receiptTo) acceptedOutsideReceipt++;
    } catch (error) {
      if (!(error instanceof AttestationError)) notAttestationError++;
    }
  }
}
results.attestation_bit_flips = {
  command: "cd web && npm run measure:security",
  attestation_bytes: original.length,
  receipt_bytes_not_read_by_server: receiptTo - receiptFrom,
  flips,
  accepted,
  accepted_outside_unread_receipt: acceptedOutsideReceipt,
  non_AttestationError_exceptions: notAttestationError,
  rejected_outside_receipt: (original.length - (receiptTo - receiptFrom)) * 8 - acceptedOutsideReceipt,
};

// 3. Verification cost.
const time = (run: () => void, n = 200) => {
  const samples: number[] = [];
  for (let i = 0; i < n; i++) {
    const t = performance.now();
    run();
    samples.push(performance.now() - t);
  }
  samples.sort((a, b) => a - b);
  return { median_ms: +samples[n / 2].toFixed(3), p95_ms: +samples[Math.floor(n * 0.95)].toFixed(3), runs: n };
};
results.verify_cost_on_this_machine = {
  command: "cd web && npm run measure:security",
  note: "Node " + process.version + ", the machine that ran this script; not a Vercel measurement.",
  attestation: time(() => verifyAttestation(genuine)),
};

// 4. What the limits allow, from the same bucket arithmetic the tests check against Postgres.
async function admitted(rule: { capacity: number; refillPerSecond: number }, cost: number, seconds: number, everyMs = 100) {
  let now = 0;
  const store = memoryStore(() => now);
  let ok = 0;
  for (now = 0; now <= seconds * 1000; now += everyMs) if (await store.take("b", cost, rule)) ok++;
  return ok;
}
const day = 86_400;
const requestsPerIpPerDay = await admitted(LIMITS.ipRequests, 1, day, 1000);
const registrationsPerIpPerDay = await admitted(LIMITS.ipRegistrations, 1, day, 1000);
const keyPassesFirstDay = (await admitted(LIMITS.keyPasses, 1, day, 100)) ;
const keyPassesSecondDay = (await admitted(LIMITS.keyPasses, 1, 2 * day, 100)) - keyPassesFirstDay;
results.limits = {
  command: "cd web && npm run measure:security",
  ip_requests_burst: LIMITS.ipRequests.capacity,
  ip_requests_admitted_in_24h_when_hammered_once_per_second: requestsPerIpPerDay,
  ip_registrations_admitted_in_24h: registrationsPerIpPerDay,
  one_key_passes_admitted_first_24h: keyPassesFirstDay,
  one_key_passes_admitted_second_24h: keyPassesSecondDay,
  per_batch_cap_per_curve_and_direction: 25,
  max_passes_one_key_can_put_on_one_curve_first_24h: Math.min(keyPassesFirstDay, 25 * requestsPerIpPerDay),
  before_this_workstream: "no limiter: one request could carry 2000 passes for one curve and requests were unlimited",
};

// 5. Curve index.
results.curve_index = {
  command: "cd web && npm run check:curve-index",
  curves: Object.values(CURVE_IDS_BY_COUNTY).reduce((n, ids) => n + ids.split(",").length, 0),
  counties: Object.keys(CURVE_IDS_BY_COUNTY).length,
  bytes: readFileSync(new URL("../curve-ids.ts", import.meta.url)).length,
};

writeFileSync(out, JSON.stringify(results, null, 2) + "\n");
console.log(JSON.stringify(results, null, 2));
