// The Validation Lab numbers the /validation-lab page prints. Written by tools/validation-lab/export_web.py from the
// committed lab run after it checks that run's hashes; never type a count into a page by hand.
import lab from './lab-summary.json' with { type: 'json' };
import batch from './batch-1m.json' with { type: 'json' };
import { fmt } from './stats.ts';
export { lab, batch };

export const labGitHub = 'https://github.com/aravhawk/RydAR/tree/main/tools/validation-lab';

export const OUTCOME_TEXT: Record<string, string> = {
  'correct-alert': 'warned in time', 'correct-no-alert': 'correctly silent', miss: 'missed', late: 'late',
  'wrong-road': 'cued the wrong bend', duplicate: 'warned twice', 'false-alert': 'false alert',
  'path-cue': 'path cue, not judged', 'out-of-inventory': 'curve outside the lab’s data, not judged', indeterminate: 'not judged',
};
const EXPECT: Record<string, string> = { 'must-warn': 'Must warn', 'must-silence': 'Must stay silent', 'parity-only': 'Builds must agree' };
const order = ['correct-alert', 'correct-no-alert', 'miss', 'late', 'wrong-road', 'duplicate', 'false-alert', 'path-cue', 'out-of-inventory', 'indeterminate'];

type Label = { episodes: number; independent_roads_by_pool: Record<string, number>; outcomes: Record<string, number> };
export const labRows: string[][] = (['must-warn', 'must-silence', 'parity-only'] as const).flatMap((key) => {
  const row = (lab.by_label as Record<string, Label>)[key];
  const pools = row.independent_roads_by_pool;
  const own = Object.entries(pools).filter(([pool]) => pool !== 'parallel-offset').reduce((a, [, n]) => a + n, 0);
  const expect = `${EXPECT[key]}: ${fmt(own)} roads${pools['parallel-offset'] ? `, plus the ${pools['parallel-offset']} must-warn bends offset 30 m` : ''}`;
  return order.filter((o) => row.outcomes[o]).map((o) => [OUTCOME_TEXT[o][0].toUpperCase() + OUTCOME_TEXT[o].slice(1), expect, fmt(row.outcomes[o])]);
});
