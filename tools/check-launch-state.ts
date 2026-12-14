#!/usr/bin/env node
// One launch state, checked from the sources that state it. Fails when the Swift flag, the pack
// host, the README, the location purpose string, or the site copy disagree.
// Usage: node tools/check-launch-state.ts   (run from anywhere; CI runs it through web/test)
import { readFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));

export async function checkLaunchState(rootDir = root) {
  const rd = (p: string) => readFileSync(rootDir + p, 'utf8');
  const errors = [];
  const flag = rd('ios/RydAR/MultiStateCoverage.swift').match(/static let defaultEnabled = (true|false)/)?.[1];
  const manifest = rd('ios/RydAR/StatePacks.swift').match(/static let defaultManifestURL: String\? = (nil|"[^"]+")/)?.[1];
  if (!flag) errors.push('MultiStateFlag.defaultEnabled not found');
  if (!manifest) errors.push('StatePackManager.defaultManifestURL not found');
  if (errors.length) return errors;
  const offline = (() => {
    try { return rd('ios/RydAR/RydUStore.swift').match(/static let defaultEnabled = (true|false)/)?.[1] === 'true'; } catch { return false; }
  })();
  const nationwide = flag === 'true' || offline;
  const hasHost = manifest !== 'nil';
  if (!offline) errors.push('the v2.0.0 launch requires OfflineUSFlag.defaultEnabled = true');
  if (flag !== 'false' || hasHost) errors.push('offline launch must disable hosted state packs');

  if (flag === 'true' && !hasHost) errors.push('flag is ON but defaultManifestURL is nil: Settings would offer downloads that cannot work');
  if (flag !== 'true' && hasHost) errors.push('flag is OFF but defaultManifestURL is set: a pack host exists that no build uses');

  const want = nationwide ? 'nationwide' : 'Arkansas only';
  const readme = rd('README.md').match(/Launch coverage: (Arkansas only|nationwide)/i)?.[1]?.toLowerCase();
  if (readme !== want.toLowerCase()) errors.push(`README says "Launch coverage: ${readme ?? 'missing'}" but the build is ${want}`);

  const plist = rd('ios/RydAR/Info.plist');
  const purpose = plist.match(/<key>NSLocationWhenInUseUsageDescription<\/key>\s*<string>([^<]*)<\/string>/)?.[1] ?? '';
  if (!purpose) errors.push('NSLocationWhenInUseUsageDescription missing');
  if (!nationwide && !/Arkansas/.test(purpose)) errors.push('purpose string must name Arkansas while the launch is Arkansas only');
  if (nationwide && /check that you are in Arkansas|Arkansas today/.test(purpose)) errors.push('purpose string still describes an Arkansas-only app');
  if (/Arkansas/.test(purpose) && /nationwide|every state|any state/i.test(purpose)) errors.push('purpose string contradicts itself');

  const appSource = rd('web/content/app.ts');
  const siteNationwide = appSource.match(/appCoverage = \{ nationwide: (true|false)/)?.[1];
  if (siteNationwide !== String(nationwide)) errors.push(`web/content/app.ts appCoverage.nationwide=${siteNationwide} but the app ships ${nationwide ? 'nationwide (state-pack flag or offline US file on by default)' : 'Arkansas only'}`);

  const page = rd('web/.next/server/app/iphone-app.html');
  if (!nationwide) {
    if (!/Arkansas roads today/.test(page)) errors.push('built iphone-app page does not say the app works on Arkansas roads today');
    if (/growing to every state|app warns on roads across the United States/.test(page)) errors.push('built iphone-app page claims more than Arkansas');
  } else if (/Arkansas roads today/.test(page)) {
    errors.push('built iphone-app page still says Arkansas only');
  }
  const store = rd('docs/app-store-copy.md');
  if (!nationwide && !/Arkansas roads today/.test(store)) errors.push('docs/app-store-copy.md does not say the app warns on Arkansas roads today');
  if (nationwide && /Arkansas roads today|warns on Arkansas roads only/.test(store)) errors.push('docs/app-store-copy.md still describes an Arkansas-only app');
  return errors;
}

// Study mode must stay out of every shipped configuration: no project setting, scheme, or plist may
// turn on STUDY_ENABLED, and the only way in is the explicit compile flag a study build passes.
export async function checkStudyGate(rootDir = root) {
  const rd = (p: string) => readFileSync(rootDir + p, 'utf8');
  const errors = [];
  const gate = rd('ios/RydAR/StudyBuild.swift');
  if (!/#if STUDY_ENABLED\s+return true\s+#else\s+return false\s+#endif/.test(gate)) errors.push('StudyBuild.isAvailable must be true only under #if STUDY_ENABLED');
  for (const f of ['ios/RydAR.xcodeproj/project.pbxproj', 'ios/RydAR.xcodeproj/xcshareddata/xcschemes/RydAR.xcscheme', 'ios/RydAR/Info.plist']) {
    if (/STUDY_ENABLED/.test(rd(f))) errors.push(`${f} enables STUDY_ENABLED: a normal build would ship study mode`);
  }
  if (!/if StudyBuild\.isAvailable \{\s+StudySettingsSection\(\)/.test(rd('ios/RydAR/SettingsScreen.swift'))) errors.push('Settings must show StudySettingsSection only under StudyBuild.isAvailable');
  if (!/var isActive: Bool \{ available && enabled && hasConsented \}/.test(rd('ios/RydAR/StudyModel.swift'))) errors.push('StudySettings.isActive must require availability, opt-in and consent');
  return errors;
}

export async function checkReleaseDefaults(rootDir = root) {
  const expected: [string, RegExp, string][] = [
    ['CompactCurveStore', /static var isEnabled: Bool \{\s*UserDefaults\.standard\.bool\(forKey: defaultsKey\)\s*\}/, 'must require an explicit opt-in'],
    ['CrossingGuard', /static let defaultEnabled = false\b/, 'must keep CrossingGuard off'],
    ['Personalization', /static let defaultEnabled = false\b/, 'must keep PersonalizationFlag off'],
    ['HelpMapCurvesScreen', /onAnswer\(true\)[\s\S]*onAnswer\(false\)/, 'must offer both Share and Not now, with nothing preselected'],
    ['UploadConsent', /guard mode != \.under18 else \{ return false \}/, 'must never let a teen trip upload'],
    ...['ContentView', 'SettingsScreen'].map((name): [string, RegExp, string] => [
      name, /@AppStorage\(UploadConsent\.optInKey\) private var uploadOptIn = false\b/, 'must keep sharing off without consent',
    ]),
  ];
  const forbidden: [string, RegExp, string][] = [
    ['OnboardingScreen', /optInKey|UploadConsent\.answer|shareCurves/, 'must not record or preselect a sharing choice; only the Help map curves step may'],
  ];
  return [
    ...expected.flatMap(([file, pattern, requirement]) =>
      pattern.test(readFileSync(`${rootDir}ios/RydAR/${file}.swift`, 'utf8'))
        ? [] : [`${file}.swift ${requirement}`]),
    ...forbidden.flatMap(([file, pattern, requirement]) =>
      pattern.test(readFileSync(`${rootDir}ios/RydAR/${file}.swift`, 'utf8'))
        ? [`${file}.swift ${requirement}`] : []),
  ];
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const errors = [...(await checkLaunchState()), ...(await checkStudyGate()), ...(await checkReleaseDefaults())];
  if (errors.length) {
    console.error('Launch state is inconsistent:\n- ' + errors.join('\n- '));
    process.exit(1);
  }
  console.log('Launch state, study gate and release defaults consistent.');
}
