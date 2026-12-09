# Release RydAR v2.0.0

> **2.0.1 (build 8)** on `conrad/integration` adds the one-screen **Help map curves** sharing step and bumps the project to **2.0.1 / 8** (all ten entries). Nothing else changes. Everything below describes the pinned 2.0.0 build 7 unless it says otherwise; the App Store privacy label does not change for 2.0.1.

Ship **nationwide and offline** as v2.0.0 build 7. Build 6 was uploaded but is not for submission. This is a handoff, not a release authorization. Don't sign, upload, mark the PR ready, or merge until the exact candidate passes zero-diff replay and the Captain dispositions the [open safety and hardware gates](release-readiness-v2.md#gono-go-conditions). Green web checks don't establish warning safety or prove behavior on a real iPhone.

## 1. Verify the candidate (maintainer)

Build 7 supersedes the old build 6 pin. The frozen product tree comes from promotion commit `c466bcc26e957e615515d375282e21b9c304c41e`; the exact archive SHA (including this handoff) and its gate results are pinned in [RydAR#41](https://github.com/aravhawk/RydAR/pull/41). Archive only that verified `conrad/release-v2` SHA, never moving integration. Before opening Xcode, `bash tools/ci/fetch_us_rydu.sh` downloads and verifies the exact licensed resource, or verifies the existing file without downloading it again.

Do not merge directly into `conrad/release-v2`. The only way to replace it is an explicitly authorized rebuild with `tools/ci/make_release_branch.sh`; if main has diverged, use `--local-only`, reconcile with main and reverify before a lease-push. Do not rebuild this pinned v2.0.0 release from moving integration; post-release work goes only into `conrad/integration` for v2.0.1. Do not reopen a closed or merged release PR.

| Preflight | Result and reproduction |
| --- | --- |
| Version | The [App Store listing](https://apps.apple.com/us/app/id6827042655) was publicly at **1.0.0**, minimum iOS **17.0**. The published source on main has build **5**; Apple's public lookup doesn't disclose build numbers. Project settings are now **2.0.0 / 7**, including the Live Activity extension. Before archiving, confirm **7** is unused and higher than the released build in App Store Connect → TestFlight; if not, bump every target together and re-freeze. Reproduce below. |
| Build and permissions | `node tools/check-launch-state.mjs` checks nationwide offline coverage in the build flags, README, permission purpose, iPhone site page and store draft; Study stays disabled. English/Spanish location copy in `ios/RydAR/InfoPlist.xcstrings` names the United States. Camera explains the optional on-device surface check; Motion explains on-device braking detection; temporary Precise Location explains matching and timing. No Always Location string. Inspect with `python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb")))' ios/RydAR/Info.plist` or Xcode. |
| Privacy label | [Store draft](../app-store-copy.md) and [review checklist](app-store-checklist.md) agree that sharing starts off, begins only after the person taps Share on the Help map curves step, never applies in Teen mode, and needs no account. `ios/RydAR/PrivacyInfo.xcprivacy` declares **Precise Location** (a curve identifies a place) and **Other Usage Data** for app functionality and analytics; **Device ID** (App Attest) for app functionality. All three are not linked to identity and not used for tracking; no tracking domains; UserDefaults reason `CA92.1`. Don't select “Data Not Collected.” Review the live App Privacy questionnaire against these answers before submission. |
| Background, entitlement, encryption | `UIBackgroundModes` is `location` and `audio` only. The app entitlement is production App Attest; background modes serve an active, user-started trip as described in the notes below. `ITSAppUsesNonExemptEncryption = false`; answer **No** to non-exempt encryption for this build (system transport/cryptography). Revisit if dependencies or cryptographic functions change. |
| Device and assets | `grep -e IPHONEOS_DEPLOYMENT_TARGET -e TARGETED_DEVICE_FAMILY ios/RydAR.xcodeproj/project.pbxproj` shows the iPhone-only target and iOS 17.0. `file ios/RydAR/Assets.xcassets/AppIcon.appiconset/AppIcon.png` reported a 1024 × 1024 RGB universal icon; launch uses the declared `UILaunchScreen` dictionary, not a custom launch image. `xcodebuild -version` on the Mac reported Xcode 27.2; [Apple's current upload floor](https://developer.apple.com/news/upcoming-requirements/) is Xcode 26 with the iOS 26 SDK. Validate both archived targets on the Mac. |
| Links | `curl -fsSL -o /dev/null -w '%{http_code} %{url_effective}\n' URL` returned **200** for `https://rydar.org/`, `https://rydar.org/data-and-privacy` and `https://github.com/aravhawk/RydAR/issues`. The website is the in-app About link and the recommended Support URL; there is no in-app /support link, and probing `https://rydar.org/support` returned **404**. See the Road reports note below; MX records are not proof that a mailbox exists. |

```sh
curl -fsSL 'https://itunes.apple.com/lookup?id=6827042655&country=us' | jq '.results[] | {version,minimumOsVersion}'
git show origin/main:ios/RydAR.xcodeproj/project.pbxproj | grep CURRENT_PROJECT_VERSION
grep -e MARKETING_VERSION -e CURRENT_PROJECT_VERSION ios/RydAR.xcodeproj/project.pbxproj
```

On the paired Mac, `xcodebuild -project ios/RydAR.xcodeproj -scheme RydAR -configuration Release -destination 'generic/platform=iOS' -showBuildSettings CODE_SIGNING_ALLOWED=NO` can confirm 2.0.0 / 7, iOS 17.0 deployment target and the selected SDK without signing or archiving.

Run the [corpus replay contract](drive-corpus.md) on the frozen candidate, including clean byte-diff, approved faults and [device checks](mac-checklist.md). Record the result and SHAs on the PR; confirm the archived resource hashes and that no RYDU or study configuration slipped in. Check model and data terms in the [model notice](../../ios/RydAR/MODEL_NOTICE.md) and [licensing inventory](../results/app-licensing.md).

Draft `67edb08` matched baseline `0112d44` on the Linux Arkansas clean smoke: 8 drives, 598 fixes, 16 warnings, zero changed fixes. The fault replay did **not** pass: 152 injected runs found 3 higher-speed, 4 repeat-warning and 1 warning-after-pass observations. This is not a full national or device result. Reproduce with Swift 6.2 and SQLite development headers:

```sh
WORK=$(mktemp -d)
python3 tools/replay/corpus_smoke.py "$WORK/arkansas.jsonl" fixtures/haden-rd.gpx fixtures/old-wire-approach.gpx
bash tools/replay/run_corpus.sh "$WORK/replay" "$WORK/arkansas.jsonl" --launch-only --fault-mode none
bash tools/replay/run_corpus.sh "$WORK/replay" "$WORK/arkansas.jsonl" --launch-only --fault-mode all --report-only
```

### Road reports and national coverage

**Road reports:** `CurveReportMail.recipient` in `ios/RydAR/CurveReport.swift` is `road-reports@rydar.org`, which the [implementation handoff](../privacy/teen-and-release.md#g2-data-freshness-and-reports) identifies as unprovisioned. In Settings → Road reports, after saving a report, **Email my reports to RydAR** hands an encoded `mailto:` to the system default mail handler, preaddressed with the subject and a draft containing app version plus the newest 20 reports' category, optional curve ID, date and optional note. The app doesn't send it or remove the report. The user must press Send; with no handler there is no in-app fallback for the tap, and an unprovisioned address will not deliver. **Share my reports…** still opens the share sheet without a fixed recipient. Inspect `RoadReportScreens.swift` and `CurveReport.swift` to reproduce; the draft limit is `CurveReportMail.maxInEmail`. `dig +short MX rydar.org` found mail exchangers; curl cannot validate a `mailto:` recipient.

Leave the in-app address unchanged. Arav provisions and monitors the mailbox, then verifies benign test delivery and a reply. Do not apply the historical GitHub fallback patch.

**Coverage decision:** All 50 states plus DC are bundled for offline use. Arkansas stays on its existing store. No hosted state pack, manifest URL, or in-app network request is needed for coverage. See [the bundled asset instructions](../OFFLINE_US.md#bundling-us_exactrydu-for-a-testflight-build).

## 2. Prepare the listing (maintainer)

Use the [paste-ready store fields and review notes](release-copy-v2.md). Keep the current app name and subtitle unless separately approved. Use `https://rydar.org/` for Support URL and `https://rydar.org/data-and-privacy` for Privacy Policy URL. Select manual release in App Store Connect if release should wait for approval.

Regenerate all eight [English and Spanish store screenshots](app-store-screenshots/README.md) on the nationwide build. Use the exact-head hosted screenshots tour as source material, confirm the required App Store device sizes, and check that the current copy and default high contrast are represented. The Spanish strings still need a native reviewer. Do not stretch screenshots or use simulator images to claim audible or physical behavior.

## 3. Sign and submit (Arav only)

1. On the Mac, use a clean checkout. Run:

   ```sh
   set -e
   git fetch origin conrad/release-v2
   ARCHIVE_SHA='<exact-build-7-sha-from-rydar-pr-41>'
   test "$(git rev-parse FETCH_HEAD)" = "$ARCHIVE_SHA"
   git switch --detach "$ARCHIVE_SHA"
   bash tools/ci/fetch_us_rydu.sh
   ```

   Stop if the SHA differs, the asset check fails, or the PR has no exact-head go verdict. After archiving, verify the archive says **2.0.0 / 7** for both the app and extension. In the archive, verify `Products/Applications/RydAR.app/us.rydu` is 197,717,693 bytes with SHA-256 `d928ca8ed16a751e18a4a6f7cdfe90dc16f2cc056193f9dc2e87ed0dab2af617`.
2. Run `touch ~/rydar-swarm-PAUSE` before archiving. Open `ios/RydAR.xcodeproj`, choose **RydAR** and **Any iOS Device (arm64)**, check signing for the app and Live Activity, and verify build 7 is available. Choose **Product → Archive**. Remove the pause file with `rm ~/rydar-swarm-PAUSE` after archiving. In Organizer, confirm the archive's version/build and select **Validate App**. Resolve any errors before continuing.
3. In Organizer select **Distribute App → App Store Connect → Upload**. Keep the expected build number rather than letting Xcode silently change it. Wait for App Store Connect processing; optionally invite an internal TestFlight tester for a smoke test.
4. In **App Store Connect → Apps → RydAR → iOS**, create or open the **2.0.0** version. Select the processed build in **Build** and save. If prompted about export compliance, review the answer above.
5. Paste the prepared listing fields and review notes, attach the matching locale screenshots, confirm Privacy answers and add the required review contact. No test account is required.
6. **Pause before submitting.** Have the release owner merge and verify the live privacy policy as described below. The current production copy incorrectly says Teen trips use the same sharing switch; the release site corrects that. After the live check passes, choose **Add for Review**, open the submission and choose **Submit to App Review**. Confirm the version is waiting for review and record the selected build on the PR.

Budget **15–25 minutes hands-on** for these taps, plus unmeasured archive, processing, optional TestFlight and review waits. This is a planning estimate, not a timed run.

## 4. Merge and verify the site

1. **Maintainer:** Before handing over the PR, confirm there are no `conrad-temp-*` workflow files on the candidate (`git ls-tree -r --name-only origin/conrad/release-v2 .github/workflows`), including the two named in [Branches and CI](BRANCHES_AND_CI.md). Keep them on integration. Run the web suite, launch check and docs check on the actual release tree:

   ```sh
   (cd web && npm ci && npm run build && npm run check:seo && npm test)
   node tools/check-launch-state.mjs
   python3 tools/ci/check_release_privacy.py
   uv run --with markdown-it-py python tools/ci/check_doc_links.py
   git diff --exit-code 91a26d301617de5df2746dfefeb28c79534f3009 HEAD -- ios
   gitleaks git --redact --no-banner --log-opts='origin/main..HEAD' .
   ```

   Local checks do not imply a hosted green check. Don't deploy manually.
2. **Arav only:** With the exact build selected in App Store Connect, open PR #41, check its base is **main** and its head is the archived SHA, then choose **Ready for review → Merge → Confirm merge** once gates pass. Estimate **2 minutes** hands-on. Merging to main triggers Netlify production. The release adds the redesigned homepage, state and D.C. directory, Arkansas county pages and map, and updated app/privacy copy. The site directory and the bundled app coverage are nationwide. Review the delta with `git diff --name-status origin/main...origin/conrad/release-v2 -- web/public netlify.toml`.
3. **Maintainer:** Verify Netlify deployed the merged SHA, then run `tools/ci/check_release_site.sh` against production before App Review. The smoke checks the Teen privacy sentence, app/state/map pages, and permanent redirects from the legacy Arkansas URLs. Run it against a Netlify preview first if one exists.
4. **Maintainer:** After merge and successful post-deploy smoke, tag the merged **main** commit (not the old integration or draft HEAD). If an existing tag points elsewhere, stop; don't move it. Publishing a GitHub source release is separate from App Store distribution.

   ```sh
   git fetch origin main --tags
   git tag --no-sign -a v2.0.0 <merged-main-sha> -m "RydAR v2.0.0"
   git push origin refs/tags/v2.0.0
   gh release create v2.0.0 --repo aravhawk/rydar --verify-tag --title "RydAR v2.0.0" --notes-file docs/maintainers/release-notes-v2.md
   ```

   Confirm [issue #17](https://github.com/aravhawk/RydAR/issues/17) closed through the PR. If it hasn't closed automatically and the disposition is recorded, close it with the release link; don't close unresolved safety follow-ups. Delete the release branch after the merge, not integration.
