import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { stats, arkansas, states, countedStates } from '../content/stats.mjs';
import { counties } from '../content/counties.mjs';
import { statePages } from '../content/states.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const sha256 = async (path) => createHash('sha256').update(await readFile(path)).digest('hex');

test('stats.json adds up', () => {
  assert.equal(states.length, 51);
  assert.equal(stats.total.curves, countedStates.reduce((sum, state) => sum + state.curves, 0));
  assert.equal(arkansas.paved + arkansas.unpaved, arkansas.curves);
  assert.equal(Object.values(arkansas.counties).reduce((sum, county) => sum + county.curves, 0), arkansas.curves);
  assert.equal(arkansas.database_rows - Object.values(arkansas.excluded_rows).reduce((sum, rows) => sum + rows, 0), arkansas.curves);
  assert.equal(Object.keys(arkansas.counties).length, arkansas.county_count);
});

test('the site builds from stats.json', () => {
  for (const county of counties) assert.equal(county.total, arkansas.counties[county.name].curves, county.name);
  const pages = statePages();
  assert.equal(pages.length, states.length);
  for (const state of countedStates) {
    const page = pages.find((item) => item.path === state.path);
    assert(page.description.startsWith(state.curves.toLocaleString('en-US')), state.name);
  }
});

test('stats.json was generated from the inputs in the repository', async () => {
  const from = stats.generated_from;
  assert.equal(await sha256(`${root}${from.AR.database}`), from.AR.database_sha256, 'curves.sqlite changed: rerun python3 tools/stats/generate_stats.py');
  for (const [name, hash] of Object.entries(from.AR.public_map_sha256)) {
    assert.equal(await sha256(`${root}web/public/data/${name}`), hash, `${name} changed: rerun python3 tools/stats/generate_stats.py`);
  }
  for (const key of ['manifest', 'county_counts']) {
    if (from[key]) assert.equal(await sha256(`${root}${from[key].path}`), from[key].sha256, `${from[key].path} changed: rerun python3 tools/stats/generate_stats.py`);
  }
});

test('the generator reproduces the committed files', (t) => {
  const run = spawnSync('python3', ['tools/stats/generate_stats.py', '--check'], { cwd: root, encoding: 'utf8' });
  if (run.error) return t.skip('python3 is not available');
  assert.equal(run.status, 0, run.stdout + run.stderr);
});
