import { getImage } from "astro:assets";
import type { ImageMetadata } from "astro";
import { OUTFIT_IDS } from "../data/outfits";

export type DeviceKind = "iphone" | "ipad" | "watch";

export interface ShotVariant {
  /** Outfit id and "light" | "dark", or null for a screenshot that never changes (Apple Watch). */
  outfit: string | null;
  mode: "light" | "dark" | null;
  src: string;
  width: number;
  height: number;
}

export interface Shot {
  device: DeviceKind;
  screen: string;
  alt: string;
  variants: ShotVariant[];
}

const framed = import.meta.glob<{ default: ImageMetadata }>("../assets/screenshots/framed/*.webp", {
  eager: true,
});

// Twice the widest CSS size each device is drawn at. Home is the large iPhone in the hero.
const WIDTH: Record<DeviceKind, number> = { iphone: 640, ipad: 1520, watch: 360 };
const HOME_WIDTH = 880;

async function variant(
  device: DeviceKind,
  screen: string,
  outfit: string | null,
  mode: "light" | "dark" | null,
): Promise<ShotVariant> {
  const filename = outfit ? `${device}-${screen}-${outfit}.${mode}.webp` : `${device}-${screen}.webp`;
  const source = framed[`../assets/screenshots/framed/${filename}`]?.default;
  if (!source) throw new Error(`shots: ${filename} is missing from framed/`);
  const width = device === "iphone" && screen === "home" ? HOME_WIDTH : WIDTH[device];
  const img = await getImage({ src: source, width, format: "webp", quality: 84 });
  return { outfit, mode, src: img.src, width, height: Math.round((width * source.height) / source.width) };
}

const cache = new Map<string, Promise<Shot>>();

/** Every Outfit and mode of one screen, optimised once per build. */
export function shot(device: DeviceKind, screen: string, alt: string): Promise<Shot> {
  const key = `${device}-${screen}`;
  let found = cache.get(key);
  if (!found) {
    found = (async () => {
      const variants =
        device === "watch"
          ? [await variant(device, screen, null, null)]
          : await Promise.all(
              OUTFIT_IDS.flatMap((outfit) =>
                (["light", "dark"] as const).map((mode) => variant(device, screen, outfit, mode)),
              ),
            );
      return { device, screen, alt, variants };
    })();
    cache.set(key, found);
  }
  return found.then((s) => ({ ...s, alt }));
}
