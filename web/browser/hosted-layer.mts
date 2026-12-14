import type { Options, RenderRequest, RenderResult } from "./controller.mts";
import type { Manifest } from "./tiles.mts";

type SourceData = string | typeof EMPTY;
type LayerOptions = Pick<Options, "baseUrl" | "profile"> & {
  map: {
    getSource(id: string): {setData(data: SourceData): void} | undefined;
    addSource(id: string, source: {type: string; data: SourceData}): void;
    addLayer(layer: Record<string, unknown>): void;
    getBounds(): {getWest(): number; getEast(): number; getSouth(): number; getNorth(): number};
    getZoom(): number;
    on(event: string, callback: () => void): void;
  };
  onManifest?: (manifest: Manifest) => void;
  onState?: (state: string) => void;
  workerUrl?: string;
};
import { createController } from "./controller.mts";
import { LINE_MINZOOM } from "./config.mts";

const EMPTY = { type: "FeatureCollection", features: [] };

function makeWorkerClient(url: string|URL) {
  const worker = new Worker(url, { type: "module" });
  const pending = new Map<number, (value: RenderResult) => void>();
  const settle = (id: number, value: RenderResult) => {
    pending.get(id)?.(value);
    pending.delete(id);
  };
  worker.onmessage = ({ data }) => settle(data.id, data);
  worker.onerror = () => {
    for (const id of pending.keys()) settle(id, { id, loaded: 0, failed: [{ url: "", status: -1 }], count: 0, points: "", lines: "" });
  };
  return { render: (request: RenderRequest) => new Promise<RenderResult>((resolve) => { pending.set(request.id, resolve); worker.postMessage(request); }) };
}

export function createHostedLayer({ map, baseUrl, profile, onManifest, onState, workerUrl = "/curves-hf/worker.mjs" }: LayerOptions) {
  let worker: Options["worker"] = null;
  if (baseUrl) {
    try {
      worker = makeWorkerClient(workerUrl);
    } catch {
      worker = null;
    }
  }
  const controller = createController({
    baseUrl: worker ? baseUrl : "",
    profile,
    fetchFn: (url: string|Request|URL, init: RequestInit|undefined) => fetch(url, init),
    worker,
  });
  const urls: Record<"lines" | "points", string | null> = { lines: null, points: null };
  let timer = 0;
  let announced = "";
  let announcedManifest = false;

  function revokeLater(old: string | null) {
    if (old) setTimeout(() => URL.revokeObjectURL(old), 8000);
  }

  function put(id: string, data: SourceData) {
    const source = map.getSource(id);
    if (source) source.setData(data);
    else map.addSource(id, { type: "geojson", data });
  }

  function publish(kind: keyof typeof urls, text: BlobPart) {
    const previous = urls[kind];
    urls[kind] = text ? URL.createObjectURL(new Blob([text], { type: "application/geo+json" })) : null;
    put(kind === "lines" ? "hosted-curves" : "hosted-points", urls[kind] ?? EMPTY);
    revokeLater(previous);
  }

  function announce() {
    if (announced === controller.state) return;
    announced = controller.state;
    onState?.(announced);
  }

  function announceManifest() {
    if (announcedManifest || !controller.manifest) return;
    announcedManifest = true;
    onManifest?.(controller.manifest);
  }

  async function refresh() {
    if (!worker || !map.getSource("hosted-curves")) return;
    let result;
    try {
      const bounds = map.getBounds();
      result = await controller.view({
        bounds: { west: bounds.getWest(), east: bounds.getEast(), south: bounds.getSouth(), north: bounds.getNorth() },
        zoom: map.getZoom(),
      });
    } catch {
      announce();
      return;
    }
    announceManifest();
    if (result.clear) {
      publish("lines", "");
      publish("points", "");
    } else if (result.points && !(result.failed && result.count === 0)) {
      publish("points", result.points);
      publish("lines", result.mode === "lines" ? result.lines : "");
    }
    announce();
  }

  function schedule() {
    clearTimeout(timer);
    timer = window.setTimeout(refresh, 160);
  }

  function mount({ linePaint, dotPaint }: {linePaint: object; dotPaint: object}) {
    if (!worker) return;
    put("hosted-curves", urls.lines ?? EMPTY);
    put("hosted-points", urls.points ?? EMPTY);
    map.addLayer({
      id: "hosted-line",
      type: "line",
      source: "hosted-curves",
      minzoom: LINE_MINZOOM,
      layout: { "line-cap": "round", "line-join": "round" },
      paint: linePaint,
    });
    map.addLayer({
      id: "hosted-dots",
      type: "circle",
      source: "hosted-points",
      minzoom: profile.minZoom,
      maxzoom: 13,
      paint: dotPaint,
    });
    schedule();
  }

  map.on("moveend", schedule);

  return {
    mount,
    refresh: schedule,
    preload: async () => {
      if (!worker) return;
      await controller.loadManifest();
      announceManifest();
      announce();
      await refresh();
    },
    get enabled() { return Boolean(worker); },
    get controller() { return controller; },
  };
}
