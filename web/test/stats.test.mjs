import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { stats, arkansas } from '../content/stats.mjs';
import { statewide, counties } from '../content/counties.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const sha256 = async (path) => createHash('sha256').update(await readFile(path)).digest('hex');

test('stats.json adds up', () => {
  assert.equal(stats.total.curves, arkansas.curves);
  assert.equal(arkansas.paved + arkansas.unpaved, arkansas.curves);
  assert.equal(Object.values(arkansas.counties).reduce((sum, county) => sum + county.curves, 0), arkansas.curves);
  assert.equal(arkansas.database_rows - Object.values(arkansas.excluded_rows).reduce((sum, rows) => sum + rows, 0), arkansas.curves);
  assert.equal(Object.keys(arkansas.counties).length, arkansas.county_count);
});

test('the site builds from stats.json', () => {
  assert.deepEqual(statewide, { total: arkansas.curves, paved: arkansas.paved, unpaved: arkansas.unpaved, counties: arkansas.county_count });
  for (const county of counties) assert.equal(county.total, arkansas.counties[county.name].curves, county.name);
});

test('stats.json was generated from the database and map files in the repository', async () => {
  const from = stats.generated_from.AR;
  assert.equal(await sha256(`${root}${from.database}`), from.database_sha256, 'curves.sqlite changed: rerun python3 tools/stats/generate_stats.py');
  for (const [name, hash] of Object.entries(from.public_map_sha256)) {
    assert.equal(await sha256(`${root}web/public/data/${name}`), hash, `${name} changed: rerun python3 tools/stats/generate_stats.py`);
  }
});

test('the generator reproduces the committed files', (t) => {
  const run = spawnSync('python3', ['tools/stats/generate_stats.py', '--check'], { cwd: root, encoding: 'utf8' });
  if (run.error) return t.skip('python3 is not available');
  assert.equal(run.status, 0, run.stdout + run.stderr);
});
