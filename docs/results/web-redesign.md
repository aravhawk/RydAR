# rydar.org web redesign

Status: Phase 1 (audit) and Phase 2 (redesign) are both in this branch. Sections 1 and 2 are the audit, 3 and 4 describe what was built, 5 holds the measurements.
Baseline commit audited: `3b51e0f` (`conrad/ws4-counts`). Screenshots: `docs/results/web-redesign/before/`.

## 1. What "AI slop" web design means in 2025-26

"AI slop" is the label designers and developers use for pages that are generic by default: layouts, colors and copy that nobody chose, because they are the statistical average of the training data. The sources below agree closely on the list. None of them claims any single pattern proves a page was machine-made; the point is that stacked defaults make a site interchangeable with every other site.

Sources read for this audit:

- Adam Wathan's August 2025 apology for `bg-indigo-500` in Tailwind UI, and the write-up of why models default to purple: <https://prg.sh/ramblings/Why-Your-AI-Keeps-Building-the-Same-Purple-Gradient-Website>
- Anthropic's `frontend-design` skill, which lists the typographic and structural defaults to avoid (single accented word in a headline, all-caps labels, unnecessary labels above content, numbered markers on content that is not a sequence, "big number with a small label" stat blocks as the default hero): <https://github.com/anthropics/skills/blob/main/skills/frontend-design/SKILL.md>
- Bad HTML, "AI-Slop Website Design: 30 signs": <https://badhtml.com/ai-slop-website-design/>
- Slop Patterns field guide (colour and type, layout, copy categories): <https://sloppatterns.com/>
- Monstric, "What Is AI Slop in Web Design? 8 Tells": <https://monstric.com/blog/what-is-ai-slop-in-web-design>
- Rottoways 15-point checklist: <https://rottoways.com/blog/does-my-website-look-ai-generated>
- Sister Company, "The cardapocalypse": <https://www.sistercompany.ai/blog/signs-your-website-was-designed-by-ai>
- Unslop Kit, AI tells: <https://unslopkit.com/tells>
- Layr, AI slop vs good design (abstract business vocabulary): <https://layr.design/slop>

The patterns, grouped:

| Group | Pattern |
|---|---|
| Colour | Purple or indigo to blue gradients; gradient-filled headline text; glowing blobs and radial halos; neon on dark; permanent dark mode with mid-grey text |
| Surface | Glassmorphism (`backdrop-filter` over a plain background); the same large corner radius and soft shadow on every box |
| Type | Inter, Roboto or the system sans for everything; all-caps eyebrow labels above content; one word of a headline in a different colour |
| Layout | Centred hero, then centred everything; a row of exactly three equal cards, each with an icon, a bold title and two grey lines; every block wrapped in a card ("cardapocalypse"); a stat strip of big number plus small label; identical five-block page for any product |
| Imagery | Emoji or a tinted circle with a stroke icon standing in for pictures; stock illustration; no image of the real subject |
| Copy | "Unlock", "seamless", "empower", "elevate", "supercharge"; sentences true of any product; fake testimonials and "trusted by" logo rows |
| Motion | Fade-in-up on every section; pulsing status dots |

## 2. Audit of rydar.org at `3b51e0f`

Method: read `web/public/information.css`, `web/public/index.html` (the map page), `web/content/pages.mjs`, `web/content/counties.mjs` and the markup templates in `web/scripts/build-pages.mjs`, then looked at screenshots of the home map, how it works, a county page (Benton), the county index, the calculator and the iPhone page at 1280 px and 390 px wide (`docs/results/web-redesign/before/`). Line numbers below are for that commit.

### 2.1 Patterns the site does not have

The site is not a classic purple-gradient template, and the redesign should not pretend it was. A search of the CSS, templates and copy found none of: gradients or gradient text (`grep -i gradient` finds nothing), glowing blobs, emoji, fake testimonials, "trusted by" rows, ratings, or buzzword copy (`unlock`, `seamless`, `empower`, `elevate`, `supercharge` return no matches in `content/*.mjs`, `index.html` or the templates). There is a dark theme driven by `prefers-color-scheme`, not a permanent one (`information.css:16`), and motion is limited to two 0.15 s transitions behind `prefers-reduced-motion: no-preference` (`information.css:184-187`). Measured quality is already high: Lighthouse 100 for performance, accessibility, best practices and SEO on every information page, and axe reports no violations (section 4). The redesign has to keep all of that.

### 2.2 Patterns the site does have

| # | Pattern (source group) | Evidence | Fix |
|---|---|---|---|
| 1 | **Every block is a rounded white card** ("cardapocalypse", one radius everywhere). The shell sets `border-radius: 28px` on `.card` and 24px on `.stat`; the map sidebar uses 28px and 22px; links, inputs and chips use 14 to 16px. | `information.css:66,109`; `build-pages.mjs:174,199,202,205,209,218,224,231,237` (every block renderer emits `class="card ..."`); `index.html:126,150`; screenshots `how-it-works-desktop.png`, `county-benton-desktop.png` | Remove the card from prose and tables. Structure comes from ruled sections, a column grid and hairlines, like a road plan sheet. One near-square radius (2 px) for controls. Keep a filled surface only where it means something: the suggested-speed readout and the curve plate. |
| 2 | **Icon in a tinted circle, bold title, two grey lines**: the three-feature-card tile. Eight stroke icons (`pin`, `gauge`, `speaker`, `database`, `wheel`, `person`, `camera`, `share`) in a `--tint` circle; `data-count="3"` makes a literal three-equal-column grid on the privacy page. | `build-pages.mjs:128-138,202`; `information.css:78-87`; `pages.mjs:48,72,145`; `data-and-privacy-desktop.png` | Drop the icons. Each tile becomes a labelled row in a definition list (term left, plain sentence right), unequal widths, no circle. Where a picture helps, draw the real thing: a curve from the data. |
| 3 | **Stat strip of big number plus small label in four equal cards** (the Anthropic skill names this the default hero treatment). | `information.css:106-113`; `build-pages.mjs:205`; `county-benton-desktop.png` | Replace with a readout line set like a survey data block: monospaced figures in a ruled row beside the curve drawing of that county's sharpest bend. The `<dt>/<dd>` markup stays because `check-seo.mjs` reads it. |
| 4 | **System font stack only**: `system-ui, -apple-system, "Segoe UI", Roboto, ...` for headings, body and figures. This is the "default font" tell, and it also makes the site look different on every platform. | `information.css:13`; `index.html:82` | Self-host Barlow and Barlow Condensed (SIL OFL), a typeface designed from the lettering on California highway signs, plus IBM Plex Mono for data figures. About 60 KB of WOFF2, preloaded, `font-display: swap`, with metric-matched fallbacks to prevent layout shift. |
| 5 | **All-caps eyebrow labels above content**: "WHERE", "SHOW", "FIND A ROAD" over sections that already have a field label beneath them; uppercase table headers. | `index.html:139-141,335,343,354`; `information.css:123` | Delete the eyebrows. The field label is the heading. Table headers go to sentence case with a bottom rule. |
| 6 | **Glassmorphism on the map sidebar**: translucent `--glass` panel with `backdrop-filter: blur(18px)` and a large soft shadow, over a map that does show through, but only at the page edge. | `index.html:79,125-127` (now `map.css:59`) | Opaque panel, hard 1 px border, no blur. The map does not need to show through a control panel. |
| 7 | **Centred composition for the one "feature" block**: the formula card is `text-align: center`, chips centred beneath. Everything else is left-aligned, which is fine. | `information.css:89-93` | Left-align the equation and set it as a worked example with the variables defined in a ruled list and a drawn curve beside it. |
| 8 | **No imagery of the subject.** The product is a map of real bends in real roads, and the pages show none. Illustration is limited to the logo and to icons in circles (pattern 2). A reader cannot see what a 52 ft radius or a 285 ft radius looks like. | all six `before/` pages; `social cards` are the only drawn road | Render real curves from the shipped data as SVG at build time: road edge, dashed centreline, the radius leader to its centre, the turn angle, a scale bar, and the suggested speed range from the same formula. Used as the hero on county pages, the calculator and how-it-works. |
| 9 | **Generic hero**: breadcrumb, huge two-line headline, grey subhead, one pill button, centred in a 720 px column. Headlines are short and plain, but the template is the same on every page. | `build-pages.mjs:255-270`; `information.css:35-48`; all information pages | Two-column hero where the drawing is half the page; headline stays plain. The pill button becomes a rectangular sign-style button. |
| 10 | **Single accent hue used for everything** (teal on links, chips, step numbers, icon circles, buttons, hover tints), so nothing is emphasised. | `information.css:9-12`; `--tint` used on lines 74, 86, 140 | Colour carries meaning: sign yellow only for the road centreline and the suggested-speed readout, teal for actions and paved, brown for unpaved (the same colours as the map). |
| 11 | **Numbered step circles on content that is a sequence**: acceptable per the Anthropic skill (steps are a true sequence), but the pastel circle is decoration. | `information.css:71-77` | Keep numbers, draw them as route markers on a continuous line down the left edge. |
| 12 | **App-store pill as the primary action on every page**, "Free on the App Store" repeated in the sidebar, hero, FAQ and footer. | `index.html:329`; `pages.mjs:79`; `build-pages.mjs:261` | One App Store link per page in the header and one in the footer; hero actions point at the thing the page is about (the map, a county). |
| 13 | **Arkansas-only framing in titles, taglines and footers**: "Arkansas curve map & iPhone curve warnings", "Curve warnings for Arkansas roads". With RydAR now a US product this reads as Arkansas first, US second. | `index.html:326`; `build-pages.mjs` footer line; `pages.mjs` titles | This is content owned by WS4. The templates are written so that the tagline, nav and region name come from content, not from the template. |

### 2.3 Things that are good and stay

Plain, short headlines with a verb ("Find the bends before you go"); the honesty rule "A guide, not a posted limit"; real numbers from `stats.json` only; exactly one `h1` per page; semantic landmarks (header, main, footer, a labelled footer nav), though there is no skip link and the header has no nav (both added in Phase 2); FAQ as native `<details>`; tables in a labelled, focusable scroll region; no third-party scripts on information pages.

## 3. What was built (Phase 2)

Identity. The pages now look like a road plan sheet: the subject's own materials instead of an app-store card stack.

- **Palette from the road.** Deep teal asphalt (`#062e38`, the colour the site already declared as `theme-color` and the logo tile already sat on) for the header, readout band, footer and drawings; a yellow centerline (`#f2b705`) as the only accent; concrete-grey ground. Yellow carries meaning (the road's centerline, the suggested-speed readout, primary buttons), where the old teal tint was on everything. Paved and unpaved keep the map's colours (teal and brown). No gradients, blobs, glass or shadows anywhere.
- **Type.** Barlow Condensed for headings, Barlow for text (Barlow was designed from California highway sign lettering), IBM Plex Mono for every figure so columns of numbers align. All SIL OFL, self-hosted WOFF2 in `web/public/fonts` (four files, 82 KB, licences alongside), no third-party requests. Sentence case throughout; the uppercase eyebrow labels are gone.
- **Layout.** Left-aligned. A ruled sheet grid (heading in a narrow left column, content in the wide one, 2 px rule on top) replaces rounded cards. Stats become a dark readout band with monospaced figures. Steps become a route: numbered diamonds on a dashed yellow line. Feature tiles become a definition list. Counties become a gazetteer. FAQ rows use a plus/minus and hairlines. Prose and tables have no container. One corner radius (2 px) on controls; the only larger radius is the suggested-speed plate, which is a sign.
- **Imagery is the data.** `scripts/curve-art.mjs` draws real curves from `public/data/curves-*.geojson` at build time as inline SVG, no client JS: the road line to scale at a nominal 24 ft width (white edge lines and a dashed yellow centerline for paved roads, plain tan for unpaved), the radius drawn from the bend's tightest point to its centre at the reported length, a scale bar in feet and north. The radius leader is only drawn when the geometry agrees with the reported radius within 25% (the data's radius is the minimum smoothed radius in the stretch, so it is measured at the tightest point, not as a best-fit circle). Where it does not agree, the bend is drawn without the leader rather than with a number the picture contradicts; 55 of 75 Arkansas county heroes have the leader. Speeds come from `speedText` in `content/counties.mjs`, the same formula as the app and the calculator.
  - County pages: the sharpest bend on a named road in that county.
  - Home: four real bends at one scale (R about 50, 100, 200 and 300 ft), so a visitor can see what 50 ft looks like.
  - How it works: a real bend near the 300 ft worked example (the page quotes 24 to 27 mph; the figure reports its own radius and the formula's answer for it).
  - iPhone: a real bend near 330 ft with the spoken line, chosen because 330 ft gives "Slow to 25 mph", the number the page already quotes.
  - Calculator: a live drawing of a 90 degree turn at the radius you type, redrawn from the same formula by about 3 KB of script, which runs the same function at build time for first paint.
- **Map page.** The glass floating card became an opaque full-height rail with a hard border; eyebrow headings are visually hidden (kept for screen readers); controls use 2 px borders; popups drop the shadow. The map script is untouched.
- **Accessibility and robustness.** Skip link, main navigation with `aria-current`, labelled landmarks, visible 3 px focus rings (blue in light, yellow in dark), focusable scroll regions for tables, `prefers-color-scheme` dark theme, a print stylesheet, no animation beyond colour transitions under `prefers-reduced-motion: no-preference`. Every SVG has a title; figure facts are real text. Fonts use `font-display: optional` with the two main faces preloaded, so there is no layout shift (see section 5); on a very slow first visit the page renders in the fallback face and uses Barlow from the next page.
- **Honesty copy.** The suggested-speed plate says "suggested, not posted" next to the number; every footer says "A guide, not a posted limit."; drawings state they are to scale at a nominal width.

### Where the code is

| File | What it owns |
|---|---|
| `web/public/information.css` | all information-page styling |
| `web/public/map.css` | map page styling (was inline in the page) |
| `web/scripts/templates.mjs` | the page shell and one renderer per content block (extracted from `build-pages.mjs` in an earlier commit with no visual change, so WS4 merges stay small) |
| `web/scripts/curve-art.mjs`, `plates.mjs` | choosing and drawing the real-curve figures; pages opt in with an `art` field |
| `web/public/fonts/` | WOFF2 and OFL licences |
| `web/audit/` | Lighthouse and axe runner (its own `package.json`, so the site build stays light) |

Content hooks added (one line each): `site.tagline` (footer line), `nav` short labels and `art` on a few `pages.mjs` entries and on the home page, `art` and `heroCurve` on county pages in `counties.mjs`. All wording stays WS4's.

## 4. Decisions and things left alone

- **Not deployed, not production.** Static pages only; no framework or client dependency was added. The only JS is the existing calculator script (now also redrawing the drawing).
- **Social cards (`public/og/*.png`, `og-card.mjs`) still use the old teal look.** A test pins their measured layout, so restyling them is a separate change. They do not clash badly with the asphalt-teal ground, but the yellow centerline is not there.
- **The Arkansas county pages' drawings use Arkansas data because that is the only curve geometry shipped in `public/data`.** Other states have counts but no published geometry yet, so state pages have no drawing. When national geometry ships, `scan()` in `curve-art.mjs` reads every `curves-*.geojson` in `public/data`, and a state page opts in with `art: 'county'` and a `heroCurve` id.
- **The home hero's four specimen bends are all in Arkansas** for the same reason; the captions name road and county. The specimen picker skips roads whose names end in a court, circle or loop word, but not ones where a direction follows it ("Cir N"), so one specimen is on a cul-de-sac-style name. Harmless, but worth tightening if the home page stays specimen-led.
- **The map page still downloads about 13 MB (gzipped) of GeoJSON on load**, which is why it scores 58 to 65 for performance. That is the compact-format workstream's problem, not the visual layer's, and the redesign does not change it.
- **No population or driver counts are used anywhere.** The brief says any such figure needs a cited official source (FHWA licensed drivers, Census) with a link; none was needed, so none was added.
- **Copy is WS4's.** The templates read the tagline, nav labels and Arkansas/US wording from content, so the redesign makes no product-scope claims of its own.

## 5. Measurements

Tool: `web/audit` (Lighthouse 12.8.2 mobile preset with simulated throttling; axe-core 4.11 with WCAG 2.0, 2.1 and 2.2 A and AA and best-practice rules, in light and dark colour schemes), run against the built `web/public` served locally with gzip. Results are one run per page on a shared 2-CPU machine, so scores near 100 can move a point and the map page's performance moves by several points between runs.

```
cd web/audit && npm ci
# before: the WS4 tip, ea94069, built from a separate worktree
CHROME_PATH=/usr/local/bin/chromium node audit.mjs --root <worktree>/web/public --out ../../docs/results/web-redesign/before --label before
# after: this branch
CHROME_PATH=/usr/local/bin/chromium node audit.mjs --out ../../docs/results/web-redesign/after --label after
```

Raw JSON: `docs/results/web-redesign/before/before.json`, `docs/results/web-redesign/after/after.json`.

**Before** (WS4 tip `ea94069`, old visual layer)

| Page | Perf | A11y | Best practices | SEO | LCP (ms) | TBT (ms) | CLS | Transfer (KB) | axe nodes light / dark | axe rules |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| / | 100 | 100 | 100 | 100 | 1055 | 0 | 0.000 | 27 | 0 / 0 | none |
| /states | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 29 | 0 / 0 | none |
| /states/arkansas | 100 | 100 | 100 | 100 | 751 | 0 | 0.000 | 8 | 0 / 0 | none |
| /states/arkansas/benton-county | 100 | 100 | 100 | 100 | 902 | 0 | 0.000 | 8 | 0 / 0 | none |
| /states/texas | 100 | 100 | 100 | 100 | 751 | 0 | 0.000 | 7 | 0 / 0 | none |
| /map/arkansas | 58 | 100 | 96 | 100 | 2149 | 25210 | 0.026 | 13007 | 0 / 0 | none |
| /how-it-works | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 7 | 0 / 0 | none |
| /curve-speed-calculator | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 8 | 0 / 0 | none |
| /iphone-app | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 8 | 0 / 0 | none |
| /data-and-privacy | 100 | 100 | 100 | 100 | 901 | 0 | 0.000 | 9 | 0 / 0 | none |

**After** (this branch)

| Page | Perf | A11y | Best practices | SEO | LCP (ms) | TBT (ms) | CLS | Transfer (KB) | axe nodes light / dark | axe rules |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| / | 100 | 100 | 100 | 100 | 1658 | 0 | 0.000 | 111 | 0 / 0 | none |
| /states | 100 | 100 | 100 | 100 | 1651 | 0 | 0.000 | 112 | 0 / 0 | none |
| /states/arkansas | 100 | 100 | 100 | 100 | 1504 | 0 | 0.000 | 91 | 0 / 0 | none |
| /states/arkansas/benton-county | 100 | 100 | 100 | 100 | 1502 | 0 | 0.000 | 91 | 0 / 0 | none |
| /states/texas | 100 | 100 | 100 | 100 | 1503 | 0 | 0.000 | 90 | 0 / 0 | none |
| /map/arkansas | 65 | 100 | 96 | 100 | 1386 | 26158 | 0.026 | 13088 | 0 / 0 | none |
| /how-it-works | 100 | 100 | 100 | 100 | 1502 | 0 | 0.000 | 91 | 0 / 0 | none |
| /curve-speed-calculator | 100 | 100 | 100 | 100 | 1426 | 0 | 0.000 | 92 | 0 / 0 | none |
| /iphone-app | 100 | 100 | 100 | 100 | 1504 | 0 | 0.000 | 91 | 0 / 0 | none |
| /data-and-privacy | 100 | 100 | 100 | 100 | 1428 | 0 | 0.000 | 77 | 0 / 0 | none |

Reading it:

- Accessibility, best practices and SEO stay at 100 on every page except the map page (best practices 96 before and after, from the map library's own requests); axe finds 0 violations on every page in light and dark, before and after.
- Performance is 100 on every information page after, as before. Two numbers moved and are worth knowing. **Transfer grew from 7 to 9 KB to about 91 KB per page** (the fonts, plus the figures and the new markup), and **LCP rose from about 0.9 s to about 1.5 s** on the simulated slow phone, because the headline now waits for a preloaded font; both are well inside "good" thresholds. A first pass with `font-display: swap` produced a layout shift of 0.284 (performance 85) when the display face swapped in; `optional` removes it (CLS 0.000 on every page).
- Before the WS4 merge, on the Arkansas-only site at `3b51e0f`, the information pages also scored 100 across the board and the map page 58 performance (13 MB transfer, 26 s total blocking time); `docs/results/web-redesign/before/*.png` are screenshots of that state.

Screenshots: `docs/results/web-redesign/before/` (pre-WS4, `3b51e0f`), `docs/results/web-redesign/before/ws4/` (WS4 tip, old visual layer, new structure), `docs/results/web-redesign/after/`.

## 6. CI

`.github/workflows/conrad-temp-macos.yml` (the temporary workflow, deleted before anything reaches main) has a new `web-audit` job: it builds the site, then audits the information and state pages and fails on any axe violation or an accessibility, best-practices or SEO score under 95; the home and map pages are audited and reported but not asserted, because they load map tiles and large files over the network. Results go to the job summary and an artifact.
