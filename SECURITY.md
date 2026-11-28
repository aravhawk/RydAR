# RydAR security

This document covers the anonymous pass service (`web/`: `server.ts`, `appattest.ts`, `challenge.ts`, `ratelimit.ts`), the App Attest flow on the phone (`ios/RydAR/AnonymousPass.swift`), and the data that ends up in Postgres. Every control below names the test that proves it. Run them with `cd web && npm ci && npm run check && npm test`. Measured numbers, and the command that produced each, are in `docs/results/ws7-security.md` and `.json`.

## Reporting a vulnerability

Use GitHub private vulnerability reporting: the **Security** tab of github.com/aravhawk/rydar, then **Report a vulnerability**. Please do not open a public issue. The project has no security mailbox, and no `@rydar.org` address is published for this, so GitHub advisories are the only channel. We aim to acknowledge a report within 7 days and to say whether we accept it within 14. Good-faith research against your own device and your own App Attest key is welcome. Please do not load-test the production service, and do not try to read other people's data.

## What we protect

| Asset | Why it matters |
|---|---|
| A driver's location and behaviour (curve driven, direction, speed, hour, day) | Sensitive. The app collects it only after opt-in and tries to make it unlinkable to the person. |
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
        └──(2) TLS ── Vercel function (web/api/*, server.ts) ──(3) TLS── Neon Postgres
                                                  │
public reader ──(4) TLS, CDN-cacheable ───────────┘ (export only)
```

1. Apple vouches for the key. We trust only a certificate chain that ends at the pinned Apple App Attestation root.
2. Everything from the phone is untrusted until the assertion verifies. The platform sets the client IP header.
3. The function holds the only database credential. Queries are parameterised.
4. The export returns counts per curve only.

## STRIDE

| | Threat | Control | Proof |
|---|---|---|---|
| **S**poofing | Post passes without the real app | App Attest attestation verified once per key (chain to Apple root, nonce, key id, App ID, counter 0, production AAGUID). Each batch needs an assertion from that key. | `appattest.test.ts` (real iPhone fixture; wrong app, expired cert, changed payload, other key id all rejected); `attestation-hardening.test.ts` (chain to another root rejected, exhaustive bit flips) |
| | Replay a captured request | Assertion counter must rise; the update that moves it and the insert are one statement | `security.test.ts` "the same assertion cannot be replayed", "two concurrent assertions with one counter store exactly one batch" |
| | Replay a challenge | Challenges are HMAC-signed, expire after 10 minutes, and are not single-use by design: a reused challenge is harmless because each assertion has its own counter and a repeated attestation only re-registers the same key | `challenge.test.ts`; `security.test.ts` "a stale, forged, or foreign challenge is refused" |
| **T**ampering | Edit passes in flight | The assertion signs SHA-256(prefix, challenge, payload bytes) | `server.test.ts` "the client data hash matches the app's construction"; `security.test.ts` "a signature made for another app id or another key is refused" |
| | Skew statistics with garbage | Format and range checks; curve must exist in the shipped table; at most 25 passes per curve and direction per batch; 5,000 passes per key per day | `security.test.ts` "what a pass may contain", "rate limits" |
| | Resend the same batch to double count | A keyed tag of key hash and payload is remembered for 15 days | `security.test.ts` "the same batch under a fresh assertion is stored once" |
| | SQL injection | Every statement is parameterised. County names come from a fixed table. | `security.test.ts` "hostile county names never reach the database", "values outside the contract are refused" |
| **R**epudiation | A key denies sending | Not a goal: passes are anonymous on purpose. | n/a |
| **I**nformation disclosure | Link a pass to a person or key | No key, IP, or device field exists in `passes`; timestamps are cut to the day | `security.test.ts` "a signed batch is stored with the day only, and nothing links it to the key" |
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
- From the database: see the "attacker with full DB access" section. The honest answer is that a reader can group passes into probable trips, because rows of one batch are stored next to each other (finding F-12, open).

**Take the service down.** Floods are cut by the buckets and the body limit. A flood of requests that never reach the bucket (for example a volumetric attack) is the platform's job. If the database is down, the limiter lets requests through, and then the insert fails with a 500, so uploads stop anyway.

## Aggregation and poisoning

The only aggregation the server publishes is `/api/export/<county>.csv`: per curve, the number of passes and the number of distinct hours. No speed is aggregated or published today. The poisoning controls therefore bound **counts**:

- passes for curves not in the shipped table are dropped (168,357 curves in `web/curve-ids.ts`, generated from `ios/RydAR/curves.sqlite`, checked by `npm run check:curve-index`);
- one batch counts a curve and direction at most 25 times;
- one key adds at most 5,000 passes a day;
- a resent batch counts once.

A per-key per-curve cap over several days cannot be enforced without storing which key sent which pass, and that would break the privacy design on purpose. Recommendation before speeds are published: use a trimmed or median statistic per curve and hour, and publish a curve only above a minimum count. Both work on anonymous rows.

## Privacy: what is stored

| Table | Columns | Kept |
|---|---|---|
| `passes` | id, curve id, direction, speed (mph, as recorded), hour of day (0–23), app version, **day** (midnight UTC) | Indefinitely. Only key records and the helper tables below expire. |
| `app_keys` | SHA-256 of the key id, the public key, last assertion counter, **week** of last use | Deleted after 180 days without use. |
| `batch_seen` | HMAC tag of key hash and payload, day | 15 days. |
| `rate_limits` | HMAC bucket name, token count, last update time | 2 days. |

Deletion runs on about one in ten successful uploads or registrations, not on a schedule. If nobody uploads, expired rows wait for the next upload. A scheduled job would make the 180 days exact. That needs a Vercel cron entry, which is an infrastructure change, so it is a recommendation (below).

**Never stored by our code:** IP address, user agent, any request header, the raw key id as such (but see below), device model, OS, precise time (the day is the finest value in `passes`), or a trip identifier. The platform's own request logs are outside this code. The privacy page already says that Vercel handles IP addresses to deliver requests.

**What cannot be linked, and why:**
- *A pass to a key:* the `INSERT` into `passes` has no key column and no key value in scope. `app_keys` has no pass column. A test lists the columns of `passes`.
- *Two passes of one key to each other:* nothing in a row identifies the key, and the phone replaces the key after Reset all data or when sharing is turned off.
- *A key to an IP address:* the bucket names are HMACs under a key that changes every UTC day and is derived from a secret that is not in the database. Without the secret the names cannot be reversed or matched to an address. Rows are gone in 2 days.

**Honest limits:**
1. *Batch adjacency (F-12, open).* The rows of one batch are inserted by one statement and get consecutive ids and adjacent disk positions. A database reader can therefore group rows into probable batches, i.e. a set of curves driven in one trip on one day. The phone shuffles the order inside a batch, so the order of the trip is not revealed, but the set is. The privacy page says a stored pass "can't be traced back to … a trip". That is stronger than what the database guarantees against a database reader. Fix needs a change to what is stored (daily aggregates instead of rows, or a periodic shuffle job) and a wording change.
2. *Key to batch by elimination.* Last use is kept to the week, not the day, which makes this much harder, but a week in which only one batch arrived still ties that key's counter step to that batch.
3. *The hash of the key id does not hide the key id from a database reader.* The stored public key is enough to compute the key id. The hash only keeps the raw id out of the table and out of lookups.
4. *Quasi-identifiers.* A curve on a lightly used road, plus day and hour, can point at the one person who drove it. Publishing counts below a minimum would reduce this. The export is today public per curve.

**An attacker with full database access (no secrets)** learns: every pass (curve, direction, exact speed, hour, version, day); how many installs have been active in the last 180 days; each key's public key and how many batches it has sent; probable batch groupings (limit 1). They do **not** learn IP addresses, any key-to-pass link recorded by us, names, device details, or times finer than a day for passes.

**If they also hold `PASS_CHALLENGE_SECRET`** they can recompute bucket names. For the last two days they can then test whether a known IP address or a known key hash was active, and read the second-level time and remaining tokens, which reveal batch sizes. Keep the secret out of the database, out of logs, and rotate it if exposed. Rotating invalidates challenges issued in the last 10 minutes and forgets batch tags, so a retry in the next 15 days may count twice.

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
| Curve must exist; per-curve cap; `app_version` charset | `server.ts` | `security.test.ts` |
| Resent batch counted once | `server.ts` | `security.test.ts` |
| Schema migration only when needed | `server.ts` | `security.test.ts` "an old database…" |
| Pruning of keys, tags, buckets | `server.ts` | `security.test.ts` "idle keys, old batch tags, and old rate buckets are deleted" |

## Dependencies

`cd web && npm audit` reports 0 vulnerabilities across 20 packages (4 runtime). The only package added is `@electric-sql/pglite`, a **dev** dependency used by tests to run the real SQL against Postgres in-process. It is not imported by any deployed code.

## Recommendations that need infrastructure or content changes

These were not done because they touch Vercel configuration, secrets, or other workstreams' files.

1. **Scheduled pruning.** Add a Vercel cron that calls an endpoint guarded by `CRON_SECRET` and runs `pruneStale`, so the 180-day and 2-day deletions are exact.
2. **Secret hygiene.** Generate `PASS_CHALLENGE_SECRET` with `openssl rand -base64 48`. The code only checks length ≥ 32; it cannot check randomness.
3. **Static-site headers.** `web/vercel.json` sets no security headers for HTML pages (CSP, `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`). The API now sets its own.
4. **Privacy wording.** (a) The privacy page and README say the key record keeps "the last day it was used"; it is now the last week. (b) They say IP addresses are not stored. That is still true, but rate limiting keeps a keyed hash of the address for up to 2 days; say so. (c) Soften "can't be traced back to … a trip" until finding F-12 is fixed.
5. **Fix F-12.** Store daily per-curve aggregates, or run a periodic job that rewrites `passes` in random order and drops the identity column.
6. **Minimum count for export** (for example 5) to reduce quasi-identifier exposure.
7. **Neon:** use a role limited to `SELECT/INSERT/UPDATE/DELETE` on these four tables, and a separate read-only role for any analysis.
