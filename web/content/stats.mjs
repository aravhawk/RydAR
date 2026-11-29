// The curve counts every page, card and check quotes. Written by tools/stats/generate_stats.py from the
// database the app ships and the nationwide state manifest; never type a count into a page by hand.
import { readFileSync } from 'node:fs';

export const stats = JSON.parse(readFileSync(new URL('./stats.json', import.meta.url), 'utf8'));
export const arkansas = stats.states.AR;
export const national = stats.total;
export const fmt = (n) => n.toLocaleString('en-US');

// Every state and DC in stats.json, with its path, in the order of the Census list (alphabetical).
export const states = Object.entries(stats.states).map(([code, state]) => ({ code, ...state, path: `/states/${state.slug}` }));
export const countedStates = states.filter((state) => state.curves !== null);
// "every state and DC" once all 51 have a count, otherwise "N of 51 states and DC".
export const coverage = countedStates.length === states.length ? 'every state and DC' : `${countedStates.length} of ${states.length} states and DC`;
export const stateByCode = new Map(states.map((state) => [state.code, state]));
