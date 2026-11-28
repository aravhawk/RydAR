# WS7: security hardening results

Every number below is produced by `cd web && npm run measure:security`, which rewrites `ws7-security.json` (the machine-readable twin of this file). Baseline numbers come from the command shown in the `before` block of the JSON. Nothing here is estimated.

## Tests and audit

| | Before | After | Command |
|---|---|---|---|
| `node --test` tests in `web/` | 29 | 68 (68 pass, 0 fail) | `cd web && npm test` |
| `npm audit` vulnerabilities | 0 | 0 (20 packages, 4 runtime) | `cd web && npm audit --json` |
| `npm run check` (tsc) | pass | pass | `cd web && npm run check` |

The recorded real iPhone attestation and assertion tests (`appattest.test.ts`) still pass unchanged.

## Attestation verifier, exhaustive bit flips

Command: `cd web && npm run measure:security`. Every one of the 42,192 single-bit flips of the recorded 5274-byte attestation was run through `verifyAttestation`.

- Bytes outside Apple's optional receipt: 1560. Flips there: 12480. Accepted: **0**. Rejected: **12480**.
- Flips inside the receipt field: 29712. The server never reads the receipt, so 29,682 of them are accepted. This does not weaken anything the server trusts.
- Exceptions other than `AttestationError` across all flips: **0**.
- Cost on this machine (Node v24.22.3, not Vercel): median 1.456 ms, p95 1.551 ms over 200 runs.

## What the limits allow

Computed by driving the in-memory bucket (which `ratelimit.test.ts` shows makes the same decisions as the Postgres bucket) with a client that retries as fast as it can for 24 simulated hours. Command: `cd web && npm run measure:security`.

| Limit | Value |
|---|---|
| Requests to `/api/pass` from one network address | burst 30, then 8670 admitted in 24 h |
| Key registrations from one address | 500 in 24 h (burst 20) |
| Passes one key may add | 10,000 in the first 24 h (bucket starts full), 5,000 in the next 24 h |
| Passes for one curve and direction in one batch | 25 |
| Most passes one key can put on one curve in the first 24 h | 10,000 |

Before: no limiter at all. One request could carry 2,000 passes for a single curve, and requests were unlimited.

Curve index: 168,357 curves in 75 counties (`cd web && npm run check:curve-index`).

## Findings

| Id | Severity | Finding | Fix | Test |
|---|---|---|---|---|
| F-01 | high | No rate limiting on /api/attest, /api/pass, /api/export; serverless instances share no memory | Postgres token buckets (ratelimit.ts) per network address and per key, one atomic statement, keyed daily-HMAC bucket names | security.test.ts 'rate limits' (5 tests); ratelimit.test.ts (6 tests) |
| F-02 | medium | A malformed certificate in an attestation raised a plain Error from node:crypto (observed: 'error:0480006C:PEM routines::no start line'), so /api/attest answered 500 instead of 401 | verifyAttestation/verifyAssertion convert any exception to AttestationError | attestation-hardening.test.ts 'certificates that are not certificates'; two fuzz tests |
| F-03 | medium | One key could add unlimited passes, 2,000 identical per batch, for any well-formed curve id (only format was checked; 15,029 phone curves are not on the web map, so the web map's ids cannot serve as the list) | Curve must exist in curve-ids.ts (168,357 ids from curves.sqlite); 25 per curve and direction per batch; 5,000 passes per key per day | security.test.ts 'what a pass may contain', 'a key can add 5,000 passes a day' |
| F-04 | medium | A batch stored but whose reply was lost was stored again on retry under a fresh assertion | batch_seen HMAC tag, 15 days, same statement as the counter bump | security.test.ts 'the same batch under a fresh assertion is stored once' |
| F-05 | medium | ensureSchema ran ALTER TABLE ... TYPE on every cold start (ACCESS EXCLUSIVE lock; whether Postgres rewrites was not measured) | Alter only when information_schema says the column is not double precision | security.test.ts 'schema can be applied again', 'an old database ... migrated once' |
| F-06 | low | Hono's default handler logs the whole exception; DB errors can carry connection details into logs | onError logs only the exception class name and returns a fixed body | security.test.ts 'a database failure answers with a bare 500 and leaks nothing' |
| F-07 | low | API responses had no nosniff, referrer, CSP or CORP headers | Middleware on /api/* | security.test.ts 'API responses carry security headers and no CORS grant' |
| F-08 | low | Content type not checked; body read fully into memory before the size check when Content-Length was absent | 415 unless application/json; body counted while streaming and cancelled at 512 KB | security.test.ts 'posts must be JSON', 'a body over the limit is cut off while streaming' |
| F-09 | low | app_version accepted any text up to 32 chars: a free-text channel from an attested device into the table | Allowed characters 0-9 A-Z a-z . + - | security.test.ts 'values outside the contract are refused' |
| F-10 | low | Public export was uncacheable and hit the database on every request | s-maxage=300 and per-address bucket | security.test.ts 'export counts per curve, is cacheable, and is rate limited per address' |
| F-11 | medium (privacy) | app_keys.seen_on was the exact day of last use, so a quiet day could tie a key to that day's only batch | Stored as the week start | security.test.ts 'key last-use is kept to the week, not the day' |
| F-12 | medium (privacy) | OPEN. Rows of a batch are inserted together, so a database reader can group passes into probable trips by id and disk adjacency | Not fixed; needs aggregate storage or a shuffle job and a wording change (see SECURITY.md) | none: documented as a limit |
| F-13 | info | key_hash does not hide the key id from a database reader because the public key is stored | Documented | n/a |
| F-14 | info | Authenticator data did not check the attested-credential-data flag | Checked (defence in depth: authData is already bound by the nonce) | real-iPhone fixture still verifies; no negative test, since a forged authData already fails the nonce check |
| F-15 | info | Challenges are stateless and reusable for 10 minutes | Accepted by design: assertions carry a counter and re-attestation is idempotent | security.test.ts replay tests |
| F-16 | info | Retention deletion only runs on traffic | Now on about 1 in 10 writes; cron recommended | security.test.ts 'idle keys, old batch tags ...' |
| F-17 | info | Only key records expire after 180 days; passes are kept indefinitely | Documented in SECURITY.md | n/a |
| F-18 | info | PASS_CHALLENGE_SECRET is checked for length only | Recommend openssl rand -base64 48; documented | security.test.ts short-secret test |

## Verified where

- **Linux (this machine):** all web tests; the SQL runs against real Postgres semantics through PGlite (WASM) in tests, not Neon. Neon-specific behaviour (HTTP driver, connection reuse) is not covered.
- **Not verified:** the iOS app was not built or run. No Swift changed. The existing client treats 429, 415 and 5xx as "retry later", 400/413 as "refused", 403 as "register a new key" (read in `AnonymousPass.swift`, not executed). A production deploy has not been tried.
