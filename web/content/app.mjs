// Facts about the product that are not counts. Counts live in stats.json.

// Version 2 bundles the whole United States (50 states and DC) inside the app, offline, with the
// offline US file on by default. Arkansas is read from the legacy bundled store. Flipping this back to false
// restores the "Arkansas today" copy, and tools/check-launch-state.mjs fails if it disagrees with the app.
export const appCoverage = { nationwide: true, bundled: 'US' };

// States with a detailed web map of individual curves, at /map/<slug>. Others show a count and a page only.
export const webMaps = new Set(['AR']);

// Where the detailed curve files are served from. Static files under /data work as shipped; point the
// <meta name="rydar-data-base"> tag of a map page at a CDN or tile host to move them without touching the page.
export const dataBase = '/data';
