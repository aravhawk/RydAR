// State pages (/states and /states/<state>), built from stats.json. Arkansas county pages live in counties.mjs.
import { stats, national, states, countedStates, coverage, fmt } from './stats.mjs';
import { appCoverage, webMaps } from './app.mjs';
import { counties } from './counties.mjs';

const ARKANSAS_GIS = 'https://gis.arkansas.gov/arcgis/rest/services/FEATURESERVICES/Transportation/MapServer/18';
const OSM = 'https://www.openstreetmap.org/copyright';

export const statePath = (state) => `/states/${state.slug}`;
const day = (iso) => new Date(`${iso}T00:00:00Z`).toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
const gis = (state) => state.status === 'database';

// Counties of a non-Arkansas state, from stats.json (keyed by FIPS). A name that appears twice in a state is a county and an
// independent city (Fairfax, Richmond, St. Louis, Baltimore): the one with the higher FIPS code is the city.
export function countyRows(state) {
  const rows = Object.entries(state.counties || {}).map(([fips, county]) => ({ fips, ...county }));
  const taken = new Set();
  return rows
    .sort((a, b) => a.fips.localeCompare(b.fips))
    .map((county) => {
      const city = taken.has(county.name);
      taken.add(county.name);
      return { label: city ? `${county.name} (independent city)` : county.name, name: county.name, curves: county.curves, duplicate: city || rows.filter((other) => other.name === county.name).length > 1 };
    })
    .map((row) => ({ ...row, label: row.duplicate && !row.label.includes('city') ? `${row.name} (county)` : row.label }))
    .sort((a, b) => a.label.localeCompare(b.label));
}

function dataSource(state) {
  if (gis(state)) return `Bends are measured from the <a href="${ARKANSAS_GIS}">Arkansas GIS Office road lines</a>.`;
  return `Bends are measured from <a href="${OSM}">OpenStreetMap</a> roads${state.source_date ? `, from the Geofabrik extract of ${day(state.source_date)}` : ''}.`;
}

function appLine(state) {
  if (appCoverage.nationwide) return `The RydAR iPhone app has curve data for ${state.name} built in and works offline. Warnings play where the app has curve data for the road.`;
  if (state.in_app_pack && gis(state)) return `The RydAR iPhone app has this data built in and speaks a suggested speed before these curves.`;
  return `The RydAR iPhone app warns on Arkansas roads today. ${state.name}'s curve data is built and is being added to the app.`.replace("'", '’');
}

function statePage(state) {
  const { name } = state;
  const parents = [['/states', 'States']];
  if (state.curves === null) {
    return {
      kind: 'state', code: state.code, path: statePath(state), parents, label: name,
      title: `Curvy Roads in ${name}: Curve Count | RydAR`,
      description: `RydAR has not built curve data for ${name} yet. See which states are mapped, how counts are made, and what a suggested curve speed means.`,
      heading: `Curvy roads in ${name}`,
      intro: `Curve data for ${name} hasn’t been built yet.`,
      action: ['See every state', '/states'],
      blocks: [{ type: 'note', text: 'RydAR only publishes a count after it has measured the bends. <a href="/states">See which states are done</a>.' }],
    };
  }
  const stat = gis(state)
    ? [[fmt(state.curves), 'mapped curves'], [fmt(state.paved), 'on paved roads'], [fmt(state.unpaved), 'unpaved or unrecorded'], [String(state.county_count), 'counties']]
    : [[fmt(state.curves), 'mapped curves'], [fmt(state.county_count ?? 0), 'counties with curves'], ['OpenStreetMap', 'road data'], [state.source_date ? day(state.source_date) : 'n/a', 'data from']];
  const blocks = [{ type: 'stats', items: stat }];
  blocks.push({ type: 'steps', items: [
    ['Road data', dataSource(state)],
    ['What counts as a curve', gis(state)
      ? 'A bend tighter than 600 ft in radius. Closed loops, ramps and connector roads, private roads, corners under 50 ft, and bends on roads with too few mapped points are left out.'
      : 'A bend tighter than 600 ft in radius at its sharpest point. Closed loops, ramps and private roads, corners under 50 ft, and bends on roads with too few mapped points are left out.'],
    ['Suggested speed', 'Radius, banking, and friction give a range for each curve. See <a href="/how-it-works">how it works</a>.'],
  ] });
  if (state.counties && !gis(state)) {
    blocks.push({ type: 'table', id: 'counties', title: `Curves by county in ${name}`,
      text: 'Counties and county equivalents (parishes, boroughs, independent cities), by 2023 Census boundaries. Counties with no curve are not listed.',
      head: ['County', 'Curves'], numeric: [1],
      rows: countyRows(state).map((row) => [row.label, fmt(row.curves)]) });
  }
  if (gis(state)) {
    blocks.push({ type: 'links', id: 'counties', title: 'Curvy roads by county', columns: true,
      items: counties.map((county) => [county.path, `${county.name} County`, `${fmt(county.total)} curves`]) });
  }
  blocks.push({ type: 'note', text: `${appLine(state)} A count is the number of bends found, not a measure of how dangerous a road is. ${gis(state) ? 'Arkansas is counted from a state road file, so its count is not directly comparable with states counted from OpenStreetMap. ' : 'OpenStreetMap is edited by volunteers, so road coverage varies from place to place. '}Suggested speeds are a guide, not a posted limit.` });
  return {
    kind: 'state', code: state.code, path: statePath(state), parents, label: name,
    title: `Curvy Roads in ${name}: Curve Count | RydAR`,
    description: `${fmt(state.curves)} mapped curves on ${name} roads, each with a suggested speed. How the count was built from ${gis(state) ? 'Arkansas GIS Office road data' : 'OpenStreetMap'} and what it leaves out.`,
    heading: `Curvy roads in ${name}`,
    card: { title: `${name}.`, sub: `${fmt(state.curves)} mapped curves` },
    intro: `${fmt(state.curves)} mapped curves on ${name} roads, each with a suggested speed.`,
    action: webMaps.has(state.code) ? [`Open the ${name} map`, `/map/${state.slug}`] : ['See every state', '/states'],
    blocks,
  };
}

const sourceLabel = (state) => (gis(state) ? 'Arkansas GIS Office' : 'OpenStreetMap');

export function statesIndexPage() {
  const counted = countedStates.length;
  return {
    kind: 'states', path: '/states', label: 'States',
    title: 'Curves in Every State: Curvy Road Counts | RydAR',
    description: `RydAR has mapped ${fmt(national.curves)} curves on roads in ${coverage}. Compare counts by state and see how each was built.`,
    heading: 'Curves in every state.',
    card: { title: 'Curves in every state.', sub: `${fmt(national.curves)} mapped curves` },
    intro: `${fmt(national.curves)} mapped curves across ${coverage}, each with a suggested speed.`,
    action: ['Open the Arkansas map', '/map/arkansas'],
    dataset: true,
    blocks: [
      { type: 'stats', items: [[fmt(national.curves), 'mapped curves'], [String(counted), 'states and DC mapped'], [String(national.states_total), 'states and DC']] },
      { type: 'usmap' },
      { type: 'table', title: 'Curves by state',
        text: 'Each state is counted from one road source. Counts compare between OpenStreetMap states, and Arkansas, counted from a state road file, finds different bends.',
        head: ['State', 'Curves', 'Road data'], numeric: [1],
        rows: states.map((state) => [state.curves === null ? state.name : `<a href="${statePath(state)}">${state.name}</a>`, state.curves === null ? 'not built yet' : fmt(state.curves), state.source ? sourceLabel(state) : 'n/a']) },
      { type: 'faq', items: [
        ['What counts as a curve?', 'A bend tighter than 600 ft in radius that RydAR could warn about. Closed loops, corners under 50 ft, and bends on roads with too few mapped points are left out of every count, and ramps and private roads are left out too.'],
        ['Where does the road data come from?', `Arkansas comes from the Arkansas GIS Office road lines. Other states come from <a href="${OSM}">OpenStreetMap</a>, through Geofabrik state extracts. The two sources find different bends, so compare states within the same source.`],
        ['Does a bigger count mean more dangerous roads?', 'No. A count is the number of bends found. It depends on how many roads a state has, how well they are mapped, and how the road data was drawn. RydAR’s suggested speeds are a guide, not a posted limit.'],
        ['Can I trust a count?', 'Every count is generated from the data itself, with the command that reproduces it, and the site build fails if a page quotes a different number. It is still a count of mapped bends, not a survey of the road.'],
      ] },
    ],
  };
}

export const statePages = () => states.map(statePage);
