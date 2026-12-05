// Facts about the product that are not counts. Counts live in stats.json.

// The iPhone app ships Arkansas curve data inside it today. Other states' curve data is built (see stats.json)
// and installs as state packs once the app's multi-state support ships. Flip this when it does, and the site's
// copy changes from "Arkansas today, other states coming" to "the whole country".
export const appCoverage = { nationwide: false, bundled: 'AR' };

// States with a detailed web map of individual curves, at /map/<slug>. Others show a count and a page only.
export const webMaps = new Set(['AR']);

// Where the detailed curve files are served from. Static files under /data work as shipped; point the
// <meta name="rydar-data-base"> tag of a map page at a CDN or tile host to move them without touching the page.
export const dataBase = '/data';
