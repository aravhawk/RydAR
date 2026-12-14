// Reproduces every number in docs/results/pass-service-security.{md,json}:  pnpm run measure:security  (from web/)
// Writes ../docs/results/pass-service-security.json. Takes a few minutes: it runs the whole test suite and
// flips every bit of a real attestation once.
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import { AttestationError, sha256, verifyAssertion, verifyAttestation } from "../appattest.ts";
import { LIMITS, memoryStore } from "../ratelimit.ts";
import { CURVE_IDS_BY_COUNTY } from "../curve-ids.ts";
import { Bloom, bloomShape, expectedFalsePositiveRate } from "../bloom.ts";
import { MANIFEST } from "../curve-index/manifest.ts";
import { statesWithFilter } from "../curveindex.ts";
import { assertion, freshDatabase, passFor, realCurveIds, register, softwareKey, SECRET } from "../test/harness.ts";

process.env.PASS_CHALLENGE_SECRET = SECRET;
delete process.env.DATABASE_URL;
const { default: app, useDatabaseForTests, clientDataHash, compactCells } = await import("../server.ts");
const { issueChallenge } = await import("../challenge.ts");

const root = new URL("../", import.meta.url).pathname;
const out = new URL("../../docs/results/pass-service-security.json", import.meta.url).pathname;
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
const suite = execFileSync("pnpm", ["test"], { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
const count = (name: string) => Number(new RegExp(`ℹ ${name} (\\d+)`).exec(suite)?.[1]);
results.tests = { command: "cd web && pnpm test", total: count("tests"), pass: count("pass"), fail: count("fail") };
let audit: any;
try {
  audit = JSON.parse(execFileSync("pnpm", ["audit", "--json"], { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }));
} catch (error: any) {
  audit = JSON.parse(error.stdout);
}
results.npm_audit = { command: "cd web && pnpm audit --json", vulnerabilities: audit.metadata.vulnerabilities, dependencies: audit.metadata.dependencies };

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
  command: "cd web && pnpm run measure:security",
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
  command: "cd web && pnpm run measure:security",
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
  command: "cd web && pnpm run measure:security",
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
  command: "cd web && pnpm run check:curve-index",
  curves: Object.values(CURVE_IDS_BY_COUNTY).reduce((n, ids) => n + ids.split(",").length, 0),
  counties: Object.keys(CURVE_IDS_BY_COUNTY).length,
  bytes: readFileSync(new URL("../curve-ids.ts", import.meta.url)).length,
};

// 6. National validation: Bloom filters at the manifest's real per-state curve counts. The ids are
// synthetic (the real ids live in the pipeline's record databases, which are not in the repository),
// so sizes and false-positive rates are properties of the filter, not of the real data.
const fpTarget = 0.001;
const sizes = Object.values(MANIFEST.states).map((n) => bloomShape(n, fpTarget));
const biggest = Math.max(...Object.values(MANIFEST.states));
const probe = Bloom.sized(biggest, fpTarget);
const synthetic = (i: number) => `PA-16-${1000 + Math.floor(i / 7)}-${i % 7}`;
for (let i = 0; i < biggest; i++) probe.add(synthetic(i));
let falseHits = 0;
const probes = 1_000_000;
for (let i = 0; i < probes; i++) if (probe.has(synthetic(biggest + 100 + i))) falseHits++;
const serialized = probe.serialize();
const loadSamples: number[] = [];
for (let i = 0; i < 20; i++) {
  const t = performance.now();
  Bloom.from(serialized);
  loadSamples.push(performance.now() - t);
}
loadSamples.sort((a, b) => a - b);
const lookupStart = performance.now();
for (let i = 0; i < 100_000; i++) probe.has(synthetic(i));
results.national_validation = {
  command: "cd web && pnpm run measure:security",
  manifest_states: Object.keys(MANIFEST.states).length,
  manifest_curves: Object.values(MANIFEST.states).reduce((a, b) => a + b, 0),
  manifest_generated: MANIFEST.generated,
  target_false_positive_rate: fpTarget,
  all_states_filter_bytes_raw: Math.round(sizes.reduce((a, b) => a + b.m, 0) / 8),
  all_states_filter_bytes_base64_in_ts: Math.round((sizes.reduce((a, b) => a + b.m, 0) / 8) * 4 / 3),
  largest_state_curves: biggest,
  largest_state_filter_bytes: Math.round(probe.m / 8),
  synthetic_probe: {
    note: "synthetic ids at the largest state's real curve count; measures the filter, not the data",
    ids_added: biggest,
    probes,
    false_positives: falseHits,
    measured_rate: falseHits / probes,
    formula_rate: expectedFalsePositiveRate(biggest, probe.m, probe.k),
  },
  load_median_ms_largest_state: +loadSamples[10].toFixed(2),
  lookup_us_each: +(((performance.now() - lookupStart) / 100_000) * 1000).toFixed(2),
  states_with_committed_filter: statesWithFilter().length,
  why_zero: "state curve ids exist only in the pipeline's record databases (not committed, not reachable from this machine); run security/make-curve-index.mjs --records DIR to generate them",
};

// 7. F-12: how often two rows next to each other on disk came from the same batch.
{
  const batches = 120;
  const size = 30;
  const curves = realCurveIds(batches * size);
  let seed = 12345;
  const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2 ** 32;
  for (let i = curves.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [curves[i], curves[j]] = [curves[j], curves[i]];
  }
  const owner = new Map<string, number>();
  curves.forEach((id, i) => owner.set(id, Math.floor(i / size)));
  const sameBatch = (order: string[]) => {
    let same = 0;
    for (let i = 1; i < order.length; i++) if (owner.get(order[i]) === owner.get(order[i - 1])) same++;
    return same / (order.length - 1);
  };
  const { pg: oldPg } = await freshDatabase();
  await oldPg.exec("CREATE TABLE passes (id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, curve_id TEXT NOT NULL)");
  for (let b = 0; b < batches; b++) {
    await oldPg.query("INSERT INTO passes (curve_id) SELECT unnest($1::text[])", [curves.slice(b * size, (b + 1) * size)]);
  }
  const before = sameBatch(((await oldPg.query("SELECT curve_id FROM passes ORDER BY id")).rows as Array<{ curve_id: string }>).map((r) => r.curve_id));

  const { pg, db } = await freshDatabase();
  useDatabaseForTests(db);
  const key = softwareKey();
  let counter = 0;
  const send = async (passes: unknown[], ip: string) => {
    const challenge = issueChallenge(SECRET);
    const payload = Buffer.from(JSON.stringify({ passes }));
    const signed = assertion(key.privateKey, clientDataHash(challenge, payload), ++counter);
    return app.request("/api/pass", {
      method: "POST",
      headers: { "content-type": "application/json", "x-vercel-forwarded-for": ip },
      body: JSON.stringify({ key_id: key.keyId, assertion: signed.toString("base64"), challenge, payload: payload.toString("base64") }),
    });
  };
  await send([passFor(curves[0])], "198.51.100.250");
  counter = 0;
  await register(db, key);
  // The server compacts at random after about one upload in a hundred; hold that off to see the state in between.
  const realRandom = Math.random;
  Math.random = () => 0.999;
  for (let b = 0; b < batches; b++) {
    const reply = await send(curves.slice(b * size, (b + 1) * size).map((id) => passFor(id)), `10.0.${b}.1`);
    if (reply.status !== 200) throw new Error(`batch ${b} answered ${reply.status}`);
  }
  Math.random = realRandom;
  const order = async () => ((await pg.query("SELECT curve_id FROM pass_cells ORDER BY ctid")).rows as Array<{ curve_id: string }>).map((r) => r.curve_id);
  const afterNoCompaction = sameBatch(await order());
  await compactCells(db);
  const afterCompaction = sameBatch(await order());
  useDatabaseForTests(undefined);
  results.batch_adjacency = {
    command: "cd web && pnpm run measure:security",
    note: "fraction of physically adjacent row pairs (ORDER BY ctid) that came from the same batch; 120 batches of 30 passes on 3,600 distinct real curves assigned to batches in a fixed random order (a batch's curves are not neighbours in curve-id order)",
    chance_level: (size - 1) / (batches * size - 1),
    old_schema_one_row_per_pass: +before.toFixed(4),
    new_schema_before_compaction: +afterNoCompaction.toFixed(4),
    new_schema_after_compaction: +afterCompaction.toFixed(4),
  };
}

writeFileSync(out, JSON.stringify(results, null, 2) + "\n");
console.log(JSON.stringify(results, null, 2));
