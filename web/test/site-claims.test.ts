// Website claims that must match the app source. Reads web/content directly, so it runs without a Next build.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { pages } from '../content/pages.ts';

const repo = new URL('../../', import.meta.url);
const read = (p: string) => readFile(new URL(p, repo), 'utf8');
const copy = JSON.stringify(pages).replace(/<[^>]+>/g, ' ');

test('the site does not say the app shows a road-data date, because no app screen does', async () => {
  assert.doesNotMatch(copy, /shows the date of the data/);
  assert.match(copy, /does not show the date it was built from/);
  // If an app screen starts showing the bundled data date, this fails so the site copy is updated with it.
  const settings = await read('ios/RydAR/SettingsScreen.swift');
  assert.doesNotMatch(settings, /RoadDataFreshness\.bundled\(|BundledRoadDataInfo/);
});

test('the site separates outside-coverage notices from silent gaps inside coverage', async () => {
  assert.doesNotMatch(copy, /where it has none, the app says so instead of guessing/);
  assert.match(copy, /Outside the area its curve data covers, the app says no warnings will play there/);
  assert.match(copy, /a road or curve missing from the data gets no warning and no notice/);
  // The outside-coverage line the site paraphrases is real app copy.
  assert.match(await read('ios/RydAR/MultiStateCoverage.swift'), /No warnings will play here\./);
});

test('the privacy reset list names imported routes, and the app reset really deletes them', async () => {
  assert.match(copy, /What Reset all data removes:.*From version 3\.0, it also deletes the GPX routes you imported for Curve Brief\./);
  const bridge = await read('ios/RydAR/ScreenModels.swift');
  const body = bridge.slice(bridge.indexOf('func deleteAllData() throws {'));
  assert.ok(body.slice(0, 600).includes('RouteLibrary.shared.deleteAll()'), 'deleteAllData must delete saved routes');
});
