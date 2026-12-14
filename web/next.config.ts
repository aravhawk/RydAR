import type { NextConfig } from "next";

const config: NextConfig = {
  // Only the four known slugs should resolve. Unknown addresses must return a 404.
  cacheComponents: false,
  turbopack: { root: process.cwd() },
};

export default config;
