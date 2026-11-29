"use client";

import { useEffect, useRef, useState } from "react";

/* ----------------------------------------------------------------------------
   A two-handle range slider. The top of the scale means "and more" (no upper
   limit) and the bottom "from zero" (no lower limit): both are reported as
   null. Changes are committed once the visitor pauses (the index re-queries the
   server on every commit). Two native range inputs, so it works with keyboard,
   touch and screen readers.
---------------------------------------------------------------------------- */

export function RangeSlider({
  label, min, max, step, value, onCommit, format, tone = "light", name,
}: {
  label: string;
  min: number;
  max: number;
  step: number;
  value: [number | null, number | null];
  onCommit: (next: [number | null, number | null]) => void;
  /** Formats one handle; `open` is true for the "and more" end. */
  format: (n: number, open: boolean) => string;
  tone?: "light" | "dark";
  name: string;
}) {
  const clamp = (n: number) => Math.min(max, Math.max(min, Math.round(n / step) * step));
  const [lo, setLo] = useState(value[0] === null ? min : clamp(value[0]));
  const [hi, setHi] = useState(value[1] === null ? max : clamp(value[1]));
  const first = useRef(true);
  const commit = useRef(onCommit);
  useEffect(() => { commit.current = onCommit; });

  useEffect(() => {
    if (first.current) { first.current = false; return; }
    const t = window.setTimeout(() => commit.current([lo <= min ? null : lo, hi >= max ? null : hi]), 450);
    return () => window.clearTimeout(t);
  }, [lo, hi, min, max]);

  const pct = (n: number) => ((n - min) / (max - min)) * 100;
  const dark = tone === "dark";
  const text = lo <= min && hi >= max ? null : `${format(lo, false)} – ${format(hi, hi >= max)}`;

  return (
    <div className={`px-4 py-3.5 ${dark ? "bg-ink/40" : "bg-ivory"}`}>
      <div className="flex items-baseline justify-between gap-3">
        <span className={`label ${dark ? "text-ivory/50" : "text-espresso/50"}`}>{label}</span>
        <span className={`text-[0.82rem] ${dark ? "text-ivory/85" : "text-ink"}`}>
          {text ?? <span className="opacity-50">{format(min, false)} – {format(max, true)}</span>}
        </span>
      </div>
      <div className="vr-range relative mt-3 h-5">
        <div className={`absolute inset-x-0 top-1/2 h-[2px] -translate-y-1/2 rounded ${dark ? "bg-ivory/15" : "bg-espresso/12"}`} />
        <div className="absolute top-1/2 h-[2px] -translate-y-1/2 rounded bg-gold"
             style={{ left: `${pct(lo)}%`, right: `${100 - pct(hi)}%` }} />
        <input type="range" aria-label={`${label} — min`} name={`${name}-min`} min={min} max={max} step={step} value={lo}
               onChange={(e) => setLo(Math.min(Number(e.target.value), hi - step))} />
        <input type="range" aria-label={`${label} — max`} name={`${name}-max`} min={min} max={max} step={step} value={hi}
               onChange={(e) => setHi(Math.max(Number(e.target.value), lo + step))} />
      </div>
    </div>
  );
}
