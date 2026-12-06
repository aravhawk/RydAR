# Nationwide hosting decision

**Recommendation: ship Arkansas only, then stage an opt-in nationwide candidate using R2 Standard and on-demand state packs.** Don't change the release branch or publish road data without the Captain's approval. Keep `OfflineUSFlag.defaultEnabled = false`; a hosted RYDU is an artifact for maintainers, not an in-app download. The current app only uses RYDU if it is bundled as `ios/RydAR/us.rydu`; flipping both flags would make a present RYDU take precedence and hide pack controls.

| Candidate | Cost and operational consequence |
| --- | --- |
| [Cloudflare R2 Standard](https://developers.cloudflare.com/r2/pricing/) | Includes 10 GB-month storage, 1 million Class A and 10 million Class B requests monthly; no internet egress charge. Above quota: $0.015/GB-month, $4.50/million Class A and $0.36/million Class B. A versioned object tree supports our relative pack paths and separate cache headers. Domain setup and billing account approval are needed. |
| [GitHub Releases](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases#storage-and-bandwidth-quotas) | Public release assets need no separate storage subscription; GitHub documents no bandwidth cap and each asset must be under 2 GiB. Good for publishing a pinned RYDU artifact and checksum. Assets are flat under the tag, so each manifest URL must be rewritten to the flat filename (or a full immutable download URL) and reverified; don't publish the staged `packs/` manifest as-is. |
| [Vercel Blob](https://vercel.com/docs/vercel-blob/usage-and-pricing) | Hobby includes 1 GB-month storage and 10 GB Blob Data Transfer, shared with the project's usage; paid pricing is regional and Pro transfer participates in its CDN terms. Use stable object names and budget downloads and CDN/origin traffic separately from the website. Less predictable for repeated large downloads. |

The checked-in state manifest lists 51 packs totaling 246,911,237 bytes, and the licensed [exact RYDU artifact](../OFFLINE_US.md#bundling-us_exactrydu-for-a-testflight-build) is 197,717,693 bytes; reproduce with `jq '[.packs[].bytes] | [length,add]' data/state-manifest.json` and `wc -c < "$RYDU"`. The RYDU number is the original Linux build measurement; the file isn't in a clean checkout. One generation of both is under the R2 Standard storage allowance before any other account usage. These are storage, not iOS download-size, measurements.

## Stage and prove the assets (no deployment from this runbook)

1. Source-check the actual inputs using the [nationwide pipeline](../NATIONWIDE.md#rebuilding-the-data), [licensing exclusions](../results/app-licensing.md), and [RYDU build recipe](../OFFLINE_US.md#bundling-us_exactrydu-for-a-testflight-build). Include applicable attribution and redistribution terms with the files. Do not use the evaluation-only artifact. `python3 tools/osm/stage_upload.py --out "$STAGE"` stages the current v1 manifest and exact content-addressed packs under `"$STAGE/packs"` from the WS3 workstation inventory. If that inventory is missing, regenerate it first. Put the licensed exact file at `"$STAGE/us_exact.rydu"` and verify its pinned hash:

   ```sh
   cd "$STAGE"
   printf '%s  %s\n' d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617 us_exact.rydu | shasum -a 256 -c -
   shasum -a 256 us_exact.rydu > SHA256SUMS
   jq -r '.packs[] | "\(.sha256)  \(.url)"' manifest.json | shasum -a 256 -c -
   ```

   A different approved rebuild needs its own recorded provenance, exact replay and hash; don't relabel bytes with the old checksum.
2. After approval, create an R2 Standard bucket with the public HTTPS custom domain `data.rydar.org` (not the rate-limited development URL). In R2 → bucket → Objects, upload the license/attribution, `v2/us_exact.rydu`, `v2/SHA256SUMS` and all children of `v2/packs/` **before** publishing `v2/manifest.json`. Use immutable one-year cache headers for hash-named pack objects, a short `max-age=300` for the manifest, and do not overwrite a versioned RYDU with different bytes. The RYDU checksum is for operator verification; the manifest's per-pack SHA-256 and byte count are enforced by the app. Retain the last known-good manifest and its pack objects for rollback.
3. Verify the exact bytes from the public origin with no credentials. This downloads everything once, so it also detects missing files and incorrect redirects from the manifest:

   ```sh
   set -euo pipefail
   BASE=https://data.rydar.org/v2
   VERIFY=$(mktemp -d)
   cd "$VERIFY"
   curl -fsSL --proto '=https' --proto-redir '=https' "$BASE/manifest.json" -o manifest.json
   cmp "$STAGE/manifest.json" manifest.json
   mkdir packs
   while IFS=$'\t' read -r path bytes; do
     [[ $path =~ ^packs/[A-Z]{2}-[0-9a-f]{12}\.rydc$ ]]
     curl -fsSL --proto '=https' --proto-redir '=https' "$BASE/$path" -o "$path"
     [ "$(wc -c < "$path" | tr -d ' ')" -eq "$bytes" ]
   done < <(jq -r '.packs[] | [.url,.bytes] | @tsv' manifest.json)
   jq -r '.packs[] | "\(.sha256)  \(.url)"' manifest.json | shasum -a 256 -c -
   curl -fsSL --proto '=https' --proto-redir '=https' "$BASE/us_exact.rydu" -o us_exact.rydu
   cmp "$STAGE/us_exact.rydu" us_exact.rydu
   ```

## Apply only after the host and gates are ready

1. On an integration topic branch run `git apply --check docs/maintainers/nationwide-state-packs.patch` and then `git apply docs/maintainers/nationwide-state-packs.patch`. This sets `MultiStateFlag.defaultEnabled = true`, pins `StatePackManager.defaultManifestURL` to the host above, changes English/Spanish location text and website/store sources, and keeps negative launch fixtures testing the Arkansas-only state. It does not touch Study, warning logic, or offline RYDU. If a different hostname is approved, change the URL in the patch before applying.
2. Run `(cd web && npm ci && npm run build && npm test)`, `node tools/check-launch-state.mjs` and the iOS `LaunchStateTests` and pack/offline suites. The web build regenerates the public pages, cards and the App Store draft from the patched sources. Update the v2 listing, Review Notes, and live-site smoke expectations for the approved coverage instead of pasting the Arkansas-only runbook text unchanged.
3. Verify real install/refresh/delete, when the manifest can't load, offline after state installation, an uncovered state, and an Arkansas warning without any download. Compare the new candidate's actual state-pack data and binary settings against the approved zero-diff/fault replay contract. Offline national bundling is a separate later choice: place verified `us_exact.rydu` as `ios/RydAR/us.rydu`, turn only `OfflineUSFlag.defaultEnabled` on, adapt listing copy to say **bundled**, and verify the file in the archive and the thinned size in App Store Connect. Never use the pack-mode patch as-is for the bundled-only choice.
