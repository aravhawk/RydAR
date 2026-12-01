# Release RydAR v2.0.0

Ship **Arkansas only**. This is a handoff, not a release authorization. Don't sign, upload, mark the PR ready, or merge until the exact candidate passes zero-diff replay and the Captain dispositions the [open safety and hardware gates](release-readiness-v2.md#gono-go-conditions). Green web checks don't establish warning safety or prove behavior on a real iPhone.

## 1. Verify the candidate (maintainer)

Freeze integration and run `tools/ci/make_release_branch.sh` from an updated integration checkout. The script leaves the current checkout alone, rebuilds from the fetched integration head, removes integration-only workflows and lease-pushes **only** `conrad/release-v2`. Run it only while the release PR is open (or before creating it); never use it to reopen a closed or merged release. Record the two SHAs it prints in the PR. Compare `git diff origin/conrad/integration origin/conrad/release-v2`: only the temporary workflow deletions should appear. If either SHA changes, repeat the gates before archiving.

| Preflight | Result and reproduction |
| --- | --- |
| Version | The [App Store listing](https://apps.apple.com/us/app/id6827042655) was publicly at **1.0.0**, minimum iOS **17.0**. The published source on main has build **5**; Apple's public lookup doesn't disclose build numbers. Project settings are now **2.0.0 / 6**, including the Live Activity extension. Before archiving, confirm **6** is unused and higher than the released build in App Store Connect → TestFlight; if not, bump every target together and re-freeze. Reproduce below. |
| Build and permissions | `node tools/check-launch-state.mjs` passed on Linux: Arkansas only in the build flags, README, permission purpose, iPhone site page and store draft; Study stays disabled. English/Spanish location copy in `ios/RydAR/InfoPlist.xcstrings` also says Arkansas. Camera explains the optional on-device surface check; Motion explains on-device braking detection; temporary Precise Location explains matching and timing. No Always Location string. Inspect with `python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb")))' ios/RydAR/Info.plist` or Xcode. |
| Privacy label | [Store draft](../app-store-copy.md) and [review checklist](app-store-checklist.md) agree that sharing starts off, never applies in Teen mode, and needs no account. `ios/RydAR/PrivacyInfo.xcprivacy` declares **Precise Location** (a curve identifies a place) and **Other Usage Data** for app functionality and analytics; **Device ID** (App Attest) for app functionality. All three are not linked to identity and not used for tracking; no tracking domains; UserDefaults reason `CA92.1`. Don't select “Data Not Collected.” Review the live App Privacy questionnaire against these answers before submission. |
| Background, entitlement, encryption | `UIBackgroundModes` is `location` and `audio` only. The app entitlement is production App Attest; background modes serve an active, user-started trip as described in the notes below. `ITSAppUsesNonExemptEncryption = false`; answer **No** to non-exempt encryption for this build (system transport/cryptography). Revisit if dependencies or cryptographic functions change. |
| Device and assets | `grep -e IPHONEOS_DEPLOYMENT_TARGET -e TARGETED_DEVICE_FAMILY ios/RydAR.xcodeproj/project.pbxproj` shows the iPhone-only target and iOS 17.0. `file ios/RydAR/Assets.xcassets/AppIcon.appiconset/AppIcon.png` reported a 1024 × 1024 RGB universal icon; launch uses the declared `UILaunchScreen` dictionary, not a custom launch image. `xcodebuild -version` on the Mac reported Xcode 27.2; [Apple's current upload floor](https://developer.apple.com/news/upcoming-requirements/) is Xcode 26 with the iOS 26 SDK. Validate both archived targets on the Mac. |
| Links | `curl -fsSL -o /dev/null -w '%{http_code} %{url_effective}\n' URL` returned **200** for `https://rydar.org/`, `https://rydar.org/data-and-privacy` and `https://github.com/aravhawk/RydAR/issues`. The website is the in-app About link and the recommended Support URL; there is no in-app /support link, and probing `https://rydar.org/support` returned **404**. See the Road reports note below; MX records are not proof that a mailbox exists. |

```sh
curl -fsSL 'https://itunes.apple.com/lookup?id=6827042655&country=us' | jq '.results[] | {version,minimumOsVersion}'
git show origin/main:ios/RydAR.xcodeproj/project.pbxproj | grep CURRENT_PROJECT_VERSION
grep -e MARKETING_VERSION -e CURRENT_PROJECT_VERSION ios/RydAR.xcodeproj/project.pbxproj
```

On the paired Mac, `xcodebuild -project ios/RydAR.xcodeproj -scheme RydAR -configuration Release -destination 'generic/platform=iOS' -showBuildSettings CODE_SIGNING_ALLOWED=NO` confirmed the draft app's 2.0.0 / 6, iOS 17.0 deployment target and SDK 27.2. This did not sign or archive a build.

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

Prefer provisioning a monitored mailbox and verifying a benign test delivery and reply; this avoids directing private reports to public tickets and needs no code change. If mailbox provisioning is declined, the [unapplied GitHub fallback patch](road-report-github.patch) changes the button to the verified public Issues page, with a public-data warning and no automatic sharing. GitHub requires sign-in to create an issue. Have the UI owner apply, localize, and test it; update review/store copy if the email option is removed.

**One coverage decision:** Leave both default flags off and keep Arkansas-only copy for 2.0.0 (recommended), or authorize the [nationwide hosting plan](nationwide-hosting-v2.md) and rerun the release gates before freezing a different build. Don't claim nationwide app coverage because the website lists curve data for the whole US.

## 2. Prepare the listing (maintainer)

Use the [paste-ready store fields and review notes](release-copy-v2.md). Keep the current app name and subtitle unless separately approved. Use `https://rydar.org/` for Support URL and `https://rydar.org/data-and-privacy` for Privacy Policy URL. Select manual release in App Store Connect if release should wait for approval.

Use [English and Spanish simulator screenshots](app-store-screenshots/README.md). Do not stretch screenshots into another device size or use simulator images to claim audible or physical behavior. See the screenshot handoff for device sizes and capture evidence.

## 3. Sign and submit (Arav only)

1. On the Mac, check out the exact frozen `conrad/release-v2` SHA. Open `ios/RydAR.xcodeproj`, choose the **RydAR** scheme and **Any iOS Device (arm64)**, and check Signing & Capabilities for the app and Live Activity extension. Use the existing registered team and bundle IDs. Confirm build number availability in App Store Connect.
2. Choose **Product → Archive**. In Organizer, confirm the archive's version/build against the PR and select **Validate App**. Resolve issues before continuing; don't click past identity, capability, or version errors.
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
   uv run --with markdown-it-py python tools/ci/check_doc_links.py
   git diff --check origin/conrad/integration HEAD
   gitleaks git --redact --no-banner --log-opts='origin/main..HEAD' .
   ```

   On Linux, draft `67edb08` passed web build/SEO (133 crawlable pages: 51 state/DC and 75 Arkansas county pages), web tests (95/95), launch state, link check and the redacted Gitleaks history scan. This is local verification, not GitHub Actions: GitGuardian was neutral, and no Vercel preview was attached. The standalone Render preview is described below. Don't deploy manually.
2. **Arav only:** With the exact build selected in App Store Connect, open the release PR, check its base is **main** and its head is the archived SHA, then choose **Ready for review → Merge → Confirm merge** when gates are satisfied. Estimate **2 minutes** hands-on, excluding checks. GitHub merging to main triggers Vercel production deployment; don't manually deploy. The site changes to the redesigned homepage and public information pages, state index and state/DC overviews, new Arkansas county URLs, separate interactive Arkansas map, updated privacy/app copy, social cards and sitemap. Old Arkansas map/county URLs redirect; state pages do not mean the iPhone app warns outside Arkansas. Reproduce the page delta with `git diff --name-status origin/main...origin/conrad/release-v2 -- web/public web/vercel.json` before merge.
3. **Maintainer:** Confirm Vercel deployed the merged SHA and run `tools/ci/check_release_site.sh` against live; investigate failed content or redirects before App Review. The automatic [Render PR preview](https://rydar-pr-41.onrender.com/) serves the new pages but returned **404** instead of the Vercel-configured **308** on the old Arkansas URL; Render's adapter does not implement those redirects. Reproduce with `tools/ci/check_release_site.sh https://rydar-pr-41.onrender.com`. Vercel route declarations passed the SEO check; verify real HTTP redirects after merge. Check the deployed app, privacy, state, and map pages by opening them; the smoke script checks HTTP facts, not rendering.
4. **Maintainer:** After merge and successful post-deploy smoke, tag the merged **main** commit (not the old integration or draft HEAD). If an existing tag points elsewhere, stop; don't move it. Publishing a GitHub source release is separate from App Store distribution.

   ```sh
   git fetch origin main --tags
   git tag --no-sign -a v2.0.0 <merged-main-sha> -m "RydAR v2.0.0"
   git push origin refs/tags/v2.0.0
   gh release create v2.0.0 --repo aravhawk/rydar --verify-tag --title "RydAR v2.0.0" --notes-file docs/maintainers/release-notes-v2.md
   ```

   Confirm [issue #17](https://github.com/aravhawk/RydAR/issues/17) closed through the PR. If it hasn't closed automatically and the disposition is recorded, close it with the release link; don't close unresolved safety follow-ups. Delete the release branch after the merge, not integration.
