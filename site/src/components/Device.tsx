import type { CSSProperties } from "react";
import type { Shot } from "../lib/shots";

interface Props {
  shot: Shot;
  className?: string;
  style?: CSSProperties;
}

/** A framed device with every Outfit and mode of one screen inside it; CSS shows the one <html> is wearing. */
export function Device({ shot, className = "", style }: Props) {
  return (
    <span className={`device device-${shot.device} ${className}`} style={style}>
      {shot.variants.map((v) => (
        <img
          key={v.src}
          className={v.outfit ? "v" : "v v-static"}
          data-o={v.outfit ?? undefined}
          data-m={v.mode ?? undefined}
          src={v.src}
          alt={shot.alt}
          width={v.width}
          height={v.height}
          loading="lazy"
          decoding="async"
          draggable={false}
        />
      ))}
    </span>
  );
}
