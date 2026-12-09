import { readFile, writeFile, mkdir, readdir, rm } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { home, pages, site } from '../content/pages.mjs';
import { countyPages, FRICTION } from '../content/counties.mjs';
import { statePages, statesIndexPage } from '../content/states.mjs';
import { national, states, countedStates, coverage, fmt } from '../content/stats.mjs';
import { appStoreCopy } from '../content/app-store.mjs';
import { renderCard, cardAlt, WIDTH, HEIGHT } from './og-card.mjs';
import { ICONS, renderIcon } from './icons.mjs';
import { shell } from './templates.mjs';
import { buildArt } from './plates.mjs';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const escape = (value) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const plain = (html) => html.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
const url = (path) => `${site.origin}${path}`;
const ref = (id) => ({ '@id': url(`/#${id}`) });
const logo = { '@type': 'ImageObject', url: url('/apple-touch-icon.png'), width: 180, height: 180 };
const ogImage = { '@type': 'ImageObject', url: url('/og-image.png'), width: WIDTH, height: HEIGHT };
// Pages with a `card` get their own social image (/og/<last path segment>.png, drawn by og-card.mjs);
// the homepage keeps the brand image, og-image.png.
const cardFile = (page) => `og/${page.path.slice(1).replaceAll('/', '-')}.png`;
const socialImage = (page) => (page.card
  ? { url: url(`/${cardFile(page)}`), alt: cardAlt(page.card) }
  : { url: ogImage.url, alt: 'RydAR: Safe Driving, with the RydAR logo beside a bending road.' });
const unitedStates = { '@type': 'Country', name: 'United States' };
const statePlace = (name) => ({ '@type': 'State', name, containedInPlace: unitedStates });
const countyPlace = (name) => ({ '@type': 'AdministrativeArea', name: `${name} County, Arkansas`, containedInPlace: statePlace('Arkansas') });

function metadata(page) {
  const faq = page.blocks?.find((item) => item.type === 'faq');
  const social = socialImage(page);
  const graph = [
    {
      '@type': 'Organization', ...ref('org'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), logo, image: logo, slogan: site.slogan, sameAs: [site.source, site.appStore],
      description: 'RydAR makes a free U.S. curve map and an iPhone app that speaks a suggested speed before tight curves.',
    },
    {
      '@type': 'WebSite', ...ref('website'), name: site.name, alternateName: site.alternateNames,
      url: url('/'), description: home.description, inLanguage: 'en-US', publisher: ref('org'),
    },
    {
      '@type': faq ? ['WebPage', 'FAQPage'] : 'WebPage', '@id': `${url(page.path)}#webpage`, url: url(page.path),
      name: page.title, description: page.description, inLanguage: 'en-US',
      isPartOf: ref('website'), publisher: ref('org'),
      about: page.county ? countyPlace(page.county) : page.kind === 'state' ? statePlace(page.label) : ref(page.path === '/iphone-app' ? 'app' : 'org'),
      primaryImageOfPage: { '@type': 'ImageObject', url: social.url, width: WIDTH, height: HEIGHT },
      ...(page.path === '/' ? {} : { breadcrumb: { '@id': `${url(page.path)}#breadcrumb` } }),
      ...(faq ? { mainEntity: faq.items.map(([question, answer]) => ({
        '@type': 'Question', name: question, acceptedAnswer: { '@type': 'Answer', text: plain(answer) },
      })) } : {}),
    },
  ];
  if (page.path !== '/') {
    const trail = [['/', site.name], ...(page.parents || []), [page.path, page.label]];
    graph.push({
      '@type': 'BreadcrumbList', '@id': `${url(page.path)}#breadcrumb`,
      itemListElement: trail.map(([path, name], index) => ({ '@type': 'ListItem', position: index + 1, name, item: url(path) })),
    });
  }
  if (page.path === '/' || page.path === '/iphone-app') {
    graph.push({
      '@type': 'MobileApplication', ...ref('app'), name: site.name, alternateName: 'RydAR: Safe Driving',
      url: url('/iphone-app'), description: 'An iPhone app that speaks a suggested speed before tight curves on roads across the United States, available as a free download on the App Store.',
      applicationCategory: 'TravelApplication', operatingSystem: 'iOS 17.0 or later', isAccessibleForFree: true,
      contentRating: '4+', datePublished: '2026-11-11', sameAs: site.appStore, countriesSupported: 'US',
      featureList: ['Spoken curve warnings', 'Suggested curve speeds', 'Curve data stored on the phone', 'Teen driver mode', 'Optional camera road-surface check'],
      installUrl: site.appStore, downloadUrl: site.appStore, image: ogImage, publisher: ref('org'),
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
    });
  }
  if (page.dataset) {
    graph.push({
      '@type': 'Dataset', '@id': url('/states#dataset'), name: 'U.S. road curves by state',
      description: `Counts of bends tighter than 600 ft in radius on U.S. roads that the RydAR app can warn about, ${fmt(national.curves)} in all across ${coverage}. Most states are measured from OpenStreetMap; Arkansas from Arkansas GIS Office road centerlines. Each curve has a radius in feet and a turn angle in degrees.`,
      url: url('/states'), creator: ref('org'), publisher: ref('org'), isAccessibleForFree: true,
      isBasedOn: ['https://www.openstreetmap.org/copyright', 'https://gis.arkansas.gov/arcgis/rest/services/FEATURESERVICES/Transportation/MapServer/18'],
      spatialCoverage: unitedStates, keywords: ['road curves', 'horizontal curves', 'curve radius', 'road safety', 'United States'],
      variableMeasured: ['radius_ft', 'deflection_deg', 'surface'],
    });
  }
  if (page.path === '/curve-speed-calculator') {
    graph.push({
      '@type': 'WebApplication', '@id': `${url(page.path)}#calculator`, name: 'RydAR Curve Speed Calculator',
      url: url(page.path), applicationCategory: 'UtilitiesApplication', operatingSystem: 'Any', isAccessibleForFree: true,
      description: 'Suggested safe speed for a road curve from its radius and surface.',
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' }, publisher: ref('org'),
    });
  }
  return `<!-- seo:head:start -->
  <title>${escape(page.title)}</title>
  <meta name="description" content="${escape(page.description)}">
  <meta name="robots" content="index, follow, max-image-preview:large, max-snippet:-1, max-video-preview:-1">
  <meta name="application-name" content="RydAR">
  <meta name="apple-mobile-web-app-title" content="RydAR">
  <meta name="theme-color" content="#062e38">
  <meta name="apple-itunes-app" content="app-id=${site.appStoreId}">
  <meta name="geo.region" content="US">
  <link rel="canonical" href="${url(page.path)}">
  <link rel="manifest" href="/manifest.webmanifest">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="RydAR">
  <meta property="og:locale" content="en_US">
  <meta property="og:title" content="${escape(page.title)}">
  <meta property="og:description" content="${escape(page.description)}">
  <meta property="og:url" content="${url(page.path)}">
  <meta property="og:image" content="${social.url}">
  <meta property="og:image:type" content="image/png">
  <meta property="og:image:width" content="${WIDTH}">
  <meta property="og:image:height" content="${HEIGHT}">
  <meta property="og:image:alt" content="${escape(social.alt)}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${escape(page.title)}">
  <meta name="twitter:description" content="${escape(page.description)}">
  <meta name="twitter:image" content="${social.url}">
  <meta name="twitter:image:alt" content="${escape(social.alt)}">
  <script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c')}</script>
  <!-- seo:head:end -->`;
}

const write = (name, html) => writeFile(`${publicDir}${name}`, html.replace(/[ \t]+$/gm, ''));
const generated = countyPages();
const stateList = [statesIndexPage(), ...statePages()];
const indexed = [...pages, ...stateList, ...generated];

await mkdir(`${publicDir}states/arkansas`, { recursive: true });
await mkdir(`${publicDir}og`, { recursive: true });
const art = await buildArt([home, ...indexed]);
for (const page of [home, ...indexed]) {
  await write(page.path === '/' ? 'index.html' : `${page.path.slice(1)}.html`, shell({
    head: metadata(page), current: page.path, parents: page.parents, crumb: page.path === '/' ? undefined : page.label,
    heading: page.heading, intro: page.intro, action: page.action, art: art.get(page.path), blocks: page.blocks,
  }));
}

// One social card per page that has one. Cards for pages that no longer exist are removed.
const cards = indexed.filter((page) => page.card);
for (const page of cards) await writeFile(`${publicDir}${cardFile(page)}`, renderCard(page.card));
const current = new Set(cards.map((page) => cardFile(page).slice(3)));
for (const name of await readdir(`${publicDir}og`)) if (!current.has(name)) await rm(`${publicDir}og/${name}`);

// The manifest's PNG icons, drawn from the logo.
const logoSVG = await readFile(`${publicDir}logo.svg`, 'utf8');
await mkdir(`${publicDir}icons`, { recursive: true });
for (const [name, size, maskable] of ICONS) await writeFile(`${publicDir}icons/${name}`, renderIcon(logoSVG, size, maskable));

await write('404.html', shell({
  head: '<title>Page Not Found | RydAR</title>\n  <meta name="robots" content="noindex">',
  current: null, heading: 'Page not found.', intro: 'That address doesn’t lead anywhere.',
  action: ['Open the map', '/'], blocks: [],
}));

const clean = [...pages, ...stateList, ...generated].map(({ path }) => path);
const legacy = [['/arkansas-curve-map', '/states/arkansas'], ['/map/arkansas', '/states/arkansas'], ['/map', '/states'], ...generated.map(({ path }) => [
  `/arkansas-curve-map/${path.split('/').pop()}`, path,
])];
const redirects = [
  '/index / 301!',
  '/index.html / 301!',
  '/ county=:county /states/arkansas 301!',
  ...legacy.flatMap(([old, path]) => [`${old} ${path} 301!`, `${old}.html ${path} 301!`]),
  ...clean.flatMap((path) => [`${path}.html ${path} 301!`, `${path} ${path}.html 200`]),
];
await write('_redirects', redirects.join('\n') + '\n');

// Modification dates come from real history: the last commit that touched a page (and, for the
// map pages, the curve data), or today for files with uncommitted changes. Where git history is
// unavailable (a source upload or a shallow clone), keep the dates already in the committed sitemap.
const git = (...args) => execFileSync('git', args, { cwd: publicDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
let history = true;
try { history = git('rev-parse', '--is-shallow-repository') === 'false'; } catch { history = false; }
const previous = new Map();
try {
  for (const [, loc, date] of (await readFile(`${publicDir}sitemap.xml`, 'utf8')).matchAll(/<loc>(.*?)<\/loc>(?:<lastmod>(.*?)<\/lastmod>)?/g)) if (date) previous.set(loc, date);
} catch {}
const today = new Date().toISOString().slice(0, 10);
const pageFile = (page) => `${page.path === '/' ? 'index' : page.path.slice(1)}.html`;
const lastmod = (page) => {
  if (!history) return previous.get(url(page.path));
  const files = [pageFile(page), ...(page.path === '/' || page.path === '/states' || page.map ? ['data'] : [])];
  try {
    if (git('status', '--porcelain', '--', ...files)) return today;
    return git('log', '-1', '--format=%cs', '--', ...files) || previous.get(url(page.path));
  } catch { return previous.get(url(page.path)); }
};
const entry = (page) => { const date = lastmod(page); return `  <url><loc>${url(page.path)}</loc>${date ? `<lastmod>${date}</lastmod>` : ''}</url>`; };
await writeFile(`${publicDir}sitemap.xml`, `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${[home, ...indexed].map(entry).join('\n')}
</urlset>
`);

await writeFile(new URL('../../docs/app-store-copy.md', import.meta.url), appStoreCopy());

// A plain-text summary for AI search and answer engines (llmstxt.org).
await writeFile(`${publicDir}llms.txt`, `# RydAR

> RydAR (rydar.org) is a free map of ${fmt(national.curves)} curves on roads across the United States, in ${coverage}, and an iPhone app that speaks a suggested speed before tight curves ("Slow to 25 mph for the curve ahead."). The suggested speed comes from V = √(15 · R · (e + f)) and is separate from posted speed limits. The app works across the United States (50 states and DC) offline, with the curve data built in.

- Map: works in any browser, no account. Pick a state for its curve count and how it was built.
- iPhone app: free on the App Store (${site.appStore}). The curve data is stored on the phone. Driver mode and Teen driver mode.
- Source code: ${site.source}

## Pages

${[home, ...pages, ...stateList.slice(0, 1)].map((page) => `- [${page.title}](${url(page.path)}): ${page.description}`).join('\n')}

## Curves by state

${states.map((state) => `- [${state.name}](${url(state.path)}): ${state.curves === null ? 'not built yet' : `${fmt(state.curves)} curves`}`).join('\n')}
`);
console.log(`Built ${pages.length + 1} information pages, ${stateList.length} state pages, ${generated.length} county pages, ${cards.length} social cards, sitemap, llms.txt, and routes.`);
