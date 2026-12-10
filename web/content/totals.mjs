// The curve counts every page, card and check quotes: the dataset the map loads, as listed in its published manifest.
// Written by tools/curves_hf/export_totals.py; never type a count into a page by hand. The older per-county counts in
// stats.json describe the bundled fallback map only.
import { readFileSync } from 'node:fs';

export const totals = JSON.parse(readFileSync(new URL('./curve-totals.json', import.meta.url), 'utf8'));
export const datasetCurves = totals.total.curves;
export const datasetStates = Object.values(totals.states);
export const datasetCoverage = totals.total.states === 51 ? 'every state and DC' : `${totals.total.states} of 51 states and DC`;
