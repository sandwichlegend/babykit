export type OutfitId = "standard" | "duck" | "cloud" | "berry" | "tulip";
export type Mode = "day" | "night";

/** One colour per role, as [day, night]. */
type Pair = [string, string];

export interface OutfitSpec {
  id: OutfitId;
  name: string;
  fabric: string;
  suit: string;
  /** Repeat print and weave, absent for Standard. */
  tile?: string;
  weave?: string;
  colors: Record<"sky" | "ground" | "sun" | "base" | "dye" | "paper" | "ink" | "muted", Pair>;
}

// sky / ground / sun / base / dye / paper are the hex pairs in App/iOS/Home/Outfits.swift.
// Standard wears Ocean's dye (OutfitTint.oceanDye). ink and muted are the site's own text colours.
export const OUTFITS: OutfitSpec[] = [
  {
    id: "standard",
    name: "Standard",
    fabric: "Liquid Glass",
    suit: "/outfits/standard-suit.webp",
    colors: {
      sky: ["#bfe4fd", "#173454"],
      ground: ["#e5f3fc", "#11243a"],
      sun: ["#ffebd0", "#4c3b5b"],
      base: ["#f6f7f9", "#0c1320"],
      dye: ["#006393", "#89dafa"],
      paper: ["#ffffff", "#162133"],
      ink: ["#112638", "#f1f5f9"],
      muted: ["#455c6e", "#a6bacd"],
    },
  },
  {
    id: "duck",
    name: "Duck pond",
    fabric: "Pointelle",
    suit: "/outfits/duck-suit.webp",
    tile: "/outfits/duck-tile.webp",
    weave: "/outfits/pointelle.webp",
    colors: {
      sky: ["#c2e8d6", "#184a41"],
      ground: ["#e5f2e6", "#182f34"],
      sun: ["#fff0c8", "#584e37"],
      base: ["#f7f8f1", "#101d22"],
      dye: ["#176651", "#87e5c6"],
      paper: ["#ffffff", "#1d3537"],
      ink: ["#133129", "#ecf7f3"],
      muted: ["#44655a", "#a6c7bd"],
    },
  },
  {
    id: "cloud",
    name: "Raincloud",
    fabric: "Muslin",
    suit: "/outfits/cloud-suit.webp",
    tile: "/outfits/cloud-tile.webp",
    weave: "/outfits/muslin.webp",
    colors: {
      sky: ["#aed4ff", "#254c72"],
      ground: ["#e2edf9", "#202d48"],
      sun: ["#e6e2ff", "#503f67"],
      base: ["#f6f8fb", "#101828"],
      dye: ["#355f9f", "#a9caff"],
      paper: ["#ffffff", "#1e2b40"],
      ink: ["#162b47", "#eef4fb"],
      muted: ["#486180", "#adc0d8"],
    },
  },
  {
    id: "berry",
    name: "Berry patch",
    fabric: "Quilt",
    suit: "/outfits/berry-suit.webp",
    tile: "/outfits/berry-tile.webp",
    weave: "/outfits/quilt.webp",
    colors: {
      sky: ["#ffd0cc", "#693545"],
      ground: ["#ffede4", "#3c2232"],
      sun: ["#fff0cc", "#794936"],
      base: ["#fcf7f4", "#21151f"],
      dye: ["#a13653", "#ffa0b5"],
      paper: ["#fffdfa", "#392832"],
      ink: ["#3b1822", "#fdf2f5"],
      muted: ["#6e4652", "#d4b2bd"],
    },
  },
  {
    id: "tulip",
    name: "Tulips",
    fabric: "Muslin",
    suit: "/outfits/tulip-suit.webp",
    tile: "/outfits/tulip-tile.webp",
    weave: "/outfits/muslin.webp",
    colors: {
      sky: ["#ded2fa", "#49376c"],
      ground: ["#f2eafa", "#302843"],
      sun: ["#ffe0e8", "#653753"],
      base: ["#f8f6fb", "#1b1525"],
      dye: ["#694593", "#d6b7fa"],
      paper: ["#ffffff", "#30293e"],
      ink: ["#291b3d", "#f5f1fc"],
      muted: ["#5a4a70", "#c2b4d8"],
    },
  },
];

export const OUTFIT_IDS = OUTFITS.map((o) => o.id);

/**
 * The palette as CSS, inlined in <head> so the first paint already wears the saved Outfit.
 * Each palette is also a `.pal-<id>` class, so a swatch can wear an Outfit the page isn't in.
 */
export function paletteCss(): string {
  const vars = (o: OutfitSpec, i: 0 | 1) =>
    Object.entries(o.colors)
      .map(([k, v]) => `--${k}:${v[i]}`)
      .concat([
        `--tile:${o.tile ? `url("${o.tile}")` : "none"}`,
        `--weave:${o.weave ? `url("${o.weave}")` : "none"}`,
      ])
      .join(";");
  return OUTFITS.map(
    (o) =>
      `html[data-outfit="${o.id}"],.pal-${o.id}{${vars(o, 0)}}` +
      `html[data-mode="night"][data-outfit="${o.id}"],html[data-mode="night"] .pal-${o.id}{${vars(o, 1)}}`,
  ).join("\n");
}

/** Shows exactly one screenshot variant per device, by the Outfit and mode on <html>. */
export function variantCss(): string {
  return OUTFITS.flatMap((o) =>
    (["day", "night"] as const).map(
      (m) =>
        `html[data-outfit="${o.id}"][data-mode="${m}"] .v[data-o="${o.id}"][data-m="${m === "day" ? "light" : "dark"}"]{display:block}`,
    ),
  ).join("\n");
}
