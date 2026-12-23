---
name: app-icon
description: Change or preview the BabyLog Home Screen and Dev icons. Use for cotton styles, Classic icons, reusable SVG garment glyphs, the dark-mode sky, an icon switcher or an Outfit.
---

# The app icon

Each icon combines a shape, a fabric colour and a background. `scripts/app-icon.py` generates the three Icon Composer bundles. The next run overwrites edits to the bundles.

The default is Daybreak, a smiling sun on ribbed cotton over clouds. In dark mode a sleeping periwinkle moon replaces the sun and the Nightlight sky replaces the clouds. Dev and Cloudflare R2 use the plain Snow bodysuit on a drafting grid. Dev is blue and R2 is orange.

## Change an icon

1. Set the channel's shape, fabric and background in `SHIPPED` in `scripts/app-icon.py`. Choose a shape from `SHAPES`, a fabric from `FABRICS` and a background from `BACKGROUNDS` or `GRIDS`. Edit the garment paths and shading in `scripts/app-icon-cotton.swift`.
2. Preview all three shapes with `python3 -I scripts/app-icon.py --all <scratch-dir> --fabric linen --background daybreak --png`. For the R2 grid, use `--fabric snow --background r2`. Omit both filters to include every combination and both grids.
3. Inspect the Default, Dark, TintedDark and ClearLight PNGs at Home Screen size (60pt) and large. Use Icon Composer's `ictool` renders to check that the silhouette still reads as baby clothing.
4. Run `python3 -I scripts/app-icon.py` to regenerate the shipped icons. Commit the generator changes and the affected `.icon` folders together.

Run `python3 -I scripts/app-icon.py --help` to list colour names. Use `--all <scratch-dir>` without `--png` if you only need the bundles.

## Compare night skies

Set `DEFAULT_NIGHT` to choose the shipped sky. Preview a different entry from `NIGHTS` with `--night`. Use a separate folder for each sky because the filenames only include the shape, fabric and daytime background.

```sh
output=$(mktemp -d)
for sky in nightlight moon-tide aurora dusk stars; do
    python3 -I scripts/app-icon.py --all "$output/$sky" --fabric linen --background daybreak --night "$sky" --png
done
```

Compare the Dark renders. Check that the moon and stars clear all three silhouettes and the landscape. The sky must leave Default, TintedDark, ClearLight and the Dev grid unchanged.

## Reuse a saved design

Keep the archive in `design/app-icons/` outside the app targets. Copy a design to a scratch directory before experimenting.

- The [Cotton gallery](../../../design/app-icons/Cotton/README.md) holds the original Oat, Clementine, Sailor, Sweetheart, Sunny and Daybreak bundles, including both moon colours. Use the generator for the sewn version.
- **Classic** holds the original peach `AppIcon.icon`, blue `AppIconDev.icon`, `footie-peach.icon` and `cuffed-peach.icon`. Each bundle's `Assets/onesie.svg` is a reusable vector glyph without the background. Keep the SVG masks with the cuffs.
- **Original** holds the first two lowercase “b” PNGs.
- **Cotton** uses `footie` for the straight leg with a narrow rounded toe. The Swift renderer also retains `footie-wide` and `footie-tapered` for comparison. These two studies stay out of the standard preview grid.

Export transparent cotton glyphs in Oat with the following command. Use the hex values from `FABRICS` for other colours. Replace `plain` with `sun` or `moon` to include the embroidery.

```sh
output=$(mktemp -d)
swift -O scripts/app-icon-cotton.swift "$output" bodysuit F6E0C2 plain footie F6E0C2 plain cuffed F6E0C2 plain footie-wide F6E0C2 plain footie-tapered F6E0C2 plain
```

### Classic colour recipes

Use these original sRGB values when recolouring a copy of a Classic bundle. Set the gradient in Icon Composer. Replace the fabric and detail fills and strokes in `onesie.svg`. Preserve the white mask and blend the two colours equally for the cuffs.

| Classic | Top | Bottom | Fabric | Detail |
| --- | --- | --- | --- | --- |
| Peach | `#FFCBB0` | `#FF9473` | `#FFF8EC` | `#EDBFA8` |
| Sky | `#93CEF8` | `#4696E6` | `#FFF8EC` | `#B4CDE6` |
| Periwinkle | `#AEB8F9` | `#6F7BE4` | `#FFF8EC` | `#C2BEE8` |
| Teal | `#79DAD5` | `#2AA9AE` | `#FFF8EC` | `#B0D6CD` |
| Butter | `#FFE896` | `#F7C23C` | `#FFF8EC` | `#E6C988` |
| Inverted | `#FFF8EA` | `#F3E3C8` | `#7C88EA` | `#5A66CB` |
| Dev | `#45B8FF` | `#1565E6` | `#FFFFFF` | `#B9D2F0` |

## What the drawings rely on

- **One garment per appearance.** Paint the motif into the fabric before shading it. Carry the ribs and grain through the embroidery. Keep the glass shadow on the whole garment. A separate shadow under the sun or moon makes it look like a sticker.
- **Cotton grain.** Use seeded, irregular texture. A repeating weave can show bands at small sizes.
- **Fit.** Keep the garment about 80% of the tile height. Match the footie's leg taper to the cuffed onesie down to the ankle. Round only the toes. Check for stars touching the sleeves after changing the outline.
- **Shadow.** Keep glass enabled on the garment group. Icon Composer drops the floating shadow on a flat garment layer.
- **The neck is the widest opening.** Keep sleeves, legs, cuffs and feet narrower so the silhouette reads as clothing.
- **Dark mode's sky is a layer.** iOS paints its own dark background over the fill. The opaque `night.svg` covers the glow in dark mode.
- **Dev and R2 keep their drafting grids.** Use snow fabric and the channel's `guides.svg` layer so its colour survives dark mode.
