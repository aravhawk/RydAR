// Chooses and draws the real-curve figure at the top of each page that has one. A page opts in with `art`:
//   'county'    the sharpest named bend in the county (the page also names it in heroCurve, an id from the curve files)
//   'specimens' four real bends at one scale, tight to gentle
//   'example'   one real bend close to the 300 ft worked example, with the formula's answer
//   'warning'   a real bend near 330 ft with the line the app speaks (25 mph, matching the iPhone page's example)
// If the curve files are missing or no curve fits, the page simply has no figure.
import { pickCurves, plate, fitScale } from './curve-art.mjs';
import { speedRange, speedText } from '../content/counties.mjs';

const SPECIMENS = [50, 100, 200, 300];
// The worked example on How it works is 300 ft (24 to 27 mph). The iPhone page quotes "Slow to 25 mph", which is a radius of 321 to 346 ft.
const EXAMPLES = { example: 300, warning: 330 };
const note = 'Drawn to scale from the curve’s own road line. The road is shown at a nominal 24 ft wide.';
const spoken = (curve) => `Slow to ${speedRange(curve.radius_ft, curve.surface)[0]} mph for the curve ahead.`;
const facts = (curve) => `R ${curve.radius_ft} ft · turn ${curve.deflection_deg}° · ${curve.surface} · ${speedText(curve.radius_ft, curve.surface)} suggested`;
const figure = (curve, caption) => `<figure class="plate">${plate(curve)}<figcaption><p class="facts">${facts(curve)}</p>${caption}</figcaption></figure>`;

export async function buildArt(pages) {
  const art = new Map();
  const arted = pages.filter((page) => page.art);
  if (!arted.length) return art;
  const { found, specimens, examples } = await pickCurves({
    ids: arted.map((page) => page.heroCurve).filter(Boolean),
    specimens: arted.some((page) => page.art === 'specimens') ? SPECIMENS : [],
    examples: Object.fromEntries(Object.entries(EXAMPLES).filter(([name]) => arted.some((page) => page.art === name))),
  });
  for (const page of arted) {
    if (page.art === 'county') {
      const curve = found.get(page.heroCurve);
      if (curve) art.set(page.path, figure(curve, `Sharpest bend on a named road in ${page.label}. ${note}`));
    }
    if (page.art === 'example' && examples.example) {
      art.set(page.path, figure(examples.example, `A real bend close to the 300 ft example, on ${examples.example.road} in ${examples.example.county} County. R is measured at the bend’s tightest point. ${note}`));
    }
    if (page.art === 'warning' && examples.warning) {
      art.set(page.path, figure(examples.warning, `The line RydAR speaks before this bend: “${spoken(examples.warning)}” ${note}`));
    }
    if (page.art === 'specimens' && specimens.length === SPECIMENS.length) {
      const scale = Math.min(...specimens.map((curve) => fitScale(curve, { width: 320, height: 280 })));
      const cells = specimens.map((curve) => `<figure>${plate(curve, { width: 320, height: 280, scale })}<figcaption><strong>R ${curve.radius_ft} ft</strong> ${curve.road}, ${curve.county} County. ${speedText(curve.radius_ft, curve.surface)} suggested.</figcaption></figure>`).join('');
      art.set(page.path, `<figure class="plate sheetfig"><div class="specimens">${cells}</div><figcaption>Four real bends at one scale, from a 50 ft radius to 300 ft. ${note}</figcaption></figure>`);
    }
  }
  return art;
}
