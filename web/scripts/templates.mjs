// Page markup for the generated pages: the shell (header, footer, landmarks) and one renderer per content block.
// build-pages.mjs owns metadata and files; content/*.mjs owns the words and numbers; curve-art.mjs and plates.mjs draw
// the real-curve figures. This file owns what the pages look like. Styles are in public/information.css.
import { readFile } from 'node:fs/promises';
import { pages, site } from '../content/pages.mjs';
import { FRICTION } from '../content/counties.mjs';
import { states, countedStates, fmt } from '../content/stats.mjs';

const usMap = JSON.parse(await readFile(new URL('../content/us-map.json', import.meta.url), 'utf8'));
const escape = (value) => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const arrow = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="square" aria-hidden="true"><path d="M5 12h14M13 6l6 6-6 6"/></svg>';

// The calculator's drawing: a 90 degree turn at the entered radius, to scale. It is a plain function of the radius so the
// same source runs here (first paint) and in the page's script (updates), and returns strings for SVG attributes.
function schematic(radius, paved) {
  const [W, H, pad] = [480, 320, 44];
  const tail = radius * 0.6;
  const span = radius + tail;
  const s = Math.min((W - 2 * pad) / span, (H - 2 * pad) / span);
  const X = (x) => Math.round((W - span * s) / 2 * 10 + (x + tail) * s * 10) / 10;
  const Y = (y) => Math.round(((H + span * s) / 2 - y * s) * 10) / 10;
  const r = Math.round(radius * s * 10) / 10;
  const d = 'M' + X(-tail) + ' ' + Y(0) + 'L' + X(0) + ' ' + Y(0) + 'A' + r + ' ' + r + ' 0 0 0 ' + X(radius) + ' ' + Y(radius) + 'L' + X(radius) + ' ' + Y(radius + tail);
  const mid = [0.7071 * radius, 0.2929 * radius];
  const steps = [5, 10, 25, 50, 100, 200, 250, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000];
  const bar = steps.find((n) => n * s >= 90) || 100000;
  const w = Math.max(24 * s, 6);
  return {
    d, bar, barPx: Math.round(bar * s * 10) / 10, edge: Math.round((w + (paved ? 3 : 0)) * 10) / 10, road: Math.round((w - (paved ? 1 : 0)) * 10) / 10,
    center: Math.max(1.5, Math.round(s * 10) / 10), dash: Math.max(8, Math.round(12 * s * 10) / 10),
    leader: 'M' + X(mid[0]) + ' ' + Y(mid[1]) + 'L' + X(0) + ' ' + Y(radius), hub: [X(0), Y(radius)], label: [X(mid[0] / 2) + 10, Y((mid[1] + radius) / 2) - 8],
  };
}

const calcScript = `<script>
(() => {
  const form = document.getElementById('calc');
  const speed = document.getElementById('calc-speed');
  const sub = document.getElementById('calc-sub');
  const friction = ${JSON.stringify(FRICTION)};
  const schematic = ${schematic.toString()};
  const $ = (id) => document.getElementById(id);
  const mph = (r, e, f) => Math.sqrt(Math.max(0, 15 * r * (e + f)));
  const update = () => {
    const value = Number(form.radius.value);
    const feet = form.unit.value === 'm' ? value * 3.28084 : value;
    if (!Number.isFinite(feet) || feet <= 0) {
      speed.textContent = '–';
      sub.textContent = 'Enter a radius above zero.';
      return;
    }
    const paved = form.surface.value === 'paved';
    const f = friction[form.surface.value];
    const low = mph(feet, -0.02, f);
    const high = mph(feet, 0.02, f);
    speed.textContent = Math.floor(low) + '–' + Math.floor(high);
    sub.textContent = 'About ' + Math.floor(low * 1.609344) + '–' + Math.floor(high * 1.609344) + ' km/h. RydAR would say “Slow to ' + Math.floor(low) + ' mph for the curve ahead.”';
    const g = schematic(feet, paved);
    for (const id of ['edge', 'road', 'center']) $('draw-' + id).setAttribute('d', g.d);
    $('draw-edge').setAttribute('stroke-width', g.edge);
    $('draw-road').setAttribute('stroke-width', g.road);
    $('draw-center').setAttribute('stroke-width', g.center);
    $('draw-center').setAttribute('stroke-dasharray', g.dash + ' ' + g.dash);
    for (const id of ['edge', 'road', 'center']) $('draw-' + id).classList.toggle('gravel', !paved);
    $('draw-center').style.display = paved ? '' : 'none';
    $('draw-leader').setAttribute('d', g.leader);
    $('draw-hub').setAttribute('d', 'M' + (g.hub[0] - 6) + ' ' + g.hub[1] + 'h12M' + g.hub[0] + ' ' + (g.hub[1] - 6) + 'v12');
    $('draw-label').setAttribute('x', g.label[0]);
    $('draw-label').setAttribute('y', g.label[1]);
    $('draw-label').textContent = 'R ' + Math.round(feet).toLocaleString('en-US') + ' ft';
    $('draw-bar').setAttribute('d', 'M0 0v-8M0 0H' + g.barPx + 'm0 0v-8');
    $('draw-bar-text').textContent = g.bar.toLocaleString('en-US') + ' ft';
  };
  form.addEventListener('input', update);
  form.addEventListener('change', update);
  form.addEventListener('submit', (event) => { event.preventDefault(); update(); });
  update();
})();
</script>`;

function calculator({ radius }) {
  const low = Math.sqrt(15 * radius * (FRICTION.paved - 0.02));
  const high = Math.sqrt(15 * radius * (FRICTION.paved + 0.02));
  const g = schematic(radius, true);
  return `<section class="sheet calc" aria-label="Curve speed calculator">
      <div class="sheet-head"><h2>Try a radius</h2><p>The drawing is a 90° turn at the radius you enter, to scale.</p></div>
      <div class="calc-body">
        <form id="calc" class="calc-form">
          <div class="field">
            <label for="radius">Curve radius</label>
            <div class="field-input">
              <input id="radius" name="radius" type="number" inputmode="decimal" min="1" max="100000" step="any" value="${radius}">
              <select id="unit" name="unit" aria-label="Radius unit"><option value="ft" selected>ft</option><option value="m">m</option></select>
            </div>
          </div>
          <fieldset class="field">
            <legend>Road surface</legend>
            <div class="segmented">
              <label><input type="radio" name="surface" value="paved" checked><span>Paved</span></label>
              <label><input type="radio" name="surface" value="unpaved"><span>Unpaved</span></label>
            </div>
          </fieldset>
        </form>
        <output class="readout-plate" for="radius unit" aria-live="polite"><span class="calc-speed" id="calc-speed">${Math.floor(low)}–${Math.floor(high)}</span><span class="calc-unit">mph<small>suggested, not posted</small></span></output>
        <p class="calc-sub" id="calc-sub">About ${Math.floor(low * 1.609344)}–${Math.floor(high * 1.609344)} km/h. RydAR would say “Slow to ${Math.floor(low)} mph for the curve ahead.”</p>
        <figure class="plate calc-figure">
          <svg class="plate-svg" viewBox="0 0 480 320" role="img" aria-label="A 90 degree turn drawn to scale at the radius entered" focusable="false">
            <path id="draw-edge" class="p-edge" d="${g.d}" stroke-width="${g.edge}"/>
            <path id="draw-road" class="p-road" d="${g.d}" stroke-width="${g.road}"/>
            <path id="draw-center" class="p-center" d="${g.d}" stroke-width="${g.center}" stroke-dasharray="${g.dash} ${g.dash}"/>
            <path id="draw-leader" class="p-radius" d="${g.leader}"/>
            <path id="draw-hub" class="p-hub" d="M${g.hub[0] - 6} ${g.hub[1]}h12M${g.hub[0]} ${g.hub[1] - 6}v12"/>
            <text id="draw-label" class="p-label" x="${g.label[0]}" y="${g.label[1]}">R ${radius} ft</text>
            <g class="p-scale" transform="translate(16 306)"><path id="draw-bar" d="M0 0v-8M0 0H${g.barPx}m0 0v-8"/><text id="draw-bar-text" x="0" y="-14">${g.bar} ft</text></g>
          </svg>
        </figure>
      </div>
    </section>
    ${calcScript}`;
}

const block = (item) => {
  if (item.type === 'steps') {
    return `<ol class="route">${item.items.map(([title, text]) => `<li><h2>${title}</h2><p>${text}</p></li>`).join('')}</ol>`;
  }
  if (item.type === 'tiles') {
    return `<dl class="spec">${item.items.map(([, title, text]) => `<div><dt>${title}</dt><dd>${text}</dd></div>`).join('')}</dl>`;
  }
  if (item.type === 'stats') {
    return `<dl class="readout" data-count="${item.items.length}">${item.items.map(([value, label]) => `<div${/^[\d,.]+$/.test(value) ? '' : ' class="text"'}><dt>${label}</dt><dd>${value}</dd></div>`).join('')}</dl>`;
  }
  if (item.type === 'table') {
    const cell = (index) => (item.numeric?.includes(index) ? ' class="num"' : '');
    return `<section class="sheet data"${item.id ? ` id="${item.id}"` : ''}>
      <div class="sheet-head"><h2>${item.title}</h2>${item.text ? `<p>${item.text}</p>` : ''}</div>
      <div class="scroll" role="region" aria-label="${escape(item.title)}" tabindex="0"><table>
        <thead><tr>${item.head.map((head, i) => `<th scope="col"${cell(i)}>${head}</th>`).join('')}</tr></thead>
        <tbody>${item.rows.map((row) => `<tr>${row.map((value, i) => (i === 0 ? `<th scope="row"${cell(i)}>${value}</th>` : `<td${cell(i)}>${value}</td>`)).join('')}</tr>`).join('')}</tbody>
      </table></div>
    </section>`;
  }
  if (item.type === 'links') {
    return `<section class="sheet index"${item.id ? ` id="${item.id}"` : ''}>
      <div class="sheet-head"><h2>${item.title}</h2></div>
      <ul class="gazetteer${item.columns ? ' wide' : ''}">${item.items.map(([href, label, meta]) => `<li><a href="${href}"><span>${label}</span><small>${meta}</small></a></li>`).join('')}</ul>
    </section>`;
  }
  if (item.type === 'faq') {
    return `<section class="sheet faq">
      <div class="sheet-head"><h2>${item.title || 'Questions'}</h2></div>
      <div class="qa">${item.items.map(([question, answer]) => `<details><summary>${question}</summary><p>${answer}</p></details>`).join('')}</div>
    </section>`;
  }
  if (item.type === 'usmap') {
    const counts = countedStates.map((state) => state.curves).sort((a, b) => a - b);
    const level = (value) => (value === null ? 0 : 1 + Math.min(4, Math.floor((5 * counts.filter((count) => count < value).length) / counts.length)));
    const paint = ['#e5e5ea', '#d5eef3', '#9fd8e3', '#5fbfd1', '#30b0c7', '#1b7f94'];
    const shapes = states.map((state) => {
      const tip = state.curves === null ? `${state.name}: not built yet` : `${state.name}: ${fmt(state.curves)} curves`;
      return `<a href="${state.path}" class="us-state" data-state="${state.code}" data-level="${level(state.curves)}"><title>${tip}</title><path d="${usMap.states[state.code]}" fill="${paint[level(state.curves)]}" stroke="#ffffff" stroke-width="1" stroke-linejoin="round"/></a>`;
    });
    const legend = paint.slice(1).map((color) => `<i style="background:${color}"></i>`).join('');
    return `<figure class="us-map"><svg viewBox="${usMap.viewBox}" role="group" aria-label="Map of the United States with each state linked to its curve count">${shapes.join('')}</svg><figcaption>Darker states have more mapped curves. Each state is counted from one road source, so <a href="/states">read how the counts were made</a> before comparing them. <span class="us-legend" aria-hidden="true">Fewer ${legend} More</span></figcaption></figure>`;
  }
  if (item.type === 'calculator') return calculator(item);
  if (item.type === 'formula') {
    return `<section class="sheet formula">
      <div class="sheet-head"><h2>The formula</h2></div>
      <div><p class="equation" aria-label="V equals the square root of 15 times R times e plus f">${item.formula}</p><dl class="terms">${item.terms.map((term) => { const [symbol, ...rest] = term.split(' '); return `<div><dt>${symbol}</dt><dd>${rest.join(' ')}</dd></div>`; }).join('')}</dl><p class="worked">${item.text}</p></div>
    </section>`;
  }
  if (item.type === 'policy') {
    const part = (entry) => typeof entry === 'string'
      ? `<p>${entry}</p>`
      : `<ul>${entry.list.map((line) => `<li>${line}</li>`).join('')}</ul>`;
    return `<article class="policy">${item.sections.map(([title, entries]) => `<section class="sheet"><div class="sheet-head"><h2>${title}</h2></div><div class="prose">${entries.map(part).join('')}</div></section>`).join('')}<p class="updated">Last updated ${item.updated}.</p></article>`;
  }
  return `<aside class="callout"><p>${item.text}</p></aside>`;
};

const nav = (current) => [['/', 'Home'], ['/states', 'States'], ['/map/arkansas', 'Arkansas map'], ...pages.map((page) => [page.path, page.nav || page.label])]
  .map(([path, label]) => `<a href="${path}"${path === current ? ' aria-current="page"' : ''}>${label}</a>`)
  .join('');

const footerLinks = (current) => [['/', 'Home'], ['/states', 'States'], ['/map/arkansas', 'Arkansas map'], ...pages.map((page) => [page.path, page.label])]
  .filter(([path]) => path !== current)
  .map(([path, label]) => `<a href="${path}">${label}</a>`)
  .concat(`<a href="${site.appStore}" rel="noopener">RydAR on the App Store</a>`, `<a href="${site.source}">GitHub</a>`)
  .join('');

export const shell = ({ head, current, parents = [], crumb, heading, intro, action, art = '', blocks }) => `<!DOCTYPE html>
<!-- Generated by scripts/build-pages.mjs from content/pages.mjs and content/counties.mjs. -->
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  ${head}
  <link rel="icon" href="/favicon.ico" sizes="32x32">
  <link rel="icon" href="/logo.svg" type="image/svg+xml">
  <link rel="apple-touch-icon" href="/apple-touch-icon.png">
  <link rel="preload" href="/fonts/barlow-condensed-latin-700-normal.woff2" as="font" type="font/woff2" crossorigin>
  <link rel="preload" href="/fonts/barlow-latin-400-normal.woff2" as="font" type="font/woff2" crossorigin>
  <link rel="stylesheet" href="/information.css">
</head>
<body>
  <a class="skip" href="#main">Skip to content</a>
  <header class="top">
    <a class="wordmark" href="/" aria-label="RydAR home"><img src="/logo.svg" width="36" height="36" alt="">RydAR</a>
    <nav aria-label="Main">${nav(current)}</nav>
  </header>
  <main id="main">
    <header class="hero${art ? ' has-plate' : ''}">
      <div class="hero-text">
        ${crumb ? `<nav class="crumb" aria-label="Breadcrumb"><a href="/">RydAR</a>${parents.map(([path, label]) => `<span aria-hidden="true">/</span><a href="${path}">${label}</a>`).join('')}<span aria-hidden="true">/</span><span aria-current="page">${crumb}</span></nav>` : ''}
        <h1>${heading}</h1>
        <p class="lede">${intro}</p>
        ${action ? `<a class="action" href="${action[1]}">${action[0]}${arrow}</a>` : ''}
      </div>
      ${art}
    </header>
    ${blocks.map(block).join('\n    ')}
  </main>
  <footer>
    <nav aria-label="Footer">${footerLinks(current)}</nav>
    <p class="brandline"><strong>RydAR</strong> ${site.tagline}</p>
    <p class="brandline">A guide, not a posted limit.</p>
  </footer>
</body>
</html>
`;
