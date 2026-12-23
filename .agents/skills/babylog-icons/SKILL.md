---
name: babylog-icons
description: >-
  Generate, cut out, and QA BabyLog's custom 3D tactile miniature app icons
  (inspired by Airbnb's 2025 redesign and Icons8 3D Fluency) plus paired flat
  custom SF Symbols for monochrome iOS surfaces. Use when designing new Entry
  kind icons, Custom category icons, or updating existing BabyLog icons.
---

# BabyLog Custom Icon Design System

## Shipped in App: Flat Template SVG Glyphs (`App/Shared/KindIcons.xcassets`)

BabyLog currently ships single-path monochrome template SVG glyphs for each Entry kind (`glyph-breastfeed`, `glyph-bottle`, `glyph-pumping`, `glyph-diaper`, `glyph-sleep`, `glyph-measurement`, `glyph-custom`, and `glyph-feeds`) and for each Medication unit (`glyph-dropper` for drops, `glyph-syringe` for mL, `glyph-pill` for tablets, `glyph-inhaler` for puffs, and `glyph-medicine` for every other unit, picked by `MedicationUnit.iconAsset`) rendered through `KindIcon` in `App/Shared/KindStyle.swift` across the app, widgets, and Live Activities.

### Flat Glyph Rules
- **Format:** `viewBox="0 0 24 24"`, single `<path fill="#000000" fill-rule="evenodd" d="..."/>`, with `"preserves-vector-representation": true` and `"template-rendering-intent": "template"` in each `.imageset/Contents.json`.
- **True alpha cutouts:** Never fake cutouts with white fills, strokes, or masks—iOS template tinting colors every opaque pixel. Use real boolean geometry / `evenodd` holes (`1.3–1.5` unit gaps on the 24-grid) so cutouts stay open down to `14pt`.
- **Optical box:** Keep artwork balanced inside `2..22` with soft SF-Symbols-Rounded weight.
- **Sizing:** `KindIcon` draws glyphs at `round(size * 0.56)` inside `tint.opacity(0.15)` circles for `badge: true` (`32pt` Quick actions & Data rows, `36pt` Entry rows & Running timers, `40pt` Lock Screen Live Activity), and bare at `13–17pt` in day tallies, Patterns chips, widgets, and Dynamic Island.
- **OS-restricted slots:** Control Center (`Controls.swift`), Lock Screen `accessoryInline`, and system menus (`All actions`, widget configuration) keep SF Symbols unless promoted to `.symbolset` custom SF Symbols.

---

## Tabled / Future Exploration (Issue #78): 3D Tactile Miniature Pipeline

The 3D miniature pipeline below was prototyped and validated locally, then tabled in GitHub issue `#78` (*Prototype: 3D icon model pipeline for micro-animations and dynamic skin/hair recoloring*) to revisit for hero surfaces, micro-animations, and dynamic skin/hair recoloring.

### 1. Visual North Star

- **Style:** Airbnb 2025 tactile miniature realism—real physical tabletop objects photographed in a soft studio light box, with chunky, friendly, approachable proportions. Never cartoonish, never flat clip art, never glossy Web 2.0 plastic.
- **One grounded physical object per icon:** Strictly **no floating props** (no detached hearts, milk droplets, sparkles, `Zzz` letters, text, or numbers). Every concept reads through the physical object itself.
- **Chunky, unified proportions:** Every icon—including living figurines like Breastfeeding—uses compact, softly rounded, chubby miniature proportions so objects and figurines feel carved from the same physical toy/tabletop world and stay instantly legible down to `26pt`.
- **Smooth matte-satin & frosted surfaces:** Rely on smooth matte-satin clay/silicone and frosted translucent glass/acrylic with **broad, clean tactile cues** (beveled rims, ridged collars, softly folded seams, molded ticks). Avoid noisy micro-textures (fine knit weaves, grainy ceramic pores) that turn muddy at `26–40pt`.
- **Anti-clip-art bans:** No cartoon eyes, no curved smile strokes, no pink blush ovals, no white pill-shaped gloss stickers, no dark outlines.
- **Human figures:** Always **faceless sculptural minimalist figures** in smooth warm cream-bisque matte clay (zero facial features). Keeps the tone warm and modern, avoids defaulting to one skin tone, and leaves a clean path to optional user-selectable skin/hair clay variants later.

## 2. Color System (Real-World Materials + Juicy Signature Accents)

Build every object from calm, believable real-world base materials—warm cream-bisque matte clay, warm oat-cream milk (`#FFF3DC`), cool frosted-white silicone/borosilicate glass—paired with **one bright, juicy BabyLog accent (~15–20% punchier than muted pastel)** so every Entry kind scans instantly at `26pt` and on widgets:

| Entry Kind | SwiftUI Tint | Signature Accent Role & Palette | Real-World Base Material |
| --- | --- | --- | --- |
| **Breastfeed** | `.pink` | Juicy warm coral-rose (`#F25C8A` → `#D93D6F`) smooth draped wrap/shawl | Smooth warm cream-bisque sculptural figurine + soft oat-cream swaddle |
| **Pumping** | `.purple` | Vibrant soft-touch plum-violet (`#935CF6` → `#6E3BD6`) dome cap, ridged collar & curved squeeze handle | Frosted translucent white silicone flange + squat frosted glass bottle half-full of oat-cream milk (3 molded ticks) |
| **Diaper change** | `.teal` | Juicy bright teal (`#1CC5B3` → `#0F998C`) rounded fastener tabs & subtle contoured waist trim | Chunky smooth matte warm-cream folded diaper miniature with soft pillowy gathers |
| **Bottle feed** | `.orange` | Juicy tangerine-orange (`#FF8F26` → `#E86B10`) ridged collar ring | Chunky squat frosted translucent baby bottle + soft frosted-silicone nipple + warm oat-cream milk (3 molded ticks) |
| **Sleep** | `.indigo` | Rich luminous indigo (`#5E5CE6` → `#4038C8`) plush crescent moon or contoured sleep bolster | Soft matte oat-cream pillow/cloud cradle integrated into one single grounded object |
| **Measurement** | `.green` | Fresh juicy emerald-green (`#26C966` → `#16A34A`) soft-touch coiled tape casing or ruler accent | Smooth warm cream/pale-maple measuring band with clean molded tick ridges (no printed numerals) |
| **Custom** | `.brown` | Warm honey-caramel (`#E08222` → `#BA5E10`) rounded tactile star block or nursery block | Smooth warm satin wood/clay base |

## 3. Camera, Lighting & Background (Locked Across the Set)

- **Camera:** Slightly elevated **3/4 front-left angle** (~15–20° elevation), centered with generous ~14% uniform margin on all sides (nothing cropped).
- **Optical balance for tall/narrow objects:** Give tall slender objects (like Bottle or Measurement) a stout, chubby body and a playful **~15–20° diagonal tilt** so their bounding box has the same visual heft at `26px` as wider objects (Diaper, Pumping, Breastfeed).
- **Avoid bright-white interior cavities:** Any open hollow interior (like a diaper waistband opening) must be rendered with a clearly shaded, warmer/darker interior surface so Apple Vision keeps it solid instead of punching a transparent hole through it.
- **Lighting:** Soft diffused studio key light from upper-left, gentle warm bounce fill, natural PBR crevice ambient occlusion, realistic frosted translucency where glass/silicone meets liquid.
- **Background:** Completely flat, uniform, seamless pure white (`#FFFFFF`), zero horizon line, zero vignette, zero extra props.
- **Shadow policy:** **No baked floor shadow** in final PNGs. Apple Vision strips the white studio background and floor shadow together, keeping dark mode edges razor-clean. SwiftUI can apply a subtle native `.shadow(...)` on light cards where desired.

## 4. Generation & Cutout Workflow

### Step 1: Generate the raw 3D render
Invoke the `image-generator` subagent using this prompt template (fill in `{SUBJECT}`, `{MATERIALS_AND_COLORS}`, and `{DISTINCTION_NOTE}`):

```text
Generate a single high-craft 3D miniature app icon for {NAME} for a warm iOS baby-tracking app.

Style: Inspired by Airbnb's 2025 tactile 3D miniature icons — real physical tabletop craft, PBR studio-lit miniature object, soft Blender Cycles global illumination, smooth matte-satin clay/silicone and frosted translucent glass materials. Chunky, compact, rounded miniature proportions that read unmistakably even at 26px. NEVER cartoonish, NEVER mid-2000s glossy clip art, NO noisy fine micro-textures or knit grain — keep surfaces smooth matte-satin with clean, broad sculpted details (beveled rims, ridged collars, soft broad folds).

Subject: {SUBJECT}
Strictly ONE cohesive, grounded physical object ONLY. NO floating hearts, NO floating droplets, NO sparkles, NO Zzz letters, NO facial features (no eyes, mouth, or blush), NO printed text or numbers. {DISTINCTION_NOTE}

Materials & Color: {MATERIALS_AND_COLORS}

Camera & Framing: Slightly elevated 3/4 front-left angle (~18 degrees), centered with generous ~14% uniform margin on all sides so nothing clips. Compact, chunky silhouette.

Lighting & Background: Soft diffused studio key light from upper-left, gentle warm fill light, crisp crevice ambient occlusion. Isolate the object on a completely flat, uniform, solid pure white (#FFFFFF) seamless background with zero floor horizon line, zero props, and zero vignette.
```

### Step 2: Cut out to transparent PNG (and optional Xcode `.imageset`)
Run the repo's zero-dependency macOS Vision script:

```bash
# Preview/working 512px transparent PNG:
scripts/icon-cutout.swift <raw-render.jpg> build/icons/<name>.png

# Export directly into an Xcode Asset Catalog imageset (@1x 128px, @2x 256px, @3x 384px):
scripts/icon-cutout.swift <raw-render.jpg> build/icons/<name>.png \
  --imageset App/iOS/Assets.xcassets/Icons/<Name>.imageset
```

### Step 3: Visual QA (Required before shipping an icon)
Inspect every generated cutout in an HTML preview (`html_preview` / `html_render`) checking all four surfaces:
1. **Light card (`#FBF9F6`) at `104px`** — pale frosted/cream rims stay distinct from the card; no clipped edges.
2. **Dark card (`#18181C`) at `104px`** — razor-clean Vision alpha edge with zero white halo or leftover floor shadow smudge.
3. **Quick Action tile (`40px`, light)** — accent hue pops immediately; object reads in < 200ms.
4. **Compact log row (`26px`, dark)** — silhouette stays unmistakable and never merges into an ambiguous blob; Breastfeed, Bottle, and Pumping are trivially distinguishable from each other at `26px`.
5. **Set cohesion** — check next to existing icons (same 3/4 angle, same chunky optical weight, same smooth matte-satin finish, harmonized juicy accent brightness). Re-generate if any single icon drifts in scale, texture noise, or angle.

## 5. Dual-Format iOS Integration (Color vs. Monochrome Slots)

- **Full-color 3D PNGs** go everywhere iOS supports full-color assets: main app Home Screen, Quick Actions, Entry rows, Entry editor, Home Screen Widgets (full-color mode), and expanded Live Activities.
- **Paired flat custom SF Symbols** go in strictly monochrome OS slots: Control Center (`App/Widgets/Controls.swift`), tinted/accented Lock Screen widgets, and compact Dynamic Island leading/trailing slots. Match the silhouette of the 3D miniature (e.g., flat rounded breast-pump silhouette for Pumping, folded diaper silhouette for Diaper) so the icon language feels unified across every iOS surface.

## 6. Future Representation Variants (Living Figures)

When adding optional user-selected skin tone & hair style/color customization for living-figure icons (e.g., Breastfeeding):
- Keep the smooth faceless sculptural clay silhouette and rose wrap identical.
- Generate a compact curated matrix of clay finishes (e.g. 5 warm clay skin tones × 3–4 hair styles/colors) using the same reference-locked prompt and Vision cutout pipeline, keyed in `App/iOS/Assets.xcassets`.
