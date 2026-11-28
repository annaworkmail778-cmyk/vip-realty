"use client";

import { useRef, useState } from "react";
import { useDict } from "@/components/site/LocaleProvider";

/* ----------------------------------------------------------------------------
   "Message on Viber". viber:// links do nothing at all when Viber is not
   installed (most desktops), so after a short wait, if the page is still in
   front, the number is shown with a copy button and the Viber download link.
   Phones get the encoded "+" form, desktop Viber the plain one.
---------------------------------------------------------------------------- */

export function ViberLink({ digits, className, children }: { digits: string; className: string; children: React.ReactNode }) {
  const dict = useDict();
  const [fallback, setFallback] = useState(false);
  const [copied, setCopied] = useState(false);
  const timer = useRef<number | null>(null);
  const number = `+${digits}`;

  const open = (e: React.MouseEvent<HTMLAnchorElement>) => {
    e.preventDefault();
    const mobile = /Android|iPhone|iPad|iPod/i.test(navigator.userAgent);
    const url = mobile ? `viber://chat?number=${encodeURIComponent(number)}` : `viber://chat?number=${number}`;
    const left = () => { if (timer.current) window.clearTimeout(timer.current); };
    window.addEventListener("blur", left, { once: true });
    document.addEventListener("visibilitychange", left, { once: true });
    timer.current = window.setTimeout(() => { if (document.visibilityState === "visible") setFallback(true); }, 1600);
    window.location.href = url;
  };

  return (
    <div className="flex flex-col">
      <a href={`viber://chat?number=${encodeURIComponent(number)}`} onClick={open} className={className}>
        {children}
      </a>
      {fallback && (
        <div role="status" className="label mt-2 flex flex-wrap items-center gap-x-3 gap-y-1.5 opacity-80">
          <span>{dict.contact.viberMissing}</span>
          <span className="whitespace-nowrap font-medium">{number}</span>
          <button type="button" className="link-underline"
                  onClick={() => { void navigator.clipboard?.writeText(number).then(() => setCopied(true)); }}>
            {copied ? dict.contact.viberCopied : dict.contact.viberCopy}
          </button>
          <a href="https://www.viber.com/download/" target="_blank" rel="noreferrer" className="link-underline">
            {dict.contact.viberDownload}
          </a>
        </div>
      )}
    </div>
  );
}
