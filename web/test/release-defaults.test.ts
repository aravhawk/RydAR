import assert from 'node:assert/strict';
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { checkReleaseDefaults } from '../../tools/check-launch-state.ts';

const repo = fileURLToPath(new URL('../../', import.meta.url));
const files = [
  'ios/RydAR/CompactCurveStore.swift',
  'ios/RydAR/CrossingGuard.swift',
  'ios/RydAR/Personalization.swift',
  'ios/RydAR/OnboardingScreen.swift',
  'ios/RydAR/HelpMapCurvesScreen.swift',
  'ios/RydAR/UploadConsent.swift',
  'ios/RydAR/SettingsScreen.swift',
  'ios/RydAR/ContentView.swift',
];

test('warning and consent defaults match the reviewed release', async (t) => {
  assert.deepEqual(await checkReleaseDefaults(repo), []);
  const dir = await mkdtemp(join(tmpdir(), 'release-defaults-'));
  t.after(() => rm(dir, { recursive: true }));
  for (const file of files) {
    const target = join(dir, file);
    await mkdir(dirname(target), { recursive: true });
    await cp(repo + file, target);
  }
  for (const [name, before, after, expected] of [
    ['CompactCurveStore', 'UserDefaults.standard.bool(forKey: defaultsKey)', 'true', /CompactCurveStore/],
    ['CrossingGuard', 'defaultEnabled = false', 'defaultEnabled = true', /CrossingGuard/],
    ['Personalization', 'defaultEnabled = false', 'defaultEnabled = true', /PersonalizationFlag/],
    ['OnboardingScreen', 'onContinue()\n            } label', 'UserDefaults.standard.set(true, forKey: UploadConsent.optInKey)\n                onContinue()\n            } label', /OnboardingScreen/],
    ['HelpMapCurvesScreen', 'onAnswer(true)', 'onAnswer(false)', /HelpMapCurvesScreen/],
    ['UploadConsent', 'guard mode != .under18 else { return false }', '', /UploadConsent/],
    ['SettingsScreen', 'uploadOptIn = false', 'uploadOptIn = true', /SettingsScreen/],
    ['ContentView', 'uploadOptIn = false', 'uploadOptIn = true', /ContentView/],
  ] as const) {
    const path = join(dir, 'ios/RydAR', `${name}.swift`);
    const original = await readFile(path, 'utf8');
    assert.ok(original.includes(before), before);
    await writeFile(path, original.replace(before, after));
    const errors = await checkReleaseDefaults(`${dir}/`);
    assert.equal(errors.length, 1);
    assert.match(errors[0], expected);
    await writeFile(path, original);
  }
});
