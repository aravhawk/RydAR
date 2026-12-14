import { buildCollections, fetchTile } from "./tiles.mjs";
const cache = new Map();
const PARALLEL = 6;
let latest = 0;
function remember(key, tile, cacheRows) {
    cache.delete(key);
    cache.set(key, tile);
    let rows = 0;
    for (const cached of cache.values())
        rows += cached.c.length;
    for (const [oldKey, cached] of cache) {
        if (rows <= cacheRows || oldKey === key)
            break;
        cache.delete(oldKey);
        rows -= cached.c.length;
    }
}
async function render(request) {
    const { id, tiles, budgets, mode, zoom, scale, cacheRows } = request;
    latest = id;
    const loaded = new Array(tiles.length).fill(null);
    const failed = [];
    let next = 0;
    async function lane() {
        while (next < tiles.length && latest === id) {
            const index = next;
            next += 1;
            const wanted = tiles[index];
            const hit = cache.get(wanted.url);
            if (hit) {
                remember(wanted.url, hit, cacheRows);
                loaded[index] = hit;
                continue;
            }
            const result = await fetchTile((url, init) => fetch(url, init), wanted.url, wanted.bytes);
            if (result.ok) {
                remember(wanted.url, result.tile, cacheRows);
                loaded[index] = result.tile;
            }
            else {
                failed.push({ url: wanted.url, status: result.status });
            }
        }
    }
    await Promise.all(Array.from({ length: Math.min(PARALLEL, tiles.length) }, lane));
    if (latest !== id)
        return { id, stale: true };
    const present = [];
    const present_budgets = [];
    loaded.forEach((tile, index) => {
        if (tile) {
            present.push(tile);
            present_budgets.push(budgets[index]);
        }
    });
    const built = buildCollections(present, present_budgets, { mode, zoom, scale });
    return {
        id,
        loaded: present.length,
        failed,
        count: built.count,
        points: JSON.stringify(built.points),
        lines: JSON.stringify(built.lines),
    };
}
self.onmessage = async ({ data }) => {
    if (data?.type !== "render")
        return;
    try {
        self.postMessage(await render(data));
    }
    catch (error) {
        self.postMessage({ id: data.id, loaded: 0, failed: [{ url: "", status: -1 }], count: 0, points: "", lines: "", error: String(error instanceof Error ? error.message : error) });
    }
};
