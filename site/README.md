# BabyKit Marketing Site (`babykit.app`)

Static site for **BabyKit**, built as a Liquid Glass bento: frosted cards over the Outfit's print, a floating Dock that switches Outfit and Day/Night, and a Track Everything window whose phone flies between its tabs.

- **Astro** renders the pages (`/`, `/features`, `/automations`, `/support`, `/privacy`, `/terms`, `/license` and the 404 page) to `dist/` and optimises every screenshot to WebP.
- **React + Motion** power the two interactive islands: `src/components/Dock.tsx` and `src/components/Track.tsx`.
- Fonts (Geist, Geist Mono) are self-hosted through Fontsource. The only third-party request is Cloudflare Web Analytics, which Cloudflare Pages adds to the live site.
- The GitHub mark comes from [Octicons](https://github.com/primer/octicons) under the [MIT License](public/octicons-LICENSE.txt).

## Commands

```sh
cd site
pnpm install
pnpm dev      # local preview
pnpm build    # builds static output into site/dist/
```

## Where things live

- `src/data/copy.json` · the site's own words. Locked copy; edit it here, not in the pages.
- `../docs/legal/*.md`, `../LICENSE`, `../NOTICE` · the app's legal text, which `/privacy`, `/terms` and `/license` render at build time. Edit the source, never a copy. The privacy page adds two website-only sections, This website and Contact, from `copy.json`.
- `src/data/outfits.ts` · the five Outfits and their Day/Night palettes (hex values from `App/iOS/Home/Outfits.swift`). The palette CSS is generated from this file and inlined in `<head>`.
- `src/lib/theme.ts` · reads, saves (`localStorage`: `bk-outfit`, `bk-mode`), and animates the Outfit and mode.
- `src/lib/shots.ts` + `src/components/Device.tsx` · each device holds all ten Outfit × mode variants of a screen; CSS shows the one `<html>` is wearing, so switching needs no re-render and never flashes.
- `src/assets/screenshots/framed/` · every screen in its Apple device. Generated; see [Screenshots](#screenshots).

## Screenshots

`pnpm screenshots` rebuilds them from this checkout's app, so run it with the app version you want to show.

1. `scripts/render.sh` renders the iPhone and iPad screens in every Outfit and mode through the app's snapshot tests, into `build/site-shots`. Pass a test name from `scripts/SiteScreenshots.swift`, such as `testGoals`, to redo only its screens.
2. `scripts/frame.mjs` frames them with MacStories' Apple Frames CLI ([`frames`](https://github.com/viticci/frames-cli)), which must be installed with its assets. Device and color are set at the top of the file.

Apple Watch screens aren't rendered. Replace the 416 × 496 captures in `src/assets/screenshots/watch/` by hand, then run step 2.

## Before launch

Set `appStoreUrl` in `src/data/site.ts` to flip every "Coming soon on iPhone" badge into an App Store download link.

## Cloudflare Pages settings

- **Root directory:** `site`
- **Build command:** `pnpm build`
- **Build output directory:** `dist`

## Publishing

The [Website workflow](../.github/workflows/site.yml) publishes changes to `site/`, `docs/legal/`, `LICENSE`, `NOTICE`, or the workflow itself when they reach `main`. Pull requests and manual runs only build the site.

**Deploy website** downloads the built `site/dist` artifact and publishes it to the `babykit` Cloudflare Pages project. Store `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_API_TOKEN` in the `website-production` GitHub environment. Restrict that environment to the `main` branch.
