// Puts every rendered screen in its Apple device with MacStories' Apple Frames CLI (`frames`), then saves the
// WebP sources the site builds from. iPhone and iPad screens come from render.sh; Watch screens from watch/.
import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import sharp from "sharp";

const site = fileURLToPath(new URL("..", import.meta.url));
const shots = join(site, "../build/site-shots");
const watch = join(site, "src/assets/screenshots/watch");
const framed = join(site, "src/assets/screenshots/framed");

// Widths are twice the largest CSS size the site draws each device at.
const DEVICES = [
  { from: shots, prefix: "iphone-", frame: "iPhone 17 Portrait", color: "Black", width: 880 },
  { from: shots, prefix: "ipad-", frame: "iPad Pro 2018-2021 11 Landscape", width: 1600 },
  { from: watch, prefix: "watch-", frame: "Watch Series 11 46", color: "Aluminum Jet Black + Sport Band Black", width: 522 },
];

const run = promisify(execFile);

async function frameBatch({ from, frame, color, width }, files) {
  const out = mkdtempSync(join(tmpdir(), "site-frames-"));
  await run("frames", ["frame", "-d", frame, ...(color ? ["-c", color] : []), "-o", out, ...files.map((f) => join(from, f))]);
  for (const file of files) {
    const name = basename(file, ".png");
    await sharp(join(out, `${name}_framed.png`)).resize({ width }).webp({ quality: 94 }).toFile(join(framed, `${name}.webp`));
  }
  rmSync(out, { recursive: true });
}

mkdirSync(framed, { recursive: true });
await Promise.all(
  DEVICES.flatMap((device) => {
    const files = readdirSync(device.from).filter((f) => f.startsWith(device.prefix) && f.endsWith(".png"));
    if (!files.length) throw new Error(`No ${device.prefix}*.png in ${device.from}. Run scripts/render.sh first.`);
    const batches = Array.from({ length: Math.ceil(files.length / 20) }, (_, i) => files.slice(i * 20, (i + 1) * 20));
    return batches.map((batch) => frameBatch(device, batch));
  }),
);
