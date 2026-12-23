import { useState } from "react";
import { LayoutGroup, MotionConfig, motion } from "motion/react";
import type { Shot } from "../lib/shots";
import { Device } from "./Device";

export interface TrackTab {
  id: string;
  label: string;
  heading: string;
  body: string;
  bullets: string[];
  shot: Shot;
}

const GLIDE = { type: "spring", stiffness: 230, damping: 27, mass: 0.95 } as const;

/**
 * The five Track Everything screens as one glass window: a sidebar of tabs, a stage, and an inspector.
 * Each tab keeps a miniature of its screen; choosing one flies that same phone onto the stage while the
 * last one flies back to its slot (shared layout).
 */
export default function Track({ tabs, label }: { tabs: TrackTab[]; label: string }) {
  const [active, setActiveIndex] = useState(0);
  const [moved, setMoved] = useState(false);
  const tab = tabs[active];
  const setActive = (i: number) => {
    setMoved(true);
    setActiveIndex(i);
  };

  const onKey = (e: React.KeyboardEvent<HTMLButtonElement>) => {
    const step =
      e.key === "ArrowDown" || e.key === "ArrowRight" ? 1 : e.key === "ArrowUp" || e.key === "ArrowLeft" ? -1 : 0;
    const next =
      e.key === "Home" ? 0 : e.key === "End" ? tabs.length - 1 : step ? (active + step + tabs.length) % tabs.length : -1;
    if (next < 0) return;
    e.preventDefault();
    setActive(next);
    (e.currentTarget.parentElement?.children[next] as HTMLElement | undefined)?.focus();
  };

  return (
    <MotionConfig reducedMotion="user">
      <LayoutGroup id="track">
        <div className="track glass">
          <div className="track-tabs" role="tablist" aria-label={label}>
            {tabs.map((t, i) => (
              <button
                key={t.id}
                type="button"
                role="tab"
                id={`track-tab-${t.id}`}
                aria-selected={i === active}
                aria-controls={`track-panel-${t.id}`}
                tabIndex={i === active ? 0 : -1}
                className="track-tab"
                onClick={() => setActive(i)}
                onKeyDown={onKey}
              >
                {i === active && <motion.span layoutId="track-pill" className="track-pill" transition={GLIDE} />}
                <span className="track-num" aria-hidden="true">
                  {String(i + 1).padStart(2, "0")}
                </span>
                <span className="track-label">{t.label}</span>
                <span className="track-slot" aria-hidden="true">
                  {i !== active && (
                    <motion.span layoutId={`track-phone-${t.id}`} className="track-thumb" transition={GLIDE}>
                      <Device shot={t.shot} />
                    </motion.span>
                  )}
                </span>
              </button>
            ))}
          </div>

          <div className="track-stage">
            <i className="track-halo" aria-hidden="true" />
            <motion.div key={tab.id} layoutId={`track-phone-${tab.id}`} className="track-phone" transition={GLIDE}>
              <Device shot={tab.shot} />
            </motion.div>
          </div>

          <div className="track-copy">
            {tabs.map((t, i) => {
              const shown = i === active;
              // Every panel is in the page so the copy reads without JavaScript; the shown one remounts to replay its entrance.
              const enter = shown && moved;
              return (
                <div key={t.id} role="tabpanel" id={`track-panel-${t.id}`} aria-labelledby={`track-tab-${t.id}`} hidden={!shown}>
                  <motion.div
                    key={enter ? "shown" : "idle"}
                    initial={enter ? { opacity: 0, y: 16, filter: "blur(6px)" } : false}
                    animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                    transition={{ duration: 0.32, ease: [0.2, 0.8, 0.2, 1] }}
                  >
                    <h3>{t.heading}</h3>
                    <p>{t.body}</p>
                    <ul className="ticks">
                      {t.bullets.map((bullet, n) => (
                        <motion.li
                          key={bullet}
                          initial={enter ? { opacity: 0, x: -8 } : false}
                          animate={{ opacity: 1, x: 0 }}
                          transition={{ ...GLIDE, delay: 0.1 + n * 0.05 }}
                        >
                          {bullet}
                        </motion.li>
                      ))}
                    </ul>
                  </motion.div>
                </div>
              );
            })}
          </div>
        </div>
      </LayoutGroup>
    </MotionConfig>
  );
}
