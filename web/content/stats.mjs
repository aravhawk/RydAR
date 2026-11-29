// The curve counts every page, card and check quotes. Written by tools/stats/generate_stats.py from the
// database the app ships; never type a count into a page by hand.
import { readFileSync } from 'node:fs';

export const stats = JSON.parse(readFileSync(new URL('./stats.json', import.meta.url), 'utf8'));
export const arkansas = stats.states.AR;
export const fmt = (n) => n.toLocaleString('en-US');
