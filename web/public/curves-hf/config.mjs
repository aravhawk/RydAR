export const CURVES_BASE_URL = "https://huggingface.co/datasets/aravhawk/rydar-curves/resolve/main/";
export const LINE_MINZOOM = 11.5;
export const PROFILES = {
    desktop: { minZoom: 9.5, maxTiles: 24, maxCurves: 120000, cacheRows: 400000, pad: 0.1 },
    mobile: { minZoom: 10.5, maxTiles: 12, maxCurves: 40000, cacheRows: 120000, pad: 0.05 },
    saver: { minZoom: 11.5, maxTiles: 8, maxCurves: 25000, cacheRows: 60000, pad: 0 },
};
export function pickProfile({ narrow = false, coarsePointer = false, saveData = false } = {}) {
    if (saveData)
        return PROFILES.saver;
    return narrow || coarsePointer ? PROFILES.mobile : PROFILES.desktop;
}
export function resolveBaseUrl(search = "", fallback = CURVES_BASE_URL) {
    const override = new URLSearchParams(search).get("curves");
    if (override === null)
        return fallback;
    if (override === "off")
        return "";
    if (/^\/(?!\/)[\w./-]*$/.test(override))
        return override.endsWith("/") ? override : `${override}/`;
    return fallback;
}
