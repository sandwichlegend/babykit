import type { Mode, OutfitId } from "../data/outfits";

export interface Theme {
  outfit: OutfitId;
  mode: Mode;
}

const EVENT = "bk:theme";
const root = () => document.documentElement;

export function getTheme(): Theme {
  const d = root().dataset;
  return { outfit: (d.outfit as OutfitId) || "standard", mode: (d.mode as Mode) || "day" };
}

export function onTheme(listener: (theme: Theme) => void): () => void {
  const handler = () => listener(getTheme());
  window.addEventListener(EVENT, handler);
  return () => window.removeEventListener(EVENT, handler);
}

/** Fetches the screenshots the next theme will show on screen, so the reveal never uncovers a blank device. */
function preload(next: Theme): Promise<unknown> {
  const mode = next.mode === "day" ? "light" : "dark";
  const margin = innerHeight;
  const pending: Promise<unknown>[] = [];
  document.querySelectorAll<HTMLElement>(".device").forEach((device) => {
    const box = device.getBoundingClientRect();
    if (box.bottom < -margin || box.top > innerHeight + margin) return;
    const img = device.querySelector<HTMLImageElement>(
      `.v[data-o="${next.outfit}"][data-m="${mode}"]`,
    );
    if (!img) return;
    const probe = new Image();
    probe.src = img.src;
    pending.push(probe.decode().catch(() => {}));
  });
  const cap = new Promise((resolve) => setTimeout(resolve, 450));
  return Promise.race([Promise.all(pending), cap]);
}

/**
 * Wears a new Outfit or mode: saves it, then washes it over the page as a circle growing from `origin`
 * (the control that was pressed) where the browser has view transitions and motion is allowed.
 */
export async function setTheme(change: Partial<Theme>, origin?: { x: number; y: number }) {
  const current = getTheme();
  const next = { ...current, ...change };
  if (next.outfit === current.outfit && next.mode === current.mode) return;

  try {
    localStorage.setItem("bk-outfit", next.outfit);
    localStorage.setItem("bk-mode", next.mode);
  } catch {
    // Private browsing: the choice still applies to this page.
  }

  const apply = () => {
    root().dataset.outfit = next.outfit;
    root().dataset.mode = next.mode;
    window.dispatchEvent(new Event(EVENT));
  };

  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (still || !document.startViewTransition) {
    apply();
    return;
  }

  await preload(next);
  const x = origin?.x ?? innerWidth / 2;
  const y = origin?.y ?? innerHeight;
  const radius = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
  // While the wash runs, the bar and Dock ride in the page snapshot instead of cross-fading on their own.
  root().classList.add("theme-vt");
  const transition = document.startViewTransition(apply);
  void transition.finished.finally(() => root().classList.remove("theme-vt"));
  transition.ready
    .then(() => {
      root().animate(
        { clipPath: [`circle(0px at ${x}px ${y}px)`, `circle(${radius}px at ${x}px ${y}px)`] },
        { duration: 720, easing: "cubic-bezier(0.22, 0.9, 0.24, 1)", pseudoElement: "::view-transition-new(root)" },
      );
    })
    .catch(() => {});
}
