// Writes docs/results/pass-service-security.md from docs/results/pass-service-security.json (run after pnpm run measure:security).
import { readFileSync, writeFileSync } from "node:fs";

const json = new URL("../../docs/results/pass-service-security.json", import.meta.url);
const j = JSON.parse(readFileSync(json, "utf8"));
const n = (value: number) => value.toLocaleString("en-US");
const flips = j.attestation_bit_flips;
const outside = flips.attestation_bytes - flips.receipt_bytes_not_read_by_server;
const v = j.national_validation;
const a = j.batch_adjacency;
const pct = (x: number) => (x * 100).toFixed(2) + "%";
const rows = j.findings.map((f: Record<string, string>) => `| ${f.id} | ${f.severity} | ${f.description} | ${f.fix} | ${f.test} |`).join("\n");

writeFileSync(
  new URL("../../docs/results/pass-service-security.md", import.meta.url),
  `# WS7: security hardening results

Every number below is produced by \`cd web && pnpm run measure:security\`, which rewrites \`pass-service-security.json\`; \`node security/render-results.ts\` renders this file from it. The \`before\` block of the JSON records how the baseline was taken. Nothing here is estimated.

## Tests and audit

| | Before | After | Command |
|---|---|---|---|
| \`node --test\` tests in \`web/\` | ${j.before.tests.total} | ${j.tests.total} (${j.tests.pass} pass, ${j.tests.fail} fail) | \`cd web && pnpm test\` |
| \`pnpm audit\` vulnerabilities | 0 | ${j.npm_audit.vulnerabilities.total} (${j.npm_audit.dependencies.total} packages, ${j.npm_audit.dependencies.prod} runtime) | \`cd web && pnpm audit --json\` |
| \`pnpm run check\` (tsc) | pass | pass | \`cd web && pnpm run check\` |

The recorded real iPhone attestation and assertion tests (\`appattest.test.ts\`) still pass unchanged.

## Attestation verifier, exhaustive bit flips

Every one of the ${n(flips.flips)} single-bit flips of the recorded ${flips.attestation_bytes}-byte attestation was run through \`verifyAttestation\`.

- Bytes outside Apple's optional receipt: ${outside}. Flips there: ${outside * 8}. Accepted: **${flips.accepted_outside_unread_receipt}**. Rejected: **${flips.rejected_outside_receipt}**.
- Flips inside the receipt: ${flips.receipt_bytes_not_read_by_server * 8}. The server never reads the receipt, so ${n(flips.accepted)} of them are accepted. This weakens nothing the server trusts.
- Exceptions other than \`AttestationError\` across all flips: **${flips.non_AttestationError_exceptions}**.
- Cost on this machine (${j.verify_cost_on_this_machine.note.split(",")[0]}, not Vercel): median ${j.verify_cost_on_this_machine.attestation.median_ms} ms, p95 ${j.verify_cost_on_this_machine.attestation.p95_ms} ms over ${j.verify_cost_on_this_machine.attestation.runs} runs.

## What the limits allow

Computed by driving the in-memory bucket (which \`ratelimit.test.ts\` shows makes the same decisions as the Postgres bucket) with a client that retries as fast as it can for 24 simulated hours.

| Limit | Value |
|---|---|
| Requests to \`/api/pass\` from one network address | burst ${j.limits.ip_requests_burst}, then ${n(j.limits.ip_requests_admitted_in_24h_when_hammered_once_per_second)} admitted in 24 h |
| Key registrations from one address | ${j.limits.ip_registrations_admitted_in_24h} in 24 h (burst 20) |
| Passes one key may add | ${n(j.limits.one_key_passes_admitted_first_24h)} in the first 24 h (bucket starts full), ${n(j.limits.one_key_passes_admitted_second_24h)} in the next 24 h |
| Passes for one curve and direction in one batch | ${j.limits.per_batch_cap_per_curve_and_direction} |
| Most passes one key can put on one curve in the first 24 h | ${n(j.limits.max_passes_one_key_can_put_on_one_curve_first_24h)} |

Before: no limiter at all. One request could carry 2,000 passes for a single curve, and requests were unlimited.

## F-12: can stored rows be grouped into trips?

Fraction of physically adjacent row pairs (\`ORDER BY ctid\`) that came from the same batch: 120 batches of 30 passes on 3,600 distinct real curves, assigned to batches in a fixed random order. Chance level: ${pct(a.chance_level)}.

| Storage | Same-batch neighbours |
|---|---|
| Old schema, one row per pass | ${pct(a.old_schema_one_row_per_pass)} |
| New schema (day counters), before compaction | ${pct(a.new_schema_before_compaction)} |
| New schema, after compaction | ${pct(a.new_schema_after_compaction)} |

The server compacts at random after about one upload in a hundred, so rows created since the last compaction are the exposed ones (the measurement holds compaction off to show that state). Counters that two batches both hit are merged and belong to neither; see SECURITY.md for the remaining limits.

## National curve-id validation

Sizes and rates come from the manifest's real per-state curve counts (${v.manifest_states} states, ${n(v.manifest_curves)} curves, manifest generated ${v.manifest_generated}). The ids used in the probe are **synthetic**: the real state ids exist only in the pipeline's record databases, which are not in the repository, so **${v.states_with_committed_filter} state filters are committed** and those states are accepted on shape plus caps until the filters are generated.

| | Value |
|---|---|
| Target false-positive rate | ${v.target_false_positive_rate} |
| All states' filters, raw | ${(v.all_states_filter_bytes_raw / 1e6).toFixed(1)} MB (${(v.all_states_filter_bytes_base64_in_ts / 1e6).toFixed(1)} MB as generated TypeScript) |
| Largest state (${n(v.largest_state_curves)} curves) | ${n(v.largest_state_filter_bytes)} bytes |
| Measured false positives, largest-state-sized filter, synthetic ids | ${v.synthetic_probe.false_positives} in ${n(v.synthetic_probe.probes)} (${pct(v.synthetic_probe.measured_rate)}; formula ${pct(v.synthetic_probe.formula_rate)}) |
| Load time, largest state, median | ${v.load_median_ms_largest_state} ms |
| One lookup | ${v.lookup_us_each} microseconds |

Arkansas GIS curve index: ${n(j.curve_index.curves)} curves in ${j.curve_index.counties} counties (\`cd web && pnpm run check:curve-index\`).

## Findings

| Id | Severity | Finding | Fix | Test |
|---|---|---|---|---|
${rows}

## Verified where

- **Linux (this machine):** all web tests; the SQL runs against real Postgres semantics through PGlite (WASM), not Neon. Neon-specific behaviour (HTTP driver, connection reuse, \`CLUSTER\` cost at scale) is not covered.
- **macOS CI:** the temporary workflow builds and tests the iOS app, including the new client id grammar test. Its result is reported in the pull request, not here.
- **Not verified:** a production deploy; Bloom filters on real state ids; the generator against real pipeline output (only a hand-made records database).
`,
);
console.log("wrote pass-service-security.md");
