import assert from 'node:assert/strict';
import { cp, mkdtemp, readFile, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { checkLaunchState } from '../../tools/check-launch-state.mjs';

const repo = fileURLToPath(new URL('../../', import.meta.url));
const files = ['ios/RydAR/MultiStateCoverage.swift', 'ios/RydAR/StatePacks.swift', 'ios/RydAR/Info.plist', 'README.md', 'web/content/app.mjs', 'web/public/iphone-app.html', 'docs/app-store-copy.md'];

async function sandbox(mutate = {}) {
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

test('the shipped launch state is consistent', async () => {
  assert.deepEqual(await checkLaunchState(repo), []);
});

test('a flag flipped on without a pack host fails', async () => {
  const dir = await sandbox({ 'ios/RydAR/MultiStateCoverage.swift': (s) => s.replace('defaultEnabled = false', 'defaultEnabled = true') });
  const errors = await checkLaunchState(dir);
  assert.ok(errors.some((e) => /defaultManifestURL is nil/.test(e)));
  assert.ok(errors.some((e) => /README/.test(e)));
  assert.ok(errors.some((e) => /app\.mjs/.test(e)));
});

test('a purpose string that drops Arkansas while the launch is Arkansas only fails', async () => {
  const dir = await sandbox({ 'ios/RydAR/Info.plist': (s) => s.replaceAll('Arkansas today', 'somewhere') });
  assert.ok((await checkLaunchState(dir)).some((e) => /purpose string/.test(e)));
});

test('a README that disagrees fails', async () => {
  const dir = await sandbox({ 'README.md': (s) => s.replace('Launch coverage: Arkansas only', 'Launch coverage: nationwide') });
  assert.ok((await checkLaunchState(dir)).some((e) => /README/.test(e)));
});

test('site copy that drifts from the app flag fails', async () => {
  const dir = await sandbox({ 'web/content/app.mjs': (s) => s.replace('nationwide: false', 'nationwide: true') });
  assert.ok((await checkLaunchState(dir)).some((e) => /app\.mjs/.test(e)));
});
