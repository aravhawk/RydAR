#!/usr/bin/env node
// One launch state, checked from the sources that state it. Fails when the Swift flag, the pack
// host, the README, the location purpose string, or the site copy disagree.
// Usage: node tools/check-launch-state.mjs   (run from anywhere; CI runs it through web/test)
import { readFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const read = (p) => readFileSync(root + p, 'utf8');

export async function checkLaunchState(rootDir = root) {
  const rd = (p) => readFileSync(rootDir + p, 'utf8');
  const errors = [];
  const flag = rd('ios/RydAR/MultiStateCoverage.swift').match(/static let defaultEnabled = (true|false)/)?.[1];
  const manifest = rd('ios/RydAR/StatePacks.swift').match(/static let defaultManifestURL: String\? = (nil|"[^"]+")/)?.[1];
  if (!flag) errors.push('MultiStateFlag.defaultEnabled not found');
  if (!manifest) errors.push('StatePackManager.defaultManifestURL not found');
  if (errors.length) return errors;
  const nationwide = flag === 'true';
  const hasHost = manifest !== 'nil';

  if (nationwide && !hasHost) errors.push('flag is ON but defaultManifestURL is nil: Settings would offer downloads that cannot work');
  if (!nationwide && hasHost) errors.push('flag is OFF but defaultManifestURL is set: a pack host exists that no build uses');

  const want = nationwide ? 'nationwide' : 'Arkansas only';
  const readme = rd('README.md').match(/Launch coverage: (Arkansas only|nationwide)/i)?.[1]?.toLowerCase();
  if (readme !== want.toLowerCase()) errors.push(`README says "Launch coverage: ${readme ?? 'missing'}" but the build is ${want}`);

  const plist = rd('ios/RydAR/Info.plist');
  const purpose = plist.match(/<key>NSLocationWhenInUseUsageDescription<\/key>\s*<string>([^<]*)<\/string>/)?.[1] ?? '';
  if (!purpose) errors.push('NSLocationWhenInUseUsageDescription missing');
  if (!nationwide && !/Arkansas/.test(purpose)) errors.push('purpose string must name Arkansas while the launch is Arkansas only');
  if (nationwide && /check that you are in Arkansas|Arkansas today/.test(purpose)) errors.push('purpose string still describes an Arkansas-only app');
  if (/Arkansas/.test(purpose) && /nationwide|every state|any state/i.test(purpose)) errors.push('purpose string contradicts itself');

  const appMjs = rd('web/content/app.mjs');
  const siteNationwide = appMjs.match(/appCoverage = \{ nationwide: (true|false)/)?.[1];
  if (siteNationwide !== flag) errors.push(`web/content/app.mjs appCoverage.nationwide=${siteNationwide} but the app flag default is ${flag}`);

  const page = rd('web/public/iphone-app.html');
  if (!nationwide) {
    if (!/Arkansas roads today/.test(page)) errors.push('built iphone-app page does not say the app works on Arkansas roads today');
    if (/growing to every state|app warns on roads across the United States/.test(page)) errors.push('built iphone-app page claims more than Arkansas');
  } else if (/Arkansas roads today/.test(page)) {
    errors.push('built iphone-app page still says Arkansas only');
  }
  const store = rd('docs/app-store-copy.md');
  if (!nationwide && !/Arkansas roads today/.test(store)) errors.push('docs/app-store-copy.md does not say the app warns on Arkansas roads today');
  return errors;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const errors = await checkLaunchState();
  if (errors.length) {
    console.error('Launch state is inconsistent:\n- ' + errors.join('\n- '));
    process.exit(1);
  }
  console.log('Launch state consistent.');
}
