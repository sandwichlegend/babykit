#!/usr/bin/env python3
"""Generate BabyLog's Icon Composer bundles.

    python3 -I scripts/app-icon.py
    python3 -I scripts/app-icon.py --all DIR --fabric linen --background daybreak --png
    python3 -I scripts/app-icon.py --all DIR
"""
import argparse
import itertools
import json
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
ICTOOL = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
SHAPES = ("bodysuit", "footie", "cuffed")
FABRICS = {
    "snow": "FFFFFF",
    "cream": "FFFAEF",
    "oat": "F6E0C2",
    "butter": "FFE991",
    "peach": "FFC6A2",
    "blush": "FFC9DA",
    "mint": "A7F0D5",
    "ice-blue": "BEEBFF",
    "lilac": "E0CEFF",
    "linen": "FBE8CC",
}

CLOUDS = """<defs>
<linearGradient id="haze" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#EDFFFF" stop-opacity=".70"/><stop offset=".95" stop-color="#A1DDFF" stop-opacity=".08"/></linearGradient>
<linearGradient id="mist" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#FFF8EA" stop-opacity=".86"/><stop offset="1" stop-color="#CEE3FF" stop-opacity=".58"/></linearGradient>
</defs>
<path fill="url(#haze)" d="M-20 574 C57 538 147 593 152 682 C229 658 290 688 317 753 L620 803 C662 691 771 618 860 637 C875 545 935 493 1044 502 V1044 H-20Z"/>
<path fill="url(#mist)" transform="translate(0 54)" d="M-20 747 C48 704 143 736 169 817 C253 774 334 843 356 931 C425 955 559 982 635 918 Q677 842 775 856 C793 799 836 767 900 779 C914 710 978 683 1044 697 V1044 H-20Z"/>"""

# Gradient top and bottom, then the centre and edge of the glow behind the garment.
BACKGROUNDS = {
    "daybreak": ("#298DE1", "#3FAED7", "#8AF2FF", "#48CBEF"),
    "pool": ("#61D7FF", "#0483D1", "#B5FAFF", "#69E2FF"),
    "azure": ("#279EFF", "#005BEC", "#99EDFF", "#65C7FF"),
    "cornflower": ("#94BAFF", "#4162DB", "#D2E7FF", "#94C2FF"),
    "denim": ("#75ACCF", "#214C84", "#BFE6FF", "#77BDF0"),
    "ocean": ("#219FCB", "#003D79", "#8AF2FF", "#48CBEF"),
    "indigo": ("#6A79E9", "#292885", "#B1CFFF", "#858AFF"),
    "seafoam": ("#77DFBF", "#169C8F", "#CBFFEE", "#85FBD1"),
    "jade": ("#2ED49C", "#006D55", "#AAFFE6", "#61EDBE"),
    "clover": ("#74D784", "#108443", "#D9FFAF", "#9AF891"),
    "eucalyptus": ("#79BBA5", "#295F5B", "#D2FADB", "#97DBBF"),
    "forest": ("#409C68", "#093F31", "#B0E7A2", "#5ABE83"),
    "olive": ("#ADCA68", "#566E2C", "#E4FFA1", "#CADF7C"),
    "soft-sky": ("#9EDAFF", "#459AEC", "#C2F4FF", "#83DCFF"),
    "bright-sky": ("#41AFFF", "#1474F1", "#C2F4FF", "#83DCFF"),
    "cobalt": ("#548CFF", "#1639BF", "#A8DCFF", "#73ABFF"),
    "lagoon": ("#56DCD6", "#058FA1", "#CCFFEC", "#8AF6EE"),
    "sage": ("#B8DBB3", "#569980", "#EEFCC9", "#CAEFBC"),
    "pine": ("#48B69F", "#075352", "#B7F7D0", "#64D3AC"),
    "periwinkle": ("#AEB8F9", "#6F7BE4", "#E1EAFF", "#B6CCFF"),
    "orchid": ("#D3A6FA", "#9352CD", "#FFE0FB", "#E7AFFC"),
    "midnight": ("#404D92", "#0A1238", "#8CACF8", "#5A74C8"),
    "peach": ("#FFCBB0", "#FF9473", "#FFF2C4", "#FFCCA6"),
    "rose": ("#FFACC3", "#DA4D7B", "#FFE1D7", "#FFB4B4"),
    "marigold": ("#FFE080", "#F19B28", "#FFF4C6", "#FFE697"),
}
SHIPPED = {
    "AppIcon": ("bodysuit", "linen", "daybreak"),
    "AppIconDev": ("bodysuit", "snow", "dev"),
    "AppIconR2": ("bodysuit", "snow", "r2"),
}

DEFAULT_NIGHT = "nightlight"

STARS = """<g fill="#FFF4D6"><circle cx="170" cy="190" r="9"/>{corner_star}<circle cx="917" cy="351" r="6"/><circle cx="120" cy="560" r="7"/><circle cx="250" cy="860" r="6"/><circle cx="820" cy="850" r="9"/><circle cx="578" cy="68" r="5"/><circle cx="265" cy="91" r="5"/>
<path d="M811 {sparkle_y} l8 22 22 8 -22 8 -8 22 -8 -22 -22 -8 22 -8z"/><path d="M136 289 l6 16 16 6 -16 6 -6 16 -6 -16 -16 -6 16 -6z"/></g>"""

TIDE = """<path fill="#FFF3CC" d="M876 92 A49 49 0 1 0 923 163 A57 57 0 0 1 876 92Z"/>
<path fill="#3079B3" opacity=".56" d="M0 742 Q145 666 312 777 T693 789 T1024 692 V1024 H0Z"/>
<path fill="#164F86" d="M0 792 Q165 921 405 823 T790 830 Q931 892 1024 795 V1024 H0Z"/>
<path fill="#0D305D" d="M0 941 Q128 793 350 889 T751 902 Q925 817 1024 902 V1024 H0Z"/>"""

AURORA = """<defs>
<linearGradient id="ribbon" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#72EFFF" stop-opacity="0"/>
<stop offset=".76" stop-color="#4CFFD6" stop-opacity=".18"/>
<stop offset="1" stop-color="#81FFD4" stop-opacity=".67"/>
</linearGradient></defs>
<path fill="url(#ribbon)" d="M0 50 H1024 V476 C840 669 603 215 381 369 S112 691 0 674Z"/>
<path fill="url(#ribbon)" opacity=".68" d="M0 0 H1024 V212 C833 505 526 82 282 314 Q124 501 0 488Z"/>"""

DUSK = """<path fill="#724A81" opacity=".78" d="M0 710 Q61 624 162 694 Q245 647 308 738 Q414 712 510 816 Q622 672 760 748 Q774 650 890 682 Q940 574 1024 617 V1024 H0Z"/>
<path fill="#432F68" d="M0 808 Q110 713 224 814 Q324 779 413 870 H710 Q780 737 925 792 Q969 745 1024 761 V1024 H0Z"/>
<path fill="#2C2250" d="M0 912 Q122 805 257 915 Q355 876 451 959 H699 Q772 844 916 890 Q966 862 1024 881 V1024 H0Z"/>"""

# Sky top, sky bottom, light source, falloff, landscape.
NIGHTS = {
    "nightlight": ("#14244A", "#080E27", "#FFE9AD", "#FFA658", ""),
    "moon-tide": ("#0A163D", "#195993", "#C6FAFF", "#50B8FF", TIDE),
    "aurora": ("#101638", "#07303F", "#B5FFE6", "#1CE9C6", AURORA),
    "dusk": ("#2A2056", "#B25C82", "#FFE0A3", "#FF996A", DUSK),
    "stars": ("#1E2658", "#090C26", None, None, ""),
}


def night_sky(name):
    top, bottom, light, edge, landscape = NIGHTS[name]
    halo = ""
    if light:
        halo = f"""<defs><radialGradient id="halo" gradientUnits="userSpaceOnUse" cx="512" cy="512" r="516" gradientTransform="translate(0 -128) scale(1 1.25)">
<stop offset="0" stop-color="{light}"/>
<stop offset=".39" stop-color="{light}" stop-opacity=".83"/>
<stop offset=".59" stop-color="{edge}" stop-opacity=".40"/>
<stop offset=".80" stop-color="{edge}" stop-opacity=".09"/>
<stop offset="1" stop-color="{edge}" stop-opacity="0"/>
</radialGradient></defs>
<rect width="1024" height="1024" fill="url(#halo)" opacity="{0.42 if name == 'nightlight' else 1}"/>"""
    sky = f"""<defs><linearGradient id="night" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#night)"/>"""
    stars = STARS.format(
        corner_star='' if name == "moon-tide" else '<circle cx="840" cy="150" r="12"/>',
        sparkle_y=557 if name in ("dusk", "moon-tide") else 658,
    )
    return "\n".join(filter(None, [sky, halo, stars, landscape]))


# iOS replaces the fill in dark mode, so the grid layer needs the same gradient.
GRIDS = {
    "dev": ("blue", "#45B8FF", "#1565E6"),
    "r2": ("orange", "#FFAB40", "#F45B05"),
}
GUIDES = """<defs><linearGradient id="{name}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#{name})"/>
<g fill="none" stroke="#fff" stroke-width="5" stroke-opacity=".42"><circle cx="512" cy="512" r="150"/><circle cx="512" cy="512" r="290"/><circle cx="512" cy="512" r="430"/><path d="M512 0V1024M0 512H1024M0 0L1024 1024M1024 0L0 1024"/><path d="M222 0V1024M802 0V1024M0 222H1024M0 802H1024" stroke-opacity=".22"/></g>"""


def glow(centre, edge):
    return f"""<defs><radialGradient id="glow" gradientUnits="userSpaceOnUse" cx="512" cy="672" r="626">
<stop offset="0" stop-color="{centre}" stop-opacity=".8"/>
<stop offset=".65" stop-color="{edge}" stop-opacity=".333"/>
<stop offset="1" stop-color="{edge}" stop-opacity="0"/>
</radialGradient></defs>
<rect width="1024" height="1024" fill="url(#glow)"/>"""


def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n{body}\n</svg>\n'


def srgb(colour):
    return "srgb:" + ",".join(f"{int(colour[i : i + 2], 16) / 255:.5f}" for i in (1, 3, 5)) + ",1.00000"


def gradient(top, bottom):
    return {
        "linear-gradient": [srgb(top), srgb(bottom)],
        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}},
    }


def group(name, image, glass=False, dark=None):
    layer = {
        "name": name,
        "layers": [{"image-name": image, "name": name, "glass": glass}],
        "shadow": {"kind": "neutral", "opacity": 0.9} if glass else {"kind": "none", "opacity": 0.5},
        "translucency": {"enabled": False, "value": 0},
    }
    if glass:
        layer["specular"] = False
    if dark is not None:
        layer["opacity-specializations"] = [{"value": int(not dark)}, {"appearance": "dark", "value": int(dark)}]
    return layer


def motifs(background):
    return ("sun", "moon") if background == "daybreak" else ("plain",)


def write(path, garments, background, night_name):
    shutil.rmtree(path, ignore_errors=True)
    assets = path / "Assets"
    assets.mkdir(parents=True)
    shutil.copyfile(garments[0], assets / "onesie.png")
    if len(garments) == 1:
        onesies = [group("Onesie", "onesie.png", glass=True)]
    else:
        shutil.copyfile(garments[1], assets / "moon.png")
        onesies = [group("Moon", "moon.png", glass=True, dark=True), group("Onesie", "onesie.png", glass=True, dark=False)]
    if background in GRIDS:
        name, top, bottom = GRIDS[background]
        fill = gradient(top, bottom)
        (assets / "guides.svg").write_text(svg(GUIDES.format(name=name, top=top, bottom=bottom)))
        groups = [*onesies, group("Guides", "guides.svg")]
    else:
        top, bottom, centre, edge = BACKGROUNDS[background]
        fill = gradient(top, bottom)
        sky = glow(centre, edge)
        if background == "daybreak":
            sky += "\n" + CLOUDS
        (assets / "glow.svg").write_text(svg(sky))
        (assets / "night.svg").write_text(svg(night_sky(night_name)))
        groups = [*onesies, group("Night", "night.svg", dark=True), group("Glow", "glow.svg")]
    document = {"fill": fill, "groups": groups, "supported-platforms": {"squares": "shared"}}
    (path / "icon.json").write_text(json.dumps(document, indent=2) + "\n")


def render(icon, folder):
    for rendition in ("Default", "Dark", "TintedDark", "ClearLight"):
        out = folder / f"{icon.stem}-{rendition}.png"
        subprocess.run(
            [ICTOOL, str(icon), "--export-image", "--output-file", str(out), "--platform", "iOS"]
            + ["--rendition", rendition, "--width", "256", "--height", "256", "--scale", "2"],
            check=True,
            stdout=subprocess.DEVNULL,
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--all", metavar="DIR", type=pathlib.Path, help="write combinations to a preview directory")
    parser.add_argument("--fabric", choices=FABRICS)
    parser.add_argument("--background", choices=(*BACKGROUNDS, *GRIDS))
    parser.add_argument("--night", choices=NIGHTS, help="preview a dark-mode background")
    parser.add_argument("--png", action="store_true", help="render each preview with Icon Composer")
    args = parser.parse_args()
    if args.all:
        fabrics = [args.fabric] if args.fabric else FABRICS
        backgrounds = [args.background] if args.background else BACKGROUNDS
        icons = {
            args.all / f"{shape}-{fabric}-{background}.icon": (shape, fabric, background)
            for shape, fabric, background in itertools.product(SHAPES, fabrics, backgrounds)
        }
        if not args.fabric and not args.background and not args.night:
            for shape, background in itertools.product(SHAPES, GRIDS):
                icons[args.all / f"{shape}-{background}.icon"] = (shape, "snow", background)
    else:
        if args.fabric or args.background or args.png or args.night:
            parser.error("--fabric, --background, --night and --png require --all DIR")
        icons = {ROOT / "App/iOS" / f"{name}.icon": spec for name, spec in SHIPPED.items()}

    # Draw each garment once, regardless of how many backgrounds use it.
    with tempfile.TemporaryDirectory() as folder:
        garments = sorted(
            {(shape, FABRICS[fabric], motif) for shape, fabric, background in icons.values() for motif in motifs(background)}
        )
        subprocess.run(
            ["swift", "-O", str(ROOT / "scripts/app-icon-cotton.swift"), folder, *itertools.chain.from_iterable(garments)],
            check=True,
        )
        for path, (shape, fabric, background) in icons.items():
            files = [pathlib.Path(folder) / f"{shape}-{FABRICS[fabric]}-{motif}.png" for motif in motifs(background)]
            write(path, files, background, args.night or DEFAULT_NIGHT)
            if args.png:
                render(path, args.all)


if __name__ == "__main__":
    main()
