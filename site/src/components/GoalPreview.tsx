import { useState } from "react";
import { LayoutGroup, MotionConfig, motion } from "motion/react";
import type { Shot } from "../lib/shots";
import { Device } from "./Device";

export interface GoalPreviewTab {
  id: string;
  label: string;
  shot: Shot;
}

const SPRING = { type: "spring", stiffness: 380, damping: 32, mass: 0.85 } as const;

export default function GoalPreview({ tabs }: { tabs: GoalPreviewTab[] }) {
  const [active, setActive] = useState(0);
  const current = tabs[active] ?? tabs[0];

  return (
    <MotionConfig reducedMotion="user">
      <LayoutGroup id="goal-preview">
        <div className="goals-detail-head" role="tablist" aria-label="Goal detail preview">
          {tabs.map((t, i) => {
            const selected = i === active;
            return (
              <button
                key={t.id}
                type="button"
                role="tab"
                aria-selected={selected}
                className="goals-detail-tab"
                onClick={() => setActive(i)}
              >
                {selected && <motion.span layoutId="goals-detail-pill" className="goals-detail-pill" transition={SPRING} />}
                <span>{t.label}</span>
              </button>
            );
          })}
        </div>
        <div className="goals-detail-stage">
          <motion.div
            key={current.id}
            initial={{ opacity: 0, y: 8 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.24, ease: [0.2, 0.8, 0.2, 1] }}
            className="goals-detail-phone"
          >
            <Device shot={current.shot} />
          </motion.div>
        </div>
      </LayoutGroup>
    </MotionConfig>
  );
}
