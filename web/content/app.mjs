// Facts about the product that are not counts. Counts live in stats.json.

// Version 2 bundles the whole United States (50 states and DC) inside the app, offline, with the
// offline US file on by default. tools/check-launch-state.mjs fails if this disagrees with the app.
export const appCoverage = { nationwide: true, bundled: 'US' };
