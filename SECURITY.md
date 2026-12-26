# RydAR security

This document covers the anonymous pass service (`web/`: `server.ts`, `appattest.ts`, `challenge.ts`, `ratelimit.ts`), the App Attest flow on the phone (`ios/RydAR/AnonymousPass.swift`), and the data that ends up in Postgres. Every control below names the test that proves it. Run them with `cd web && pnpm install --frozen-lockfile && pnpm run check && pnpm lint && pnpm run build && pnpm test`. Measured numbers, and the command that produced each, are in `docs/results/pass-service-security.md` and `.json`.

## Reporting a vulnerability

**Never report a security vulnerability in a public GitHub issue or a public pull request.** Report it privately, either way:

- GitHub Private Vulnerability Reporting: <https://github.com/aravhawk/RydAR/security/advisories/new>
- Email: <security@aravjain.dev>

Use these, not the general support inbox. We aim to acknowledge a report within 7 days and to say whether we accept it within 14. Good-faith research against your own device and your own App Attest key is welcome. Please do not load-test the production service, and do not try to read other people's data.

## What we protect

| Asset | Why it matters |
|---|---|
| A driver's location and behaviour (curve driven, direction, speed, hour, day) | Sensitive. The app collects it only after the person taps Share on the Help map curves step or turns sharing on in Settings (never on by default) and never from teen-mode trips, and tries to make it unlinkable to the person. |
| Integrity of the per-curve statistics | The public export and any later speed statistics are only useful if a stranger cannot skew them. |
| Availability of `/api/*` | The app never waits on it, but a database bill or outage is a real cost. |
| `PASS_CHALLENGE_SECRET`, `DATABASE_URL` | Anyone holding the first can mint challenges and recompute rate-limit bucket names. Anyone holding the second can read or write everything. |
| Apple's App Attest root of trust | Pinned in `appattest.ts`. Everything that says "genuine app on a real iPhone" rests on it. |

## Actors

1. **Anonymous internet client.** Scripts, curl, botnets. Holds no App Attest key.
2. **Modified or emulated app.** Jailbroken phone, simulator, repackaged IPA. Cannot get Apple to attest it (wrong App ID, no Secure Enclave) unless it is the real signed app on real hardware.
3. **Real device, hostile owner.** A genuine iPhone running the genuine app, with spoofed GPS or a scripted driver. App Attest proves the app and device, not that the driving was real. This is the hardest actor to stop, and the controls below only limit how much one such device can move the numbers.
4. **Device farm.** Many real devices or many keys from one device.
5. **Network attacker.** Can read and replay traffic if TLS is broken or terminated by a hostile proxy.
6. **Database reader.** Stolen backup, leaked read-only credential, curious operator. May or may not also hold `PASS_CHALLENGE_SECRET`.
7. **Public reader.** Anyone fetching `/api/export/<county>.csv`.

## Trust boundaries

```
iPhone app + Secure Enclave key ──(1)── Apple attestation service      (once per key)
        │
        └──(2) TLS ── Netlify function (/api/*, server.ts) ──(3) TLS── Neon Postgres
                                                  │
public reader ──(4) TLS, CDN-cacheable ───────────┘ (export only)
```

1. Apple vouches for the key. We trust only a certificate chain that ends at the pinned Apple App Attestation root.
2. Everything from the phone is untrusted until the assertion verifies. The function adapter (`web/netlify/functions/api.ts`) drops client-sent address headers and sets `x-real-ip` from the address Netlify reports.
3. The function holds the only database credential. Queries are parameterised.
4. The export returns counts per curve only.

## STRIDE

| | Threat | Control | Proof |
|---|---|---|---|
| **S**poofing | Post passes without the real app | App Attest attestation verified once per key (chain to Apple root, nonce, key id, App ID, counter 0, production AAGUID). Each batch needs an assertion from that key. | `appattest.test.ts` (real iPhone fixture; wrong app, expired cert, changed payload, other key id all rejected); `attestation-hardening.test.ts` (chain to another root rejected, exhaustive bit flips) |
| | Replay a captured request | Assertion counter must rise; the update that moves it and the insert are one statement | `security.test.ts` "the same assertion cannot be replayed", "two concurrent assertions with one counter store exactly one batch" |
| | Replay a challenge | Challenges are HMAC-signed, expire after 10 minutes, and are not single-use by design: a reused challenge is harmless because each assertion has its own counter and a repeated attestation only re-registers the same key | `challenge.test.ts`; `security.test.ts` "a stale, forged, or foreign challenge is refused" |
| **T**ampering | Edit passes in flight | The assertion signs SHA-256(prefix, challenge, payload bytes) | `server.test.ts` "the client data hash matches the app's construction"; `security.test.ts` "a signature made for another app id or another key is refused" |
| | Skew statistics with garbage | Format and range checks; curve must exist (Arkansas exact list; state packs by shape and Bloom filter, see "Curve id validation across the country"); at most 25 passes per curve and direction per batch; 5,000 passes per key per day | `security.test.ts` "what a pass may contain", "rate limits" |
| | Resend the same batch to double count | A keyed tag of key hash and payload is remembered for 15 days | `security.test.ts` "the same batch under a fresh assertion is stored once" |
| | SQL injection | Every statement is parameterised. County names come from a fixed table. | `security.test.ts` "hostile county names never reach the database", "values outside the contract are refused" |
| **R**epudiation | A key denies sending | Not a goal: passes are anonymous on purpose. | n/a |
| **I**nformation disclosure | Link a pass to a person or key | Passes are stored as day counters (`pass_cells`): no key, IP, device, id or batch field, no time finer than a day; speed to the whole mph | `unlinkability.test.ts` (all six), `security.test.ts` "a signed batch is stored as day counts, and nothing links it to the key" |
| | Link through rate-limit data | Buckets are named by a keyed daily HMAC and deleted after 2 days; never joined to passes | `security.test.ts` "buckets never hold an IP address or a key hash"; `ratelimit.test.ts` "bucket names are keyed, per kind, and change every UTC day" |
| | Errors or logs leak internals | One generic 500 body; the log line is the exception class name only | `security.test.ts` "a database failure answers with a bare 500 and leaks nothing" |
| | Cross-origin reads | No CORS headers are ever sent; responses carry `nosniff`, `no-referrer`, a CSP of `default-src 'none'`, and CORP `same-origin` | `security.test.ts` "API responses carry security headers and no CORS grant" |
| **D**enial of service | Flood the endpoints | Postgres token buckets per network address and per key; body capped at 512 KB while streaming; 2,000 passes per batch; JSON only | `security.test.ts` "rate limits", "a body over the limit is cut off while streaming", "posts must be JSON" |
| | Make the database do work for free | Rate limit runs before key lookup and before certificate verification; export is CDN-cacheable for 5 minutes | `security.test.ts` "export counts per curve, is cacheable, and is rate limited per address" |
| | Crash the verifier with malformed input | Any parser exception becomes an `AttestationError` (401) | `attestation-hardening.test.ts` "certificates that are not certificates", both fuzz tests |
| **E**levation of privilege | Use a dev-environment key in production | Development AAGUID accepted only when `APP_ATTEST_ALLOW_DEVELOPMENT=1` | `appattest.test.ts` "a development key when only production is allowed" |
| | Weak server secret | `PASS_CHALLENGE_SECRET` shorter than 32 characters turns uploads off (503) | `security.test.ts` "the service refuses uploads with a short challenge secret" |

## Attack trees

**Inject fake passes (goal: change a curve's count).**
- Without a key: needs a valid assertion, so needs a registered key. Registering needs an Apple-signed attestation. Forging one needs Apple's key (out of scope) or a flaw in our verifier. We tested that no single-bit change outside Apple's unread receipt field is accepted (12,480 of 12,480 flips rejected) and that a chain to any other root is rejected.
- With one real key: capped by 25 passes per curve per batch and 5,000 passes per key per day (10,000 in the first 24 hours, because a bucket starts full), and by 30 requests then one per 10 seconds per network address.
- With many real keys: each key brings its own budget, but registrations are limited to a burst of 20 and then 20 per hour per network address. Whether Apple throttles how many keys one device may attest is not documented, so we do not rely on it. **Residual risk:** a farm on many addresses with many devices is not stopped. The only available defence that does not break unlinkability is robust statistics (below).
- With one real key and a fake GPS: valid but dishonest data. Same caps apply. **Residual risk.**

**Learn where someone drove.**
- Over the network: TLS, no cookies, no IP stored (below).
- From the database: see the "attacker with full DB access" section. Passes are stored as day counters, not rows (finding F-12, fixed), so there is no per-pass row to group; the limit is the compaction window below.

**Take the service down.** Floods are cut by the buckets and the body limit. A flood of requests that never reach the bucket (for example a volumetric attack) is the platform's job. If the database is down, the limiter lets requests through, and then the insert fails with a 500, so uploads stop anyway.

## Aggregation and poisoning

The only aggregation the server publishes is `/api/export/<county>.csv`: per curve, the number of passes and the number of distinct hours, for curves with at least 3 passes. No speed is aggregated or published today. The poisoning controls therefore bound **counts**:

- passes for curves that do not exist are dropped (Arkansas GIS ids: exact list of 168,357; state-pack ids: grammar, state code and a per-state Bloom filter once generated, see below; checked by `pnpm run check:curve-index`);
- one batch counts a curve and direction at most 25 times;
- one key adds at most 5,000 passes a day;
- a resent batch counts once.

A per-key per-curve cap over several days cannot be enforced without storing which key sent which pass, and that would break the privacy design on purpose. Recommendation before speeds are published: use a trimmed or median statistic per curve and hour, and publish a curve only above a minimum count. Both work on anonymous rows.

## Privacy: what is stored

| Table | Columns | Kept |
|---|---|---|
| `pass_cells` | curve id, direction, hour of day (0-23), speed (whole mph), app version, **day**, **n** (how many passes fell in this exact cell that day) | Indefinitely. |
| `app_keys` | SHA-256 of the key id, the public key, last assertion counter, **week** of last use | Deleted after 180 days without use. |
| `batch_seen` | HMAC tag of key hash and payload, day | 15 days. |
| `rate_limits` | HMAC bucket name, token count, last update time | 2 days. |

There is no table with one row per pass. Before this change there was (`passes`, with an identity id and a one-day timestamp). On first use after deploy the server folds that table into `pass_cells` in one atomic statement and drops it. Dead row versions from the old table remain on disk until Postgres vacuums them, and Neon backups or branches taken before the migration still contain the old table.

Deletion and compaction run on traffic, not on a schedule: about one successful write in ten prunes expired rows, and about one in a hundred also compacts. If nobody uploads, expired rows wait for the next upload. A scheduled job would make the 180 days exact. That needs a scheduled function, which is an infrastructure change, so it is a recommendation (below).

**Never stored by our code:** IP address, user agent, any request header, a trip identifier, a batch identifier, any timestamp finer than a day, or the key id in a form that sits beside passes. The platform's own request logs are outside this code; the privacy page says Netlify handles network connections, including IP addresses, to deliver requests.

**What cannot be linked, and why:**
- *A counter to a key:* the statement that adds to `pass_cells` has no key column and no key value in scope. `app_keys` has no pass column. A test lists the columns of `pass_cells`.
- *Two cells to the same batch (F-12):* a cell is shared by every batch that day with the same curve, direction, hour, whole-mph speed and app version, and holds only a count. A row has no id, no batch field and no time finer than a day. Test: two batches that land in one cell leave one row with `n = 2`.
- *Rows to a batch by position on disk:* `compactCells` rewrites the table sorted by its primary key, so physical order carries curve order, not arrival order. Measured in `docs/results/pass-service-security.md`: with the old schema 96.69% of physically adjacent row pairs came from the same batch; after compaction the figure is near chance.
- *Two passes of one key to each other:* nothing in a cell identifies the key, and the phone replaces the key after Reset all data or when sharing is turned off.
- *A key to an IP address:* the bucket names are HMACs under a key that changes every UTC day and is derived from a secret that is not in the database. Without the secret the names cannot be reversed or matched to an address. Rows are gone in 2 days.

**Honest limits:**
1. *Compaction window.* Counters created since the last compaction still sit in arrival order, so until the next compaction a reader who looks at physical order sees which new cells were created together. The measurement shows the before-compaction value equals the old schema's. At one compaction per hundred uploads the expected window is about a hundred uploads. To close it, run `CLUSTER pass_cells USING pass_cells_pkey` from a cron, at the cost of a short exclusive table lock.
2. *Cells of one pass.* A cell with `n = 1` is one pass: curve, direction, hour, speed and day. It does not name a person, but whoever already knows when and where someone drove can look for it. Holding back rare cells in storage was not done, because it would mean keeping passes somewhere until enough others arrive. The public export instead leaves out curves with fewer than 3 passes (`MIN_EXPORT_PASSES`). The database itself is not k-anonymous.
3. *Key to batch by elimination.* Last use is kept to the week, not the day, but in a week where only one batch arrived, that key's counter step ties it to that batch. The batch tag is an HMAC, so a reader without `PASS_CHALLENGE_SECRET` cannot link it to anything.
4. *The hash of the key id does not hide the key id from a database reader.* The stored public key is enough to compute the key id. The hash only keeps the raw id out of the table and out of lookups.
5. *Quasi-identifiers.* A curve on a lightly used road, plus day and hour, can point at the one person who drove it.

**An attacker with full database access (no secrets)** learns: for every curve, direction, hour, whole-mph speed and day, how many passes there were; how many installs were active in the last 180 days; each key's public key and how many batches it has sent. They do **not** learn IP addresses, any key-to-pass link, the trip or batch of any pass, names, device details, or times finer than a day. Counters created since the last compaction additionally reveal the order in which they were first created.

**If they also hold `PASS_CHALLENGE_SECRET`** they can recompute bucket names. For the last two days they can then test whether a known IP address or a known key hash was active, and read the second-level time and remaining tokens, which reveal batch sizes. For 15 days they can also test a guessed batch payload against `batch_seen`. Keep the secret out of the database and logs, and rotate it if exposed. Rotating invalidates challenges issued in the last 10 minutes and forgets batch tags, so a retry in the next 15 days may count twice.

## Curve id validation across the country

A pass names a curve. The server refuses ids that name no curve, so a device cannot fill the table with invented cells. The apps use two kinds of ids:

| Form | Example | Check |
|---|---|---|
| Arkansas GIS | `007-2-3` | Exact: 168,357 ids from `ios/RydAR/curves.sqlite` in `web/curve-ids.ts`. |
| State pack (OSM) | `AL-16-1204-3` | Grammar (two capitals, UTM zone 1-60, chain, index, ASCII digits), state code present in the pack manifest, then the state's Bloom filter if one has been generated. |

The pack manifest lists 43 states and 3,711,511 curves, and carries no ids. Shipping every id would put millions of entries inside the function, so each state gets a Bloom filter at a target false-positive rate of 0.1%. All 43 together are 6.7 MB raw (8.9 MB as generated TypeScript). The largest (Pennsylvania, 216,440 curves) is 389 KB, loads in 0.06 ms and answers a lookup in 1.7 microseconds on this machine. Each filter is a lazily imported module, so a request reads one state's filter, not all. A filter never refuses a real curve; it accepts about 1 in 1,000 invented ids. A synthetic test at the largest state's real size measured 994 false positives in 1,000,000 probes (0.0994%; the formula gives 0.1000%).

**Not done yet:** no state filter is committed, because state curve ids live only in the pipeline's record databases, which are not in this repository. Until a state's filter is generated, its ids are accepted on shape alone (grammar, state code, and the same per-batch and per-key caps). That bounds invented cells to 25 per curve and direction per batch and 5,000 passes per key per day, but does not stop them. Generate the filters with `node security/make-curve-index.ts --manifest data/state-manifest.json --records <dir of ST.sqlite>`, commit `web/curve-index/`, and run `pnpm run check:curve-index`. A state missing from the manifest is refused outright, so regenerate `curve-index/manifest.ts` whenever the manifest gains a state (it was built from a manifest with 43 of 51 states). Filters are rebuilt, not updated, when a pack changes; an id removed from a pack stays accepted until then. The generator indexes only rows the packs ship (no quality flags, not a closed loop, radius at least 50 ft). The id grammar and the generator were exercised on a small hand-made records database, not on real pipeline output.

A determined attacker can copy real ids from the published packs, so this check bounds the *table*, not the *statistics*. Statistics are bounded by the caps above and, before speeds are ever published, by the robust statistics recommended in "Aggregation and poisoning".

## Controls reference

| Control | Where | Proof |
|---|---|---|
| Certificate chain to Apple's root, validity dates | `appattest.ts` | `appattest.test.ts`, `attestation-hardening.test.ts` |
| Nonce = SHA-256(authData, clientDataHash) equals the certificate extension | `appattest.ts` | "rejects a changed payload", bit-flip fuzz |
| Key id = SHA-256(public key); credential id matches; App ID hash; counter 0; AAGUID | `appattest.ts` | "rejects another key id", "another app", "a development key…" |
| Assertion signature, App ID, strictly rising counter | `appattest.ts`, `server.ts` | `appattest.test.ts`, `security.test.ts` |
| Parser errors cannot become a 500 | `appattest.ts` | "certificates that are not certificates…" |
| Stateless HMAC challenge, 10-minute window, constant-time compare | `challenge.ts` | `challenge.test.ts` |
| Token-bucket limits, one statement, database clock | `ratelimit.ts` | `ratelimit.test.ts` (Postgres and in-memory agree; 40 concurrent takes spend exactly 10 of 10) |
| Client address from platform header, IPv6 by /64, `X-Forwarded-For` right-most only | `ratelimit.ts` | `ratelimit.test.ts`, `security.test.ts` "a client cannot pick its bucket with X-Forwarded-For" |
| Body limit while streaming; JSON only | `server.ts` | `security.test.ts` |
| Curve id must exist (exact list, or shape + state + Bloom filter); per-curve cap; `app_version` charset | `server.ts`, `curveindex.ts`, `bloom.ts` | `security.test.ts`, `nationwide.test.ts` |
| Passes stored as day counters; compaction; export suppression below 3 passes | `server.ts` | `unlinkability.test.ts`, `security.test.ts` "export counts per curve…" |
| Resent batch counted once | `server.ts` | `security.test.ts` |
| Schema migration only when needed | `server.ts` | `security.test.ts` "an old database…" |
| Folding of the old one-row-per-pass table | `server.ts` | `security.test.ts` "an old one-row-per-pass table is folded into day counts and dropped" |
| Pruning of keys, tags, buckets | `server.ts` | `security.test.ts` "idle keys, old batch tags, and old rate buckets are deleted" |

## Dependencies

`cd web && pnpm audit` reported no known vulnerabilities on 2026-12-26. `@electric-sql/pglite` is a **dev** dependency used by tests to run the real SQL against Postgres in-process. It is not imported by any deployed code.

## Recommendations that need infrastructure or content changes

These are not done. They need hosting configuration, secrets, or pipeline data that is not in this repository.

1. **Scheduled pruning.** Add a Netlify scheduled function or cron that calls an endpoint guarded by `CRON_SECRET` and runs `pruneStale`, so the 180-day and 2-day deletions are exact.
2. **Secret hygiene.** Generate `PASS_CHALLENGE_SECRET` with `openssl rand -base64 48`. The code only checks length ≥ 32; it cannot check randomness.
3. **Static-site headers.** `netlify.toml` and `web/public/_headers` set no `Content-Security-Policy`, `Referrer-Policy` or `Permissions-Policy` for HTML pages. The API sets its own headers.
4. **Privacy wording.** The privacy page source (`web/content/pages.ts`) and README describe last-seen week, day counters, 2-day keyed address counters, 15-day batch fingerprints and export suppression. Re-read both against the code before each release. The App Store privacy label has not been checked or changed.
5. **Close the compaction window.** Run `CLUSTER pass_cells USING pass_cells_pkey` from a cron, and consider compacting on every upload once volume is known.
6. **Raise the export minimum** (now 3) once volume allows, to reduce quasi-identifier exposure.
7. **Neon:** use a role limited to `SELECT/INSERT/UPDATE/DELETE` on these four tables, and a separate read-only role for any analysis.
8. **Generate the state Bloom filters** from the pipeline's record databases and commit `web/curve-index/` (see "Curve id validation across the country"). Until then, state-pack ids are checked on shape only.
