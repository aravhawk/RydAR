import assert from 'node:assert/strict';
import { readFile, readdir } from 'node:fs/promises';
import { test } from 'node:test';
import { lab } from '../content/lab.ts';
import { readSiteFile as read } from '../scripts/built-site.ts';

// The Validation Lab page draws only /lab/demo-v1.json, written by tools/validation-lab/synth_demo.py from two pinned
// engine builds run on invented geometry (`synth_demo.py --check` reruns them). The study table uses aggregate counts only.
const raw = await readFile(new URL('../public/lab/demo-v1.json', import.meta.url), 'utf8');
const data = JSON.parse(raw);
const SCENARIO_KEYS = ['base_speed_mps', 'cues', 'curves', 'fixes', 'kind', 'profile', 'radius_ft', 'road', 'slug'];
const FIX_KEYS = ['course', 'dist_m', 'gps', 'in_curve', 'matched', 'spoke', 't', 'to_entry_m', 'true', 'v'];

test('the replay file carries only relative geometry, anonymous names and cue text', () => {
  assert.equal(data.schema, 'rydar-validation-lab/synthetic-demo-v1');
  assert(raw.length < 200 * 1024, `demo-v1.json is ${raw.length} bytes`);
  assert.doesNotMatch(raw, /SYN-|\b\d{3}-\d+-\d+\b|\b\d{5}-\d+-\d+\b|"(lat|lon|latitude|longitude|origin|id|road_name)"/);
  for (const s of data.scenarios) {
    assert.deepEqual(Object.keys(s).sort(), SCENARIO_KEYS, s.slug);
    assert.match(s.slug, /^(bend-[abc]-(clean|gauss|corr|dropout|reverse)|straight-(clean|gauss))$/);
    for (const f of s.fixes) assert.deepEqual(Object.keys(f).sort(), FIX_KEYS);
    for (const c of s.curves) assert.deepEqual(Object.keys(c).sort(), ['eligible', 'line', 'radius_ft', 'role']);
    for (const f of s.fixes) assert(f.matched === null || f.matched === 'bend');
  }
});

test('every replay is internally consistent with the engine output it carries', () => {
  for (const s of data.scenarios) {
    for (let i = 1; i < s.fixes.length; i++) assert(s.fixes[i].t > s.fixes[i - 1].t, `${s.slug}: time goes forward`);
    const spoken = s.fixes.flatMap((f: {spoke: string | null}, i: number) => f.spoke ? [[i, f.spoke]] : []);
    assert.deepEqual(s.cues.map((c: {fix: number; line: string}) => [c.fix, c.line]), spoken, `${s.slug}: cues match per-fix output`);
    for (const c of s.cues) assert.match(c.line, /^(Slow to \d+ mph for the curve ahead\.|Curves ahead .+ mph\.|Sharp turn ahead\. Slow down\.)$/);
    if (s.kind === 'straight') assert.equal(s.curves.length, 0);
    else assert.deepEqual(s.curves.map((c: {radius_ft: number}) => c.radius_ft), [s.radius_ft]);
  }
  assert.deepEqual([...new Set(data.scenarios.map((s: {radius_ft: number | null}) => s.radius_ft))], [70, 120, 180, null]);
});

test('the study summary is aggregate counts only and adds up', () => {
  const text = JSON.stringify(lab);
  assert.doesNotMatch(text, /\b\d{3}-\d+-\d+\b|"scenarios"|"(lat|lon)"/);
  const byLabel = Object.values(lab.by_label) as {episodes: number; outcomes: Record<string, number>}[];
  assert.equal(byLabel.reduce((n, l) => n + l.episodes, 0), lab.episodes_per_arm);
  for (const l of byLabel) assert.equal(Object.values(l.outcomes).reduce((a, b) => a + b, 0), l.episodes);
  assert(Object.values(lab.gates).every(Boolean));
});

test('the cue strip really hides: [hidden] must beat the strip\'s display rule', async () => {
  assert.match(await readFile(new URL('../public/lab.css', import.meta.url), 'utf8'), /\.lab-cue\[hidden\][^{]*\{ display: none; \}/);
});

test('no study traces ship with the site', async () => {
  assert.deepEqual((await readdir(new URL('../public/lab/', import.meta.url))).sort(), ['demo-v1.json']);
});

test('the lab page labels itself as simulated, reads without JavaScript, and is linked from the map', async () => {
  const html = await read('validation-lab.html');
  const text = html.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
  assert.match(html, /<canvas id="lab-canvas"/);
  assert.match(html, /href="\/curves-hf\/lab\.mjs" as="script"/);
  assert(text.includes('Simulated — synthetic geometry'));
  assert(text.includes('Engine cue text (no audio)'));
  for (const road of ['bend-a', 'bend-b', 'bend-c', 'straight']) assert(html.includes(`data-road="${road}"`), road);
  for (const cond of ['clean', 'gauss', 'corr', 'dropout', 'reverse']) assert(html.includes(`data-cond="${cond}"`), cond);
  assert(text.includes(lab.episodes_per_arm.toLocaleString('en-US')));
  assert.match(text, /Is this a real drive\? No\./);
  assert.match(text, /Does this show RydAR is safe\? No\./);
  assert.doesNotMatch(html, /maplibre|api[_-]?key|isaac|carla|scenarios-v1/i);
  assert.match(await read('index.html'), /<a href="\/validation-lab">Validation Lab<\/a>/);
});

test('the batch note matches its summary and says what it is not', async () => {
  const { batch } = await import('../content/lab.ts');
  assert.equal(batch.engine_runs, 2 * batch.paired_episodes);
  assert.equal(batch.parity.identical + batch.parity.mismatch, batch.paired_episodes);
  assert.equal(batch.shards_sealed, batch.shards_planned);
  assert(Object.values(batch.integrity).every((n) => n === 0));
  assert.doesNotMatch(JSON.stringify(batch), /SYN-|"(lat|lon|id|key)"|\/projects|\/root/);
  const text = (await read('validation-lab.html')).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ');
  assert(text.includes('1,000,000 paired synthetic simulations, 2,000,000 runs of the real engine code'));
  assert(text.includes('0 paired-output mismatches, 49.6 min on 8 workers'));
  assert(text.includes('not evidence of warning accuracy or field safety'));
  assert.doesNotMatch(text, /\d+(\.\d+)?\s?% (cue|warn|success|accura)/i);
});
