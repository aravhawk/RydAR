import assert from 'node:assert/strict';
import { cp, mkdtemp, readFile, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { checkLaunchState, checkStudyGate } from '../../tools/check-launch-state.ts';

const repo = fileURLToPath(new URL('../../', import.meta.url));
const files = ['ios/RydAR/StudyBuild.swift', 'ios/RydAR/SettingsScreen.swift', 'ios/RydAR/StudyModel.swift', 'ios/RydAR.xcodeproj/project.pbxproj', 'ios/RydAR.xcodeproj/xcshareddata/xcschemes/RydAR.xcscheme', 'ios/RydAR/MultiStateCoverage.swift', 'ios/RydAR/RydUStore.swift', 'ios/RydAR/StatePacks.swift', 'ios/RydAR/Info.plist', 'README.md', 'web/content/app.ts', 'web/.next/server/app/iphone-app.html', 'docs/app-store-copy.md'];

async function sandbox(mutate: Record<string, (source: string) => string> = {}) {
  const dir = await mkdtemp(join(tmpdir(), 'launch-'));
  for (const f of files) {
    await cp(repo + f, join(dir, f), { recursive: true });
  }
  for (const [file, fn] of Object.entries(mutate)) {
    const path = join(dir, file);
    await writeFile(path, fn(await readFile(path, 'utf8')));
  }
  return dir + '/';
}

test('shipping coverage uses the offline file and never a state-pack host', async () => {
  assert.match(await readFile(repo + 'ios/RydAR/RydUStore.swift', 'utf8'), /static let defaultEnabled = true/);
  assert.match(await readFile(repo + 'ios/RydAR/MultiStateCoverage.swift', 'utf8'), /static let defaultEnabled = false/);
  assert.match(await readFile(repo + 'ios/RydAR/StatePacks.swift', 'utf8'), /static let defaultManifestURL: String\? = nil/);
});

test('the shipped launch state is consistent', async () => {
  assert.deepEqual(await checkLaunchState(repo), []);
});

test('a flag flipped on without a pack host fails', async () => {
  const dir = await sandbox({ 'ios/RydAR/MultiStateCoverage.swift': (s: string) => s.replace('defaultEnabled = false', 'defaultEnabled = true') });
  const errors = await checkLaunchState(dir);
  assert.ok(errors.some((e) => /defaultManifestURL is nil/.test(e)));
  assert.ok(errors.some((e) => /disable hosted state packs/.test(e)));
});

test('disabling the offline US file while public copy says nationwide fails', async () => {
  const dir = await sandbox({ 'ios/RydAR/RydUStore.swift': (s: string) => s.replace('static let defaultEnabled = true', 'static let defaultEnabled = false') });
  const errors = await checkLaunchState(dir);
  assert.ok(errors.some((e) => /README/.test(e)));
  assert.ok(errors.some((e) => /app\.ts/.test(e)));
  assert.ok(!errors.some((e) => /defaultManifestURL/.test(e)), 'the offline file needs no pack host');
});

test('a stale Arkansas-only purpose string fails', async () => {
  const dir = await sandbox({ 'ios/RydAR/Info.plist': (s: string) => s.replaceAll('in the United States', '(Arkansas today)') });
  assert.ok((await checkLaunchState(dir)).some((e) => /purpose string/.test(e)));
});

test('a README that disagrees fails', async () => {
  const dir = await sandbox({ 'README.md': (s: string) => s.replace('Launch coverage: nationwide', 'Launch coverage: Arkansas only') });
  assert.ok((await checkLaunchState(dir)).some((e) => /README/.test(e)));
});

test('site copy that drifts from the app flag fails', async () => {
  const dir = await sandbox({ 'web/content/app.ts': (s: string) => s.replace('nationwide: true', 'nationwide: false') });
  assert.ok((await checkLaunchState(dir)).some((e) => /app\.ts/.test(e)));
});

test('study mode is gated in the shipped configuration', async () => {
  assert.deepEqual(await checkStudyGate(repo), []);
});

test('turning STUDY_ENABLED on in the project, or ungating Settings, fails', async () => {
  const onInProject = await sandbox({ 'ios/RydAR.xcodeproj/project.pbxproj': (s: string) => s.replace('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)"', 'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG STUDY_ENABLED $(inherited)"') });
  assert.ok((await checkStudyGate(onInProject)).some((e) => /project.pbxproj/.test(e)));
  const ungated = await sandbox({ 'ios/RydAR/SettingsScreen.swift': (s: string) => s.replace('if StudyBuild.isAvailable {', 'if true {') });
  assert.ok((await checkStudyGate(ungated)).some((e) => /Settings must show/.test(e)));
  const alwaysOn = await sandbox({ 'ios/RydAR/StudyBuild.swift': (s: string) => s.replace('return false', 'return true') });
  assert.ok((await checkStudyGate(alwaysOn)).some((e) => /StudyBuild.isAvailable/.test(e)));
});
