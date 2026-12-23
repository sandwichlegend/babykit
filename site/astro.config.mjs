import { defineConfig } from "astro/config";
import react from "@astrojs/react";

// Static output for Cloudflare Pages (`site/dist`), one directory per route.
export default defineConfig({
  site: "https://babykit.app",
  output: "static",
  trailingSlash: "ignore",
  build: { format: "directory" },
  integrations: [react()],
});
