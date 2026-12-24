# Release RydAR v2.0.1

Historical handoff: **2.0.1 / 8** was submitted to App Review on December 9, 2026 and rejected under guideline 5.1.1(iv) (the pre-permission “Allow location” button). **2.0.1 / 9** replaces it: neutral Continue buttons before every system permission request, a calm Open Settings note when location is refused, and the every-state-equal app from RydAR#68. It has not been archived or submitted; see [release-2-0-1-build-9.md](release-2-0-1-build-9.md) and the [App Review reply](app-review-reply-2-0-1-b9.md). Do not reuse the build 8 archive pin for build 9. Arav decides whether and when to ship it.

Build **2.0.1 / 8** adds the Help map curves consent step. Nationwide offline warnings and the licensed asset are unchanged from 2.0.0 / 7. This is a handoff, not permission to sign, upload, or merge.

## 1. Verify the candidate (maintainer)

Archive only the full commit SHA pinned in the draft release PR from `conrad/release-v2-1` to `main`. It incorporates published main `21f3d9c` and integration `ee253ad`, preserves Netlify, and excludes integration-only workflows. Check the [readiness gates](release-readiness-v2.md#gono-go-conditions). Run `bash tools/ci/fetch_us_rydu.sh` to download and verify the licensed bundle in one step.

| Preflight | Result and reproduction |
| --- | --- |
| Version | Published 2.0.0 is build 7. Every project setting now uses **2.0.1 / 9**, including the Live Activity extension. Build 8 was rejected; confirm build 9 is unused in App Store Connect before archiving. |
| Build and permissions | `node tools/check-launch-state.ts` checks nationwide offline coverage in the build flags, README, permission purpose, iPhone site page and store draft; Study stays disabled. English/Spanish location copy in `ios/RydAR/InfoPlist.xcstrings` names the United States. Camera explains the optional on-device surface check; Motion explains on-device braking detection; temporary Precise Location explains matching and timing. No Always Location string. Inspect with `python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb")))' ios/RydAR/Info.plist` or Xcode. |
| Privacy label | [Store draft](../app-store-copy.md) and [review checklist](app-store-checklist.md) agree that sharing starts off, begins only after the person taps Share on the Help map curves step, never applies in Teen mode, and needs no account. `ios/RydAR/PrivacyInfo.xcprivacy` declares **Precise Location** (a curve identifies a place) and **Other Usage Data** for app functionality and analytics; **Device ID** (App Attest) for app functionality. For v2 all three were unlinked. The v3 candidate conservatively marks Precise Location linked because a voluntarily sent support email may include a precise curve location and sender address; Device ID and Other Usage Data remain unlinked. Email Address and Customer Support are linked for app functionality only. None is used for tracking; no tracking domains; UserDefaults reason `CA92.1`. Optional pass counters remain separate from identifying support correspondence. Don't select “Data Not Collected.” Review the live App Privacy questionnaire against these answers before submission. |
| Background, entitlement, encryption | `UIBackgroundModes` is `location` and `audio` only. The app entitlement is production App Attest; background modes serve an active, user-started trip as described in the notes below. `ITSAppUsesNonExemptEncryption = false`; answer **No** to non-exempt encryption for this build (system transport/cryptography). Revisit if dependencies or cryptographic functions change. |
| Device and assets | `grep -e IPHONEOS_DEPLOYMENT_TARGET -e TARGETED_DEVICE_FAMILY ios/RydAR.xcodeproj/project.pbxproj` shows the iPhone-only target and iOS 17.0. `file ios/RydAR/Assets.xcassets/AppIcon.appiconset/AppIcon.png` reported a 1024 × 1024 RGB universal icon; launch uses the declared `UILaunchScreen` dictionary, not a custom launch image. `xcodebuild -version` on the Mac reported Xcode 27.2; [Apple's current upload floor](https://developer.apple.com/news/upcoming-requirements/) is Xcode 26 with the iOS 26 SDK. Validate both archived targets on the Mac. |
| Links | `curl -fsSL -o /dev/null -w '%{http_code} %{url_effective}\n' URL` returned **200** for `https://rydar.org/`, `https://rydar.org/data-and-privacy` and `https://github.com/aravhawk/RydAR/issues`. The website is the in-app About link and the recommended Support URL; there is no in-app /support link, and probing `https://rydar.org/support` returned **404**. See the Road reports note below; MX records are not proof that a mailbox exists. |

```sh
curl -fsSL 'https://itunes.apple.com/lookup?id=6827042655&country=us' | jq '.results[] | {version,minimumOsVersion}'
git show origin/main:ios/RydAR.xcodeproj/project.pbxproj | grep CURRENT_PROJECT_VERSION
grep -e MARKETING_VERSION -e CURRENT_PROJECT_VERSION ios/RydAR.xcodeproj/project.pbxproj
```

On the paired Mac, `xcodebuild -project ios/RydAR.xcodeproj -scheme RydAR -configuration Release -destination 'generic/platform=iOS' -showBuildSettings CODE_SIGNING_ALLOWED=NO` can confirm 2.0.1 / 9, iOS 17.0 deployment target and the selected SDK without signing or archiving.

Run the [corpus replay contract](drive-corpus.md) on the frozen candidate, including clean byte-diff, approved faults and [device checks](mac-checklist.md). Record the result and SHAs on the PR; confirm the archived resource hashes and that no RYDU or study configuration slipped in. Check model and data terms in the [model notice](../../ios/RydAR/MODEL_NOTICE.md) and [licensing inventory](../results/app-licensing.md).

Draft `67edb08` matched baseline `0112d44` on the Linux Arkansas clean smoke: 8 drives, 598 fixes, 16 warnings, zero changed fixes. The fault replay did **not** pass: 152 injected runs found 3 higher-speed, 4 repeat-warning and 1 warning-after-pass observations. This is not a full national or device result. Reproduce with Swift 6.2 and SQLite development headers:

```sh
WORK=$(mktemp -d)
python3 tools/replay/corpus_smoke.py "$WORK/arkansas.jsonl" fixtures/haden-rd.gpx fixtures/old-wire-approach.gpx
bash tools/replay/run_corpus.sh "$WORK/replay" "$WORK/arkansas.jsonl" --launch-only --fault-mode none
bash tools/replay/run_corpus.sh "$WORK/replay" "$WORK/arkansas.jsonl" --launch-only --fault-mode all --report-only
```

### Road reports and national coverage

**Road reports (historical v2 runbook; not current inbox verification):** `CurveReportMail.recipient` in `ios/RydAR/CurveReport.swift` is `road-reports@rydar.org`, which the [implementation handoff](../privacy/teen-and-release.md#g2-data-freshness-and-reports) identifies as unprovisioned. In Settings → Road reports, after saving a report, **Email my reports to RydAR** hands an encoded `mailto:` to the system default mail handler, preaddressed with the subject and a draft containing app version plus the newest 20 reports' category, optional curve ID, date and optional note. The app doesn't send it or remove the report. The user must press Send; with no handler there is no in-app fallback for the tap, and an unprovisioned address will not deliver. **Share my reports…** still opens the share sheet without a fixed recipient. Inspect `RoadReportScreens.swift` and `CurveReport.swift` to reproduce; the draft limit is `CurveReportMail.maxInEmail`. `dig +short MX rydar.org` found mail exchangers; curl cannot validate a `mailto:` recipient.

For v2 the old address was shipped. The v3 candidate uses `support@rydar.org` for support, privacy and road reports. Verify incoming delivery and a reply before release; do not treat the historical MX check as proof of the current mailbox. Preserve a private legacy route if available, and do not direct private reports to public GitHub Issues.

**Coverage decision:** All 50 states plus DC are bundled for offline use. Arkansas stays on its existing store. No hosted state pack, manifest URL, or in-app network request is needed for coverage. See [the bundled asset instructions](../OFFLINE_US.md#bundling-us_exactrydu-for-a-testflight-build).

## 2. Prepare the listing (maintainer)

Use the [paste-ready store fields and review notes](release-copy-v2.md). Keep the current app name and subtitle unless separately approved. Use `https://rydar.org/` for Support URL and `https://rydar.org/data-and-privacy` for Privacy Policy URL. Select manual release in App Store Connect if release should wait for approval.

Regenerate all eight [English and Spanish store screenshots](app-store-screenshots/README.md) on the nationwide build. Use the exact-head hosted screenshots tour as source material, confirm the required App Store device sizes, and check that the current copy and default high contrast are represented. The Spanish strings still need a native reviewer. Do not stretch screenshots or use simulator images to claim audible or physical behavior.

## 3. Sign and submit (Arav only)

1. On the Mac, use a clean checkout. Run:

   ```sh
   set -e
   git fetch origin conrad/release-v2-1
   ARCHIVE_SHA='<exact-build-8-sha-from-the-release-pr>'
   test "$(git rev-parse FETCH_HEAD)" = "$ARCHIVE_SHA"
   git switch --detach "$ARCHIVE_SHA"
   bash tools/ci/fetch_us_rydu.sh
   ```

   Stop if the SHA differs, the asset check fails, or the PR has no exact-head go verdict. After archiving, verify the archive says **2.0.1 / 9** for both the app and extension. In the archive, verify `Products/Applications/RydAR.app/us.rydu` is 197,717,693 bytes with SHA-256 `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617`.
2. Run `touch ~/rydar-swarm-PAUSE` before archiving. Open `ios/RydAR.xcodeproj`, choose **RydAR** and **Any iOS Device (arm64)**, check signing for the app and Live Activity, and verify build 9 is available. Choose **Product → Archive**. Remove the pause file with `rm ~/rydar-swarm-PAUSE` after archiving. In Organizer, confirm the archive's version/build and select **Validate App**. Resolve any errors before continuing.
3. In Organizer select **Distribute App → App Store Connect → Upload**. Keep the expected build number rather than letting Xcode silently change it. Wait for App Store Connect processing; optionally invite an internal TestFlight tester for a smoke test.
4. In **App Store Connect → Apps → RydAR → iOS**, create or open the **2.0.1** version. Select the processed build in **Build** and save. If prompted about export compliance, review the answer above.
5. Paste this exact 2.0.1 What’s New text: “Updated data sharing preference screen: a clearer setup step lets you choose whether to help map curves with anonymous data. Plus fixes and polish.” Add the review notes, matching locale screenshots and required review contact, and confirm Privacy answers. No test account is required.
6. **Pause before submitting.** Have the release owner merge and verify the live privacy policy as described below. The current production copy incorrectly says Teen trips use the same sharing switch; the release site corrects that. After the live check passes, choose **Add for Review**, open the submission and choose **Submit to App Review**. Confirm the version is waiting for review and record the selected build on the PR.

Budget **15–25 minutes hands-on** for these taps, plus unmeasured archive, processing, optional TestFlight and review waits. This is a planning estimate, not a timed run.

## 4. Merge and verify the site

1. **Maintainer:** Before handing over the PR, confirm there are no `conrad-temp-*` workflow files on the candidate (`git ls-tree -r --name-only origin/conrad/release-v2-1 .github/workflows`), including the two named in [Branches and CI](BRANCHES_AND_CI.md). Keep them on integration. Run the web suite, launch check and docs check on the actual release tree:

   ```sh
   (cd web && pnpm install --frozen-lockfile && pnpm run build && pnpm run check:seo && pnpm test)
   node tools/check-launch-state.ts
   python3 tools/ci/check_release_privacy.py
   uv run --with markdown-it-py python tools/ci/check_doc_links.py
   git diff --stat origin/main HEAD -- ios
   gitleaks git --redact --no-banner --log-opts='origin/main..HEAD' .
   ```

   Local checks do not imply a hosted green check. Don't deploy manually.
2. **Release owner:** With the exact build selected in App Store Connect, verify the pinned release PR targets **main** and its iOS tree matches the archived build. After approval and green checks, merge the verified PR head. Merging to main triggers Netlify production.
3. **Maintainer:** Verify Netlify deployed the merged SHA, then run `tools/ci/check_release_site.sh` against production. The smoke checks the Teen privacy sentence, app and state pages, state-neutral navigation and metadata, and permanent redirects from the removed Arkansas-only URLs.
4. **Maintainer:** After merge and successful post-deploy smoke, tag the merged **main** commit (not the old integration or draft HEAD). If an existing tag points elsewhere, stop; don't move it. Publishing a GitHub source release is separate from App Store distribution.

   ```sh
   git fetch origin main --tags
   git tag --no-sign -a v2.0.1 <merged-main-sha> -m "RydAR v2.0.1"
   git push origin refs/tags/v2.0.1
   gh release create v2.0.1 --repo aravhawk/rydar --verify-tag --title "RydAR v2.0.1"
   ```

   Confirm [issue #17](https://github.com/aravhawk/RydAR/issues/17) closed through the PR. If it hasn't closed automatically and the disposition is recorded, close it with the release link; don't close unresolved safety follow-ups. Delete the release branch after the merge, not integration.
