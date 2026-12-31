import { Map as MapLibreMap, NavigationControl, GeolocateControl, ScaleControl, AttributionControl, LngLatBounds, Popup }
  from "/vendor/maplibre-gl/maplibre-gl.mjs";
import type { GeoJSONSource, LineLayerSpecification, CircleLayerSpecification, ExpressionSpecification } from "/vendor/maplibre-gl/maplibre-gl.mjs";
import type { Feature, FeatureCollection, Point, LineString, Polygon, MultiPolygon } from "geojson";
import type { Manifest } from "./tiles.mts";
import type { createHostedLayer } from "./hosted-layer.mts";

type Position = {lng: number; lat: number};
type Area<T> = Feature<Polygon | MultiPolygon, {name: string; curves: number; at: number[]} & T>;
type County = Area<{fips: string; state: string}>;
type State = Area<{code: string}>;
type Tiles = typeof import("./tiles.mts");

(() => {
  try { localStorage.removeItem("rydar.theme"); } catch { /* Storage can be disabled. */ }
  document.documentElement.dataset.theme =
    matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
})();
const rydarHere = new Promise<Position | null>((resolve) => {
  if (!navigator.geolocation) {
    resolve(null);
    return;
  }
  navigator.geolocation.getCurrentPosition(
    (pos) => resolve({ lng: pos.coords.longitude, lat: pos.coords.latitude }),
    () => resolve(null),
    { enableHighAccuracy: false, maximumAge: 60000, timeout: 10000 }
  );
});
const rydarFiles = ["/data/us-counties.geojson", "/data/us-states.geojson"].map((url) => fetch(url, { priority: "high" }).then((res) => {
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return res.json();
}));
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;
const US_BOUNDS: [[number, number], [number, number]] = [[-125.2, 24.2], [-66.6, 49.6]];
const STATE_BUBBLES_UNTIL = 4.6;
const ACCENT = "#30b0c7";
const CURVE_MINZOOM = 7.5;
const LINE_MINZOOM = 11.5;
const curveStates = new Map<string, Feature<LineString>[]>();
const curveRequests = new globalThis.Map();
let popup: Popup | null = null;
let hosted: ReturnType<typeof createHostedLayer> | null = null;
let attribution: AttributionControl | null = null;
let hostedCounts: {manifest: Manifest; tiles: Tiles} | null = null;
let publishedCounts: {counties: Map<string, number>; states: Map<string, number>} | null = null;
let countsReverted = false;
let hostedPending = false;
const fmt = (n: number) => n.toLocaleString("en-US");
const short = (n: number) => (n >= 10000 ? `${Math.round(n / 1000)}k` : n >= 1000 ? `${(Math.round(n / 100) / 10).toString()}k` : String(n));

const POSITRON_STYLE = "https://tiles.openfreemap.org/styles/positron";
const LIBERTY_STYLE = "https://tiles.openfreemap.org/styles/liberty";
const MAP_STYLES = { light: POSITRON_STYLE, dark: "https://tiles.openfreemap.org/styles/dark" };
const activeTheme = () => (document.documentElement.dataset.theme === "dark" ? "dark" : "light");

const place = { state: "", county: "" };
let countyFeatures: County[] = [];
let stateFeatures: State[] = [];
let countyPoints: FeatureCollection<Point> = { type: "FeatureCollection", features: [] };
let statePoints: FeatureCollection<Point> = { type: "FeatureCollection", features: [] };
let total = 0;
let acceptOverlays = false;
let basemapSwapped = false;
let styleToken = 0;
let dataReady = false;
const boundsCache = new Map<string, LngLatBounds>();

const params = new URLSearchParams(location.search);
const linkedState = (params.get("state") || "").toUpperCase();
const linkedCounty = params.get("county") || "";
const inUS = (p: Position | undefined | null): p is Position => !!p && p.lng > -180 && p.lng < -64 && p.lat > 17 && p.lat < 72;
const here = linkedState || linkedCounty ? undefined : await Promise.race([
  rydarHere,
  new Promise<undefined>((resolve) => setTimeout(() => resolve(undefined), 400)),
]);
const quickPlace = inUS(here) ? here : undefined;
let openedOnUser = Boolean(quickPlace);

const stateSelect = document.getElementById("state") as HTMLSelectElement;
const countySelect = document.getElementById("county") as HTMLSelectElement;
const countEl = document.getElementById("count") as HTMLElement;
const hintEl = document.getElementById("hint") as HTMLElement;
const findEl = document.getElementById("find") as HTMLInputElement;
const resultsEl = document.getElementById("results") as HTMLElement;
const helpEl = document.getElementById("show-help") as HTMLElement;
const HELP_SAMPLE = helpEl.textContent;
const hostedNoteEl = document.getElementById("hosted-note") as HTMLElement;
const CURVE_CREDIT = "Curves: © OpenStreetMap contributors (ODbL) · U.S. Census Bureau · FHWA HPMS · Arkansas GIS Office";
const hostedModules = import("/curves-hf/config.mjs").then(async (config) => ({
  config,
  tiles: await import("/curves-hf/tiles.mjs"),
  layer: await import("/curves-hf/hosted-layer.mjs"),
})).catch(() => null);

const map = new MapLibreMap({
  container: "map",
  style: MAP_STYLES[activeTheme()],
  ...(quickPlace
    ? { center: [quickPlace.lng, quickPlace.lat], zoom: 8.5 }
    : { bounds: US_BOUNDS, fitBoundsOptions: { padding: mapPadding(), duration: 0 } }),
  attributionControl: false,
  dragRotate: false,
  touchPitch: false,
  fadeDuration: 0,
});

function mapPadding() {
  const narrow = matchMedia("(max-width: 760px)").matches;
  const sheet = document.querySelector("aside");
  return narrow
    ? { top: 64, right: 16, bottom: Math.min(sheet?.offsetHeight ?? 280, window.innerHeight * 0.48) + 12, left: 16 }
    : { top: 24, right: 24, bottom: 28, left: (sheet?.offsetWidth ?? 368) + 36 };
}

function frame(bounds: LngLatBounds, maxZoom: number, duration?: number) {
  map.fitBounds(bounds, { padding: mapPadding(), maxZoom, duration: duration ?? (reduceMotion ? 0 : 450) });
}

function openOnUser(here: Position | null) {
  if (!inUS(here) || openedOnUser) return;
  openedOnUser = true;
  choosePlace("", "", false);
  map.easeTo({ center: [here.lng, here.lat], zoom: 8.5, duration: reduceMotion ? 0 : 450, padding: mapPadding() });
}
if (!quickPlace) rydarHere.then(openOnUser);

map.on("error", (event) => {
  if (basemapSwapped || (event.error as Error & {url?: string})?.url !== POSITRON_STYLE) return;
  basemapSwapped = true;
  acceptOverlays = false;
  MAP_STYLES.light = LIBERTY_STYLE;
  map.setStyle(LIBERTY_STYLE);
  map.once("style.load", () => {
    acceptOverlays = true;
    requestAnimationFrame(collapseAttribution);
    mountOverlays();
  });
});
map.addControl(new NavigationControl({ showCompass: false }), "top-right");
const resetButton = document.createElement("button");
resetButton.type = "button";
resetButton.className = "maplibregl-ctrl-reset";
resetButton.setAttribute("aria-label", "Show the whole United States");
resetButton.addEventListener("click", () => choosePlace("", "", true));
map.getContainer().querySelector(".maplibregl-ctrl-top-right .maplibregl-ctrl-group")?.appendChild(resetButton);
const geolocate = new GeolocateControl({
  positionOptions: { enableHighAccuracy: false, maximumAge: 5000, timeout: 12000 },
  trackUserLocation: true,
  showAccuracyCircle: false,
  showUserLocation: true,
  fitBoundsOptions: { maxZoom: 9, duration: reduceMotion ? 0 : 450, padding: mapPadding() },
});
geolocate.on("geolocate", () => choosePlace("", "", false));
map.addControl(geolocate, "top-right");
map.addControl(new ScaleControl({ unit: "imperial" }), "bottom-right");
function setAttribution(text: string) {
  if (attribution) map.removeControl(attribution);
  attribution = new AttributionControl({ compact: true, customAttribution: text });
  map.addControl(attribution, "bottom-right");
  requestAnimationFrame(collapseAttribution);
}
setAttribution(CURVE_CREDIT);
map.touchZoomRotate.disableRotation();
function collapseAttribution() {
  document.querySelector(".maplibregl-ctrl-attrib")?.classList.remove("maplibregl-compact-show");
}
const mapReady = new Promise<void>((resolve) => map.once("load", () => {
  if (!basemapSwapped && styleToken === 0) acceptOverlays = true;
  requestAnimationFrame(collapseAttribution);
  if (navigator.permissions?.query) {
    navigator.permissions.query({ name: "geolocation" }).then((status) => {
      if (status.state === "granted") Promise.resolve(geolocate.trigger()).catch(() => {});
    }).catch(() => {});
  }
  resolve();
}));

function boundsOf(feature: County | State) {
  const key = "fips" in feature.properties ? feature.properties.fips : feature.properties.code;
  let bounds = boundsCache.get(key);
  if (bounds) return bounds;
  bounds = new LngLatBounds();
  const walk = (coords: number[] | number[][] | number[][][] | number[][][][]) => {
    if (typeof coords[0] === "number") bounds.extend([Number(coords[0]), Number(coords[1])]);
    else for (const part of coords) if (Array.isArray(part)) walk(part);
  };
  walk(feature.geometry.coordinates);
  boundsCache.set(key, bounds);
  return bounds;
}

function bubbleImage() {
  const size = 64;
  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d")!;
  ctx.beginPath();
  ctx.arc(size / 2, size / 2, size / 2 - 2, 0, Math.PI * 2);
  ctx.fillStyle = "#000";
  ctx.fill();
  return ctx.getImageData(0, 0, size, size);
}

function setData(id: string, data: FeatureCollection) {
  const source = map.getSource<GeoJSONSource>(id);
  if (source) source.setData(data);
  else map.addSource(id, { type: "geojson", data, ...(id === "counties" ? { promoteId: "fips" } : {}) });
}

function mountOverlays() {
  if (!dataReady || !acceptOverlays) return;
  for (const id of ["state-bubbles", "county-bubbles", "hosted-dots", "hosted-line", "curve-dots", "curves-line", "county-line", "state-line", "county-fill"]) {
    if (map.getLayer(id)) map.removeLayer(id);
  }
  if (!map.hasImage("bubble")) map.addImage("bubble", bubbleImage(), { sdf: true });
  setData("counties", { type: "FeatureCollection", features: countyFeatures });
  setData("states", { type: "FeatureCollection", features: stateFeatures });
  setData("county-points", countyPoints);
  setData("state-points", statePoints);
  const dark = activeTheme() === "dark";
  map.addLayer({
    id: "county-fill",
    type: "fill",
    source: "counties",
    paint: {
      "fill-color": ACCENT,
      "fill-opacity": ["interpolate", ["linear"], ["get", "curves"], 0, 0, 200, 0.05, 1500, 0.14, 6000, 0.26, 20000, 0.4, 60000, 0.55],
    },
  });
  map.addLayer({
    id: "county-line",
    type: "line",
    source: "counties",
    paint: {
      "line-color": ["case", ["boolean", ["feature-state", "selected"], false], ACCENT, dark ? "#8aa0a8" : "#5e6e76"],
      "line-width": ["case", ["boolean", ["feature-state", "selected"], false], 2.4, ["interpolate", ["linear"], ["zoom"], 3, 0.15, 6, 0.6, 9, 1.1]],
      "line-opacity": ["interpolate", ["linear"], ["zoom"], 3, 0.35, 6, 0.8],
    },
  });
  map.addLayer({
    id: "state-line",
    type: "line",
    source: "states",
    paint: {
      "line-color": dark ? "#aab9bf" : "#4d5b62",
      "line-width": ["interpolate", ["linear"], ["zoom"], 3, 0.7, 7, 1.6],
    },
  });
  setData("curves", curveCollection());
  setData("curve-points", curvePoints());
  const linePaint: LineLayerSpecification["paint"] = {
    "line-color": dark ? "#5fd0e3" : "#1b7f94",
    "line-width": ["interpolate", ["linear"], ["zoom"], 11.5, 3, 13, 4, 15, 7],
    "line-opacity": ["interpolate", ["linear"], ["zoom"], 11.5, 0, 12.2, 0.95],
  };
  const dotPaint: CircleLayerSpecification["paint"] = {
    "circle-radius": ["interpolate", ["linear"], ["zoom"], 7.5, 2.6, 12, 5],
    "circle-color": dark ? "#5fd0e3" : "#1b7f94",
    "circle-stroke-color": "#ffffff",
    "circle-stroke-width": 1,
    "circle-opacity": ["interpolate", ["linear"], ["zoom"], 12, 0.95, 12.8, 0],
    "circle-stroke-opacity": ["interpolate", ["linear"], ["zoom"], 12, 1, 12.8, 0],
  };
  map.addLayer({
    id: "curves-line",
    type: "line",
    source: "curves",
    minzoom: LINE_MINZOOM,
    layout: { "line-cap": "round", "line-join": "round" },
    paint: linePaint,
  });
  map.addLayer({
    id: "curve-dots",
    type: "circle",
    source: "curve-points",
    minzoom: CURVE_MINZOOM,
    maxzoom: 13,
    paint: dotPaint,
  });
  hosted?.mount({
    linePaint,
    dotPaint: {
      ...dotPaint,
      "circle-radius": ["interpolate", ["linear"], ["zoom"], 9.5, 1.5, 11, 2.4, 12, 4.2],
      "circle-stroke-width": ["interpolate", ["linear"], ["zoom"], 9.5, 0.4, 12, 1],
    },
  });
  const bubble = (id: string, source: string, sizes: ExpressionSpecification, minzoom: number, maxzoom: number) => map.addLayer({
    id,
    type: "symbol",
    source,
    minzoom,
    maxzoom,
    layout: {
      "icon-image": "bubble",
      "icon-size": sizes,
      "icon-allow-overlap": false,
      "icon-ignore-placement": false,
      "text-field": ["get", "label"],
      "text-font": ["Noto Sans Regular"],
      "text-size": 12,
      "text-allow-overlap": false,
      "text-optional": true,
      "symbol-sort-key": ["-", 0, ["get", "curves"]],
    },
    paint: { "icon-color": ACCENT, "icon-opacity": 0.95, "text-color": "#ffffff" },
  });
  bubble("county-bubbles", "county-points", [
    "interpolate", ["linear"], ["zoom"],
    STATE_BUBBLES_UNTIL, ["interpolate", ["linear"], ["sqrt", ["get", "curves"]], 0, 0.3, 40, 0.42, 150, 0.6, 300, 0.78],
    9, ["interpolate", ["linear"], ["sqrt", ["get", "curves"]], 0, 0.4, 40, 0.6, 150, 0.85, 300, 1.1],
  ], STATE_BUBBLES_UNTIL - 0.4, 11);
  bubble("state-bubbles", "state-points", [
    "interpolate", ["linear"], ["sqrt", ["get", "curves"]], 0, 0.36, 100, 0.5, 300, 0.7, 650, 0.92,
  ], 0, STATE_BUBBLES_UNTIL);
  if (place.county) map.setFeatureState({ source: "counties", id: place.county }, { selected: true });
  loadVisibleCurves();
}

function stateName(code: string) {
  return stateFeatures.find((f) => f.properties.code === code)?.properties.name || code;
}

function updateCount() {
  if (!dataReady) return;
  if (place.county) {
    const c = countyFeatures.find((f) => f.properties.fips === place.county)?.properties;
    if (c) setStatus(`Showing ${fmt(c.curves)} curves in ${c.name} County, ${stateName(c.state)}`);
  } else if (place.state) {
    const s = stateFeatures.find((f) => f.properties.code === place.state)?.properties;
    if (s) setStatus(`Showing ${fmt(s.curves)} curves in ${s.name}`);
  } else if (hostedPending) {
    return;
  } else if (hostedCounts && !countsReverted) {
    setStatus(`Showing ${fmt(total)} curves in the United States`);
  } else {
    setStatus(`Showing ${fmt(total)} curves in the United States (county counts; the map draws the 50 sharpest in each county)`);
  }
}
function setStatus(text: string) {
  countEl.textContent = text;
}

function fillCounties(code: string) {
  const rows = countyFeatures.filter((f) => f.properties.state === code).map((f) => f.properties).sort((a, b) => a.name.localeCompare(b.name));
  countySelect.replaceChildren(new Option("All counties", ""), ...rows.map((row) => new Option(`${row.name} (${fmt(row.curves)})`, row.fips)));
  countySelect.disabled = !code;
}

function choosePlace(code: string, fips: string, refit: boolean) {
  if (place.county && map.getSource("counties")) map.setFeatureState({ source: "counties", id: place.county }, { selected: false });
  const county = fips ? countyFeatures.find((f) => f.properties.fips === fips) : null;
  if (county) code = county.properties.state;
  if (place.state !== code) fillCounties(code);
  place.state = code;
  place.county = county ? fips : "";
  stateSelect.value = code;
  countySelect.value = place.county;
  hintEl.hidden = Boolean(code || fips);
  if (county && map.getSource("counties")) map.setFeatureState({ source: "counties", id: fips }, { selected: true });
  if (code) loadCurves(code);
  if (refit) {
    if (county) frame(boundsOf(county), 10);
    else if (code) frame(boundsOf(stateFeatures.find((f) => f.properties.code === code)!), 8);
    else frame(new LngLatBounds(US_BOUNDS[0], US_BOUNDS[1]), 6);
  }
  updateCount();
}

stateSelect.addEventListener("change", () => choosePlace(stateSelect.value, "", true));
countySelect.addEventListener("change", () => {
  if (countySelect.value) choosePlace(place.state, countySelect.value, true);
  else choosePlace(place.state, "", true);
});

function screeningRange(radiusFeet: number, surface: string) {
  const speed = (friction: number) => {
    const inside = (e: number) => Math.max(0, 15 * radiusFeet * (e + friction));
    return `${Math.floor(Math.sqrt(inside(-0.02)))}\u2013${Math.floor(Math.sqrt(inside(0.02)))} mph`;
  };
  if (surface === "paved") return `Suggested speed ${speed(0.15)}`;
  if (surface === "unpaved") return `Suggested speed ${speed(0.1)}`;
  return `Suggested speed ${speed(0.15)} paved, ${speed(0.1)} unpaved`;
}

function curvePopup(p: Record<string, string | number>) {
  const root = document.createElement("div");
  const add = (tag: string, text: string, cls?: string) => {
    const el = document.createElement(tag);
    el.textContent = text;
    if (cls) el.className = cls;
    root.appendChild(el);
  };
  const county = countyFeatures.find((f) => f.properties.fips === String(p.county))?.properties;
  add("h3", String(p.road || "") || "Curve");
  if (county) add("p", `${county.name} County, ${stateName(county.state)}${p.surface ? `, ${p.surface} road` : ""}`);
  add("p", `${Math.round(Number(p.radius_ft))} ft radius${p.deflection_deg ? ` \u00b7 ${p.deflection_deg}\u00b0 turn` : ""}`);
  add("p", screeningRange(Number(p.radius_ft), String(p.surface)), "speed");
  return root;
}

map.on("click", (event) => {
  const curveLayers = ["hosted-dots", "hosted-line", "curve-dots", "curves-line"].filter((id) => map.getLayer(id));
  if (curveLayers.length) {
    const box: [[number, number], [number, number]] = [[event.point.x - 6, event.point.y - 6], [event.point.x + 6, event.point.y + 6]];
    const curve = map.queryRenderedFeatures(box, { layers: curveLayers })[0];
    if (curve) {
      popup?.remove();
      popup = new Popup({ closeButton: true, maxWidth: "20rem", focusAfterOpen: false }).setLngLat(event.lngLat).setDOMContent(curvePopup(curve.properties)).addTo(map);
      return;
    }
  }
  const stateHit = map.queryRenderedFeatures(event.point, { layers: ["state-bubbles"].filter((id) => map.getLayer(id)) })[0];
  if (stateHit && map.getZoom() < STATE_BUBBLES_UNTIL) {
    choosePlace(stateHit.properties.code, "", true);
    return;
  }
  const hit = map.queryRenderedFeatures(event.point, { layers: ["county-fill"].filter((id) => map.getLayer(id)) })[0];
  if (hit) choosePlace(hit.properties.state, hit.properties.fips, true);
});
map.on("mousemove", (event) => {
  const layers = ["hosted-dots", "hosted-line", "curve-dots", "curves-line", "state-bubbles", "county-fill"].filter((id) => map.getLayer(id));
  map.getCanvas().style.cursor = layers.length && map.queryRenderedFeatures(event.point, { layers }).length ? "pointer" : "";
});

function runSearch() {
  const query = findEl.value.trim().toLowerCase();
  resultsEl.replaceChildren();
  if (query.length < 2 || !dataReady) return;
  const rows = [
    ...stateFeatures.map((f) => ({ label: f.properties.name, meta: `${fmt(f.properties.curves)} curves`, code: f.properties.code, fips: "", key: f.properties.name })),
    ...countyFeatures.map((f) => ({ label: `${f.properties.name} County`, meta: `${stateName(f.properties.state)} · ${fmt(f.properties.curves)} curves`, code: f.properties.state, fips: f.properties.fips, key: f.properties.name })),
  ].filter((row) => row.key.toLowerCase().startsWith(query) || row.label.toLowerCase().includes(query))
    .sort((a, b) => Number(b.key.toLowerCase().startsWith(query)) - Number(a.key.toLowerCase().startsWith(query)))
    .slice(0, 6);
  for (const row of rows) {
    const item = document.createElement("li");
    const button = document.createElement("button");
    button.type = "button";
    button.append(row.label);
    const meta = document.createElement("span");
    meta.className = "meta";
    meta.textContent = row.meta;
    button.append(meta);
    button.addEventListener("click", () => {
      choosePlace(row.code, row.fips, true);
      findEl.value = "";
      resultsEl.replaceChildren();
    });
    item.append(button);
    resultsEl.append(item);
  }
}
findEl.addEventListener("input", runSearch);
findEl.addEventListener("keydown", (event) => {
  if (event.key === "Enter") resultsEl.querySelector("button")?.click();
});

function useTheme(theme: keyof typeof MAP_STYLES) {
  if (theme === activeTheme()) return;
  document.documentElement.dataset.theme = theme;
  const token = ++styleToken;
  acceptOverlays = false;
  map.setStyle(MAP_STYLES[theme]);
  map.once("style.load", () => {
    if (token !== styleToken) return;
    acceptOverlays = true;
    requestAnimationFrame(collapseAttribution);
    mountOverlays();
  });
}
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", (event) => useTheme(event.matches ? "dark" : "light"));

function curvePoints(): FeatureCollection<Point> {
  const features: Feature<Point>[] = [];
  for (const list of curveStates.values()) {
    for (const feature of list) {
      const line = feature.geometry.coordinates;
      features.push({ type: "Feature", properties: feature.properties, geometry: { type: "Point", coordinates: line[Math.floor(line.length / 2)] } });
    }
  }
  return { type: "FeatureCollection", features };
}

function curveCollection(): FeatureCollection<LineString> {
  return { type: "FeatureCollection", features: [...curveStates.values()].flat() };
}

function loadCurves(code: string) {
  if (!code || curveStates.has(code) || curveRequests.has(code)) return;
  const request = fetch(`/data/curves/${code}.json.gz`)
    .then((res) => (res.ok ? res.arrayBuffer() : Promise.reject(new Error(`HTTP ${res.status}`))))
    .then(async (buffer) => {
      const bytes = new Uint8Array(buffer);
      const gzipped = bytes[0] === 0x1f && bytes[1] === 0x8b;
      const text = gzipped ? await new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))).text() : new TextDecoder().decode(bytes);
      return JSON.parse(text);
    })
    .then((data) => {
      curveStates.set(code, data.features);
      map.getSource<GeoJSONSource>("curves")?.setData(curveCollection());
      map.getSource<GeoJSONSource>("curve-points")?.setData(curvePoints());
    })
    .catch(() => {})
    .finally(() => curveRequests.delete(code));
  curveRequests.set(code, request);
}

function loadVisibleCurves() {
  if (!dataReady || map.getZoom() < CURVE_MINZOOM - 0.5 || !map.getLayer("county-fill")) return;
  for (const hit of map.queryRenderedFeatures({ layers: ["county-fill"] })) loadCurves(hit.properties.state);
}
map.on("moveend", loadVisibleCurves);

function rebuildCountPoints() {
  countyPoints = { type: "FeatureCollection", features: countyFeatures.filter((f) => f.properties.curves > 0).map((f) => ({
    type: "Feature",
    properties: { fips: f.properties.fips, curves: f.properties.curves, label: short(f.properties.curves) },
    geometry: { type: "Point", coordinates: f.properties.at },
  })) };
  statePoints = { type: "FeatureCollection", features: stateFeatures.map((f) => ({
    type: "Feature",
    properties: { code: f.properties.code, curves: f.properties.curves, label: short(f.properties.curves) },
    geometry: { type: "Point", coordinates: f.properties.at },
  })) };
}

function pushCounts() {
  rebuildCountPoints();
  for (const [id, data] of [["counties", { type: "FeatureCollection", features: countyFeatures }], ["states", { type: "FeatureCollection", features: stateFeatures }], ["county-points", countyPoints], ["state-points", statePoints]] as const) {
    map.getSource<GeoJSONSource>(id)?.setData(data);
  }
  if (place.state) {
    const selected = place.county;
    fillCounties(place.state);
    countySelect.value = selected;
  }
  updateCount();
}

function useHostedCounts(manifest: Manifest, tiles: Tiles) {
  publishedCounts ??= {
    counties: new globalThis.Map(countyFeatures.map((f) => [f.properties.fips, f.properties.curves])),
    states: new globalThis.Map(stateFeatures.map((f) => [f.properties.code, f.properties.curves])),
  };
  hostedCounts = { manifest, tiles };
  hostedPending = false;
  total = tiles.applyHostedCounts(countyFeatures, stateFeatures, manifest);
  helpEl.textContent = "Zoom in to see every curve, first as dots, then as lines. Tap one for its radius and suggested speed.";
  const sample = manifest.excludedStates.map((code) => stateName(code));
  hostedNoteEl.textContent = sample.length
    ? `Counts here are the curves drawn from the full map data. ${sample.join(" and ")} still show the 50 sharpest curves in each county.`
    : "Counts here are the curves drawn from the full map data.";
  hostedNoteEl.hidden = false;
  setAttribution(`${CURVE_CREDIT} · State transportation agencies (credited in the dataset card)`);
  pushCounts();
}

function usePublishedCounts() {
  if (!publishedCounts) return;
  for (const f of countyFeatures) f.properties.curves = publishedCounts.counties.get(f.properties.fips) ?? f.properties.curves;
  for (const f of stateFeatures) f.properties.curves = publishedCounts.states.get(f.properties.code) ?? f.properties.curves;
  total = stateFeatures.reduce((sum, f) => sum + f.properties.curves, 0);
  helpEl.textContent = HELP_SAMPLE;
  hostedNoteEl.textContent = "The full map data is not reachable right now, so the 50 sharpest curves in each county are shown.";
  pushCounts();
}

async function setupHosted() {
  const modules = await hostedModules;
  if (!modules) return;
  const { config, tiles, layer } = modules;
  try {
    hosted = layer.createHostedLayer({
      map,
      baseUrl: config.resolveBaseUrl(location.search),
      profile: config.pickProfile({
        narrow: matchMedia("(max-width: 760px)").matches,
        coarsePointer: matchMedia("(pointer: coarse)").matches,
        saveData: Boolean((navigator as Navigator & {connection?: {saveData: boolean}}).connection?.saveData),
      }),
      onManifest: (manifest) => useHostedCounts(manifest, tiles),
      onState: (state) => {
        const down = state === "backoff" || state === "unavailable";
        if (down && !hostedCounts) {
          hostedPending = false;
          updateCount();
        } else if (!hostedCounts) {
          return;
        } else if (down && !countsReverted) {
          countsReverted = true;
          usePublishedCounts();
        } else if (!down && countsReverted && state === "ready") {
          countsReverted = false;
          useHostedCounts(hostedCounts.manifest, hostedCounts.tiles);
        }
      },
    });
    if (!hosted.enabled) hosted = null;
    hostedPending = Boolean(hosted);
  } catch {
    hosted = null;
  }
}

async function loadMap() {
  const [counties, states] = await Promise.all(rydarFiles);
  countyFeatures = counties.features;
  stateFeatures = states.features;
  rebuildCountPoints();
  total = stateFeatures.reduce((sum, f) => sum + f.properties.curves, 0);
  stateSelect.append(...stateFeatures.map((f) => f.properties).sort((a, b) => a.name.localeCompare(b.name)).map((s) => new Option(s.name, s.code)));
  dataReady = true;
  await mapReady;
  await setupHosted();
  mountOverlays();
  hosted?.preload();
  const linked = linkedCounty && (countyFeatures.find((f) => f.properties.fips === linkedCounty)
    || countyFeatures.find((f) => f.properties.name.toLowerCase() === linkedCounty.toLowerCase() && (!linkedState || f.properties.state === linkedState)));
  if (linked) choosePlace(linked.properties.state, linked.properties.fips, true);
  else if (linkedState && stateFeatures.some((f) => f.properties.code === linkedState)) choosePlace(linkedState, "", true);
  else updateCount();
}
loadMap().catch(() => setStatus("The map data could not be loaded. Reload to try again."));
