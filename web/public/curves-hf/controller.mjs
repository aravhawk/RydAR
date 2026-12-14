import { LINE_MINZOOM } from "./config.mjs";
import { allocateBudget, joinUrl, parseManifest, selectTiles } from "./tiles.mjs";
const PERMANENT = new Set([401, 403, 404, 410]);
const BACKOFF_START = 30000;
const BACKOFF_MAX = 600000;
export function createController({ baseUrl, profile, fetchFn, worker, now = () => Date.now() }) {
    let state = baseUrl ? "idle" : "disabled";
    let manifest = null;
    let manifestRequest = null;
    let failures = 0;
    let retryAt = 0;
    let requestId = 0;
    let lastSignature = "";
    function backoff() {
        failures += 1;
        retryAt = now() + Math.min(BACKOFF_START * 2 ** (failures - 1), BACKOFF_MAX);
        state = "backoff";
        manifestRequest = null;
        lastSignature = "";
    }
    function succeed() {
        failures = 0;
        retryAt = 0;
        state = "ready";
    }
    function blocked() {
        if (state === "disabled" || state === "unavailable")
            return true;
        if (state === "backoff" && now() < retryAt)
            return true;
        return false;
    }
    async function loadManifest() {
        if (blocked())
            return null;
        if (manifest)
            return manifest;
        if (!manifestRequest) {
            state = "loading";
            manifestRequest = (async () => {
                let response;
                try {
                    response = await fetchFn(joinUrl(baseUrl, "manifest.json"), { cache: "no-cache", credentials: "omit", referrerPolicy: "no-referrer" });
                }
                catch {
                    backoff();
                    return null;
                }
                if (!response.ok) {
                    if (PERMANENT.has(response.status))
                        state = "unavailable";
                    else
                        backoff();
                    return null;
                }
                try {
                    manifest = parseManifest(await response.json());
                }
                catch {
                    state = "unavailable";
                    return null;
                }
                succeed();
                return manifest;
            })();
        }
        return manifestRequest;
    }
    async function view({ bounds, zoom }) {
        if (!worker || blocked())
            return { skipped: true, state };
        const loaded = await loadManifest();
        if (!loaded)
            return { skipped: true, state };
        if (zoom < profile.minZoom) {
            const changed = lastSignature !== "off";
            lastSignature = "off";
            return { skipped: !changed, clear: true, state };
        }
        const lonPad = (bounds.east - bounds.west) * profile.pad;
        const latPad = (bounds.north - bounds.south) * profile.pad;
        const padded = { west: bounds.west - lonPad, east: bounds.east + lonPad, south: bounds.south - latPad, north: bounds.north + latPad };
        const picked = selectTiles(loaded.tiles, padded, profile.maxTiles);
        const mode = zoom >= LINE_MINZOOM ? "lines" : "points";
        const budgets = allocateBudget(picked.tiles.map((tile) => tile.n), profile.maxCurves);
        const signature = `${mode}|${mode === "lines" ? Math.floor(zoom * 2) : ""}|${picked.tiles.map((tile) => tile.path).join(",")}`;
        if (signature === lastSignature)
            return { skipped: true, state };
        requestId += 1;
        const response = await worker.render({
            type: "render",
            id: requestId,
            tiles: picked.tiles.map((tile) => ({ url: joinUrl(baseUrl, tile.path), bytes: tile.bytes })),
            budgets,
            mode,
            zoom,
            scale: loaded.scale,
            cacheRows: profile.cacheRows,
        });
        if (response.stale || response.id !== requestId)
            return { skipped: true, stale: true, state };
        const failed = response.failed ?? [];
        if (failed.length === 0) {
            lastSignature = signature;
            succeed();
        }
        else if (failed.length === picked.tiles.length && failed.every((f) => f.status === 404)) {
            state = "unavailable";
        }
        else if (failed.some((f) => !PERMANENT.has(f.status))) {
            backoff();
        }
        else {
            lastSignature = signature;
        }
        return {
            state,
            mode,
            count: response.count,
            points: response.points,
            lines: response.lines,
            found: picked.found,
            truncated: picked.truncated,
            failed: failed.length,
        };
    }
    return {
        loadManifest,
        view,
        get state() { return state; },
        get manifest() { return manifest; },
        get retryAt() { return retryAt; },
    };
}
