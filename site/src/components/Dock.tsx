import { useEffect, useLayoutEffect, useRef, useState } from "react";
import {
  AnimatePresence,
  LayoutGroup,
  MotionConfig,
  motion,
  useMotionValue,
  useSpring,
  useTransform,
  type MotionValue,
} from "motion/react";
import type { Mode, OutfitId } from "../data/outfits";
import { getTheme, onTheme, setTheme, type Theme } from "../lib/theme";

interface DockOutfit {
  id: OutfitId;
  name: string;
  fabric: string;
  suit: string;
}

const SPRING = { type: "spring", stiffness: 400, damping: 34, mass: 0.85 } as const;
const SCROLL_COLLAPSE_Y = 48;
const useIsoLayoutEffect = typeof window === "undefined" ? useEffect : useLayoutEffect;

function centre(el: Element) {
  const box = el.getBoundingClientRect();
  return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
}

/** Moves a radio group's focus and choice with the arrow keys. */
function arrowTo<T>(e: React.KeyboardEvent, items: readonly T[], current: T, choose: (item: T, el: Element) => void) {
  const step = e.key === "ArrowRight" || e.key === "ArrowDown" ? 1 : e.key === "ArrowLeft" || e.key === "ArrowUp" ? -1 : 0;
  if (!step) return;
  e.preventDefault();
  const next = items[(items.indexOf(current) + step + items.length) % items.length];
  const group = e.currentTarget.parentElement;
  const el = group?.children[items.indexOf(next)] as HTMLElement | undefined;
  el?.focus();
  if (el) choose(next, el);
}

function OutfitButton({
  outfit,
  active,
  live,
  collapsed,
  pointerX,
  onPress,
  onKeyDown,
}: {
  outfit: DockOutfit;
  active: boolean;
  live: boolean;
  collapsed: boolean;
  pointerX: MotionValue<number>;
  onPress: (el: Element) => void;
  onKeyDown: (e: React.KeyboardEvent) => void;
}) {
  const ref = useRef<HTMLButtonElement>(null);
  // Subtle Dock magnification when expanded; off when collapsed into the corner pill.
  const distance = useTransform(pointerX, (x) => {
    if (collapsed) return Infinity;
    const box = ref.current?.getBoundingClientRect();
    return box ? Math.abs(x - (box.left + box.width / 2)) : Infinity;
  });
  const scale = useSpring(useTransform(distance, [0, 44, 100], [1.14, 1.05, 1], { clamp: true }), {
    stiffness: 360,
    damping: 26,
    mass: 0.55,
  });

  return (
    <motion.button
      ref={ref}
      layout="position"
      initial={{ opacity: 0, scale: 0.72 }}
      animate={{ opacity: 1, scale: 1 }}
      exit={{ opacity: 0, scale: 0.72 }}
      transition={SPRING}
      type="button"
      role={collapsed ? undefined : "radio"}
      aria-checked={collapsed ? undefined : live ? active : undefined}
      aria-expanded={collapsed ? false : undefined}
      aria-label={collapsed ? `Change Outfit (currently ${outfit.name})` : `${outfit.name} (${outfit.fabric})`}
      title={collapsed ? `Outfit: ${outfit.name} — click to switch` : `${outfit.name} · ${outfit.fabric}`}
      tabIndex={!live || active || collapsed ? 0 : -1}
      data-o={outfit.id}
      className={`dock-outfit pal-${outfit.id}${collapsed ? " is-trigger" : ""}`}
      onClick={(e) => onPress(e.currentTarget)}
      onKeyDown={onKeyDown}
    >
      {live && active && !collapsed && <motion.span layoutId="dock-ring" className="dock-ring" transition={SPRING} />}
      <motion.img src={outfit.suit} alt="" width={30} height={30} draggable={false} style={{ scale }} />
    </motion.button>
  );
}

export default function Dock({ outfits }: { outfits: DockOutfit[] }) {
  // Null until hydrated: the server can't know the saved Outfit, so CSS draws the selection until React takes over.
  const [theme, setLocal] = useState<Theme | null>(null);
  const [toast, setToast] = useState<string | null>(null);
  const [scrolled, setScrolled] = useState(false);
  const [manualExpand, setManualExpand] = useState(false);
  const expandedAtY = useRef(0);
  const dockRef = useRef<HTMLDivElement>(null);
  const pointerX = useMotionValue(Infinity);

  useIsoLayoutEffect(() => {
    setLocal(getTheme());
    return onTheme(setLocal);
  }, []);

  useEffect(() => {
    const onScroll = () => {
      const y = window.scrollY;
      if (y <= SCROLL_COLLAPSE_Y) {
        setScrolled(false);
        setManualExpand(false);
      } else {
        setScrolled(true);
        setManualExpand((open) => (open && Math.abs(y - expandedAtY.current) > 36 ? false : open));
      }
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  useEffect(() => {
    if (!manualExpand) return;
    const onPointerDown = (e: PointerEvent) => {
      if (dockRef.current && !dockRef.current.contains(e.target as Node)) {
        setManualExpand(false);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") setManualExpand(false);
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [manualExpand]);

  useEffect(() => {
    if (!toast) return;
    const timer = setTimeout(() => setToast(null), 1500);
    return () => clearTimeout(timer);
  }, [toast]);

  const live = theme !== null;
  const activeOutfitId: OutfitId = theme?.outfit ?? outfits[0].id;
  const collapsed = live && scrolled && !manualExpand;
  const ids = outfits.map((o) => o.id);
  const modes: readonly Mode[] = ["day", "night"];
  const visibleOutfits = collapsed ? outfits.filter((o) => o.id === activeOutfitId) : outfits;

  const chooseOutfit = (id: OutfitId, el: Element) => {
    const o = outfits.find((x) => x.id === id);
    if (o) setToast(`${o.name} · ${o.fabric}`);
    void setTheme({ outfit: id }, centre(el));
  };
  const chooseMode = (mode: Mode, el: Element) => {
    setToast(mode === "day" ? "Day" : "Night");
    void setTheme({ mode }, centre(el));
  };
  const expandDock = () => {
    expandedAtY.current = window.scrollY;
    pointerX.set(Infinity);
    setManualExpand(true);
  };

  return (
    <MotionConfig reducedMotion="user">
      <LayoutGroup id="dock">
        <div className={`dock-wrap${live ? " is-live" : ""}${collapsed ? " is-collapsed" : ""}`}>
          <AnimatePresence>
            {toast && (
              <motion.div
                key={toast}
                layout
                className="dock-toast glass"
                role="status"
                initial={{ opacity: 0, y: 10, scale: 0.92 }}
                animate={{ opacity: 1, y: 0, scale: 1 }}
                exit={{ opacity: 0, y: 6, scale: 0.96 }}
                transition={SPRING}
              >
                {toast}
              </motion.div>
            )}
          </AnimatePresence>

          <motion.div
            ref={dockRef}
            layout
            transition={SPRING}
            className={`dock glass${collapsed ? " is-collapsed" : ""}`}
            onPointerMove={(e) => {
              if (!collapsed && e.pointerType === "mouse") pointerX.set(e.clientX);
            }}
            onPointerLeave={() => pointerX.set(Infinity)}
          >
            <motion.div
              layout
              transition={SPRING}
              className="dock-outfits"
              role={collapsed ? undefined : "radiogroup"}
              aria-label={collapsed ? undefined : "Outfit"}
            >
              <AnimatePresence initial={false} mode="popLayout">
                {visibleOutfits.map((o) => (
                  <OutfitButton
                    key={o.id}
                    outfit={o}
                    live={live}
                    collapsed={collapsed}
                    active={activeOutfitId === o.id}
                    pointerX={pointerX}
                    onPress={(el) => (collapsed ? expandDock() : chooseOutfit(o.id, el))}
                    onKeyDown={(e) => {
                      if (collapsed) return;
                      if (theme) arrowTo(e, ids, theme.outfit, chooseOutfit);
                    }}
                  />
                ))}
              </AnimatePresence>
            </motion.div>

            <AnimatePresence initial={false} mode="popLayout">
              {!collapsed && (
                <motion.div
                  key="dock-name"
                  layout="position"
                  className="dock-name"
                  aria-hidden="true"
                  initial={{ opacity: 0, scale: 0.92 }}
                  animate={{ opacity: 1, scale: 1 }}
                  exit={{ opacity: 0, scale: 0.92 }}
                  transition={{ duration: 0.18 }}
                >
                  {outfits.map((o) => (
                    <span key={o.id} data-o={o.id}>
                      <b>{o.name}</b>
                      <small>{o.fabric}</small>
                    </span>
                  ))}
                </motion.div>
              )}
            </AnimatePresence>

            <motion.i layout="position" transition={SPRING} className="dock-sep" aria-hidden="true" />

            <motion.div layout="position" transition={SPRING} className="dock-mode" role="radiogroup" aria-label="Day or Night">
              {modes.map((m) => {
                const active = theme?.mode === m;
                return (
                  <button
                    key={m}
                    type="button"
                    role="radio"
                    aria-checked={live ? active : undefined}
                    aria-label={m === "day" ? "Day" : "Night"}
                    title={m === "day" ? "Day" : "Night"}
                    tabIndex={!live || active ? 0 : -1}
                    data-m={m}
                    className="dock-mode-btn"
                    onClick={(e) => chooseMode(m, e.currentTarget)}
                    onKeyDown={(e) => theme && arrowTo(e, modes, theme.mode, chooseMode)}
                  >
                    {live && active && <motion.span layoutId="dock-thumb" className="dock-thumb" transition={SPRING} />}
                    {m === "day" ? (
                      <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
                        <circle cx="12" cy="12" r="4.2" />
                        <path d="M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4" />
                      </svg>
                    ) : (
                      <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                        <path d="M20.5 14.2A8.6 8.6 0 1 1 9.8 3.5a6.8 6.8 0 0 0 10.7 10.7Z" />
                      </svg>
                    )}
                  </button>
                );
              })}
            </motion.div>
          </motion.div>
        </div>
      </LayoutGroup>
    </MotionConfig>
  );
}
