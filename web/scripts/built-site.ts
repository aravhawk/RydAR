import { readFile } from "node:fs/promises";

export const pagesDir = new URL("../.next/server/app/", import.meta.url);

// Inspect the prerendered document, excluding Next's serialized copy of the React tree.
export async function readPage(name: string) {
  const html = await readFile(new URL(name, pagesDir), "utf8");
  const markup = html.replace(/<script id="_R_">.*?<\/script>/gs, "");
  return markup.replace(/<script>self\.__next_f[\s\S]*?<\/script>/g, "")
    .replace(/<script>\(self\.__next_f[\s\S]*?<\/script>/g, "")
    .replaceAll("<!-- -->", "").replaceAll("/>", ">");
}

export async function readSiteFile(name: string): Promise<string> {
  if (!name.endsWith(".html")) return readFile(new URL(`../public/${name}`, import.meta.url), "utf8");
  const html = await readPage(name);
  if (name !== "index.html") return html;
  const script = "curves-hf/map.mjs";
  if (!html.includes(`/${script}`)) throw new Error("Missing map module");
  return html + await readSiteFile(script);
}
