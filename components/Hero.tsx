"use client";

import { useRef } from "react";
import Link from "@/components/site/LocaleLink";
import { ButtonLink } from "@/components/ui/ArrowLink";
import { gsap, useGsap, useMediaQuery, useReducedMotion } from "@/lib/motion";
import { media } from "@/lib/media";
import { useDict } from "@/components/site/LocaleProvider";
import { useSiteProfile } from "@/components/site/SiteProfileProvider";
import { site } from "@/lib/site";

/* ----------------------------------------------------------------------------
   01 — Hero.
   A slow film through a penthouse toward Ararat (portrait crop on phones,
   poster only with reduced motion) under the full overlay: blessing,
   headline, copy and actions. A slow push-in, scroll
   parallax and (with a mouse) a gentle 3D tilt bring the still to life.
---------------------------------------------------------------------------- */

/* Quick entry points into the index; labels come from the navigation dictionary. */
const QUICK = [
  { key: "buy", href: "/properties?intent=buy" },
  { key: "rent", href: "/properties?intent=rent" },
  { key: "land", href: "/properties?intent=land" },
] as const;

/* Brand marks for the agency's social profiles (lib/site.ts); a profile without a URL is not shown. */
const SOCIAL_ICONS: Record<string, React.ReactNode> = {
  Instagram: (
    <svg viewBox="0 0 24 24" className="h-[1.15rem] w-[1.15rem]" fill="none" stroke="currentColor" strokeWidth="1.6" aria-hidden>
      <rect x="3" y="3" width="18" height="18" rx="5" />
      <circle cx="12" cy="12" r="4.2" />
      <circle cx="17.4" cy="6.6" r="1" fill="currentColor" stroke="none" />
    </svg>
  ),
  Facebook: (
    <svg viewBox="0 0 24 24" className="h-[1.15rem] w-[1.15rem]" fill="currentColor" aria-hidden>
      <path d="M13.5 21v-7.5h2.6l.4-3.1h-3V8.5c0-.9.3-1.5 1.6-1.5h1.6V4.2c-.3 0-1.2-.1-2.3-.1-2.3 0-3.9 1.4-3.9 4v2.3H8v3.1h2.5V21h3z" />
    </svg>
  ),
  TikTok: (
    <svg viewBox="0 0 24 24" className="h-[1.15rem] w-[1.15rem]" fill="currentColor" aria-hidden>
      <path d="M16.6 3c.3 2.3 1.6 3.8 3.9 4v2.6c-1.4.1-2.6-.3-3.9-1.1v5.9c0 3.7-3.1 6-6.4 5.5-2.9-.4-4.9-3-4.6-5.9.3-3 3-5.1 6-4.7v2.8c-1.4-.4-2.9.4-3.2 1.8-.3 1.5.8 2.9 2.3 3 1.6.1 2.8-1.1 2.8-2.7V3h3.1z" />
    </svg>
  ),
};

export function Hero() {
  const { brandName } = useSiteProfile();
  const dict = useDict();
  const root = useRef<HTMLElement>(null);
  const socials = site.social.flatMap((s) => (s.href ? [{ label: s.label, href: s.href }] : []));
  /* One film per device shape; the server renders the phone poster, the client swaps in what fits. */
  const wide = useMediaQuery("(min-width: 640px)");
  const still = useReducedMotion();
  const film = wide
    ? { src: media.hero.film.wide, poster: media.hero.film.wideposter }
    : { src: media.hero.film.portrait, poster: media.hero.film.portraitPoster };

  useGsap(() => {
    // fromTo rather than from: explicit end values keep the entrance correct
    // even if a previous context left inline styles on these nodes.
    const tl = gsap.timeline({ defaults: { ease: "power3.out" } });
    tl.fromTo("[data-hero='media']", { scale: 1.08 }, { scale: 1, duration: 2.6, ease: "power2.out" }, 0)
      .fromTo("[data-hero='label']", { opacity: 0, y: 14 }, { opacity: 1, y: 0, duration: 1 }, 0.35)
      .fromTo("[data-hero='blessing']", { opacity: 0, y: 10, letterSpacing: "0.3em" }, { opacity: 1, y: 0, letterSpacing: "0.08em", duration: 1.6 }, 0.3)
      .fromTo("[data-hero='line']", { yPercent: 112 }, { yPercent: 0, duration: 1.35, stagger: 0.09, ease: "expo.out" }, 0.45)
      .fromTo("[data-hero='copy']", { opacity: 0, y: 18 }, { opacity: 1, y: 0, duration: 1 }, 1.1)
      .fromTo("[data-hero='cta'] > *", { opacity: 0, y: 18 }, { opacity: 1, y: 0, duration: 0.9, stagger: 0.1 }, 1.25)
      .fromTo("[data-hero='quick'] > *", { opacity: 0, y: 10 }, { opacity: 1, y: 0, duration: 0.7, stagger: 0.07 }, 1.45)
      .fromTo("[data-hero='social'] > *", { opacity: 0, x: 12 }, { opacity: 1, x: 0, duration: 0.7, stagger: 0.08 }, 1.55)
      .fromTo("[data-hero='scroll']", { opacity: 0 }, { opacity: 1, duration: 1 }, 1.6);

    // Pointer tilt: the picture leans a few degrees toward the cursor (mouse only).
    const el = root.current;
    const media = el?.querySelector<HTMLElement>("[data-hero='tilt']");
    let off: (() => void) | undefined;
    if (el && media && window.matchMedia("(pointer: fine)").matches) {
      const rx = gsap.quickTo(media, "rotationX", { duration: 1.2, ease: "power3.out" });
      const ry = gsap.quickTo(media, "rotationY", { duration: 1.2, ease: "power3.out" });
      const onMove = (e: PointerEvent) => {
        const b = el.getBoundingClientRect();
        ry(((e.clientX - b.left) / b.width - 0.5) * 3);
        rx(-((e.clientY - b.top) / b.height - 0.5) * 2.2);
      };
      el.addEventListener("pointermove", onMove);
      off = () => el.removeEventListener("pointermove", onMove);
    }

    // Content drifts up and dims as the next section arrives.
    gsap.to("[data-hero='content']", {
      yPercent: -14,
      opacity: 0,
      ease: "none",
      scrollTrigger: { trigger: root.current, start: "top top", end: "bottom top", scrub: true },
    });
    gsap.to("[data-hero='media']", {
      yPercent: 12,
      ease: "none",
      scrollTrigger: { trigger: root.current, start: "top top", end: "bottom top", scrub: true },
    });
    return off;
  }, root);

  return (
    <section
      ref={root}
      data-nav-tone="dark"
      className="relative h-[100svh] min-h-[34rem] w-full overflow-hidden bg-black"
    >
      <div className="media-fill [perspective:1400px]" data-hero="media">
        <div data-hero="tilt" className="h-full w-full scale-[1.04] will-change-transform">
          {still ? (
            // eslint-disable-next-line @next/next/no-img-element -- pre-sized poster, served directly
            <img src={film.poster} alt="" fetchPriority="high" className="h-full w-full object-cover" />
          ) : (
            <video
              key={film.src}
              className="h-full w-full object-cover"
              poster={film.poster}
              autoPlay
              muted
              loop
              playsInline
              preload="auto"
              aria-hidden
              disablePictureInPicture
            >
              <source src={film.src} type="video/mp4" />
            </video>
          )}
        </div>
      </div>

      {/* Phone: full scrim for the text. Wider: only a soft fade at the bottom for the actions. */}
      <div className="absolute inset-0 scrim-full" aria-hidden />

      <div className="shell relative flex h-full flex-col pb-[clamp(2rem,6vh,4rem)]" data-hero="content">
        <p data-hero="label" className="label pt-[calc(var(--nav-h)+clamp(1.5rem,7vh,4rem))] text-ivory/70">
          <span className="text-champagne">{brandName.toUpperCase()}</span>
          <span className="mx-3 opacity-40">/</span>
          {dict.brand.tagline}
        </p>

        {/* The agency's blessing to every visitor, in the brand gold. */}
        <p data-hero="blessing" className="mt-auto font-display text-[clamp(1.15rem,2.4vw,1.6rem)] italic tracking-[0.08em] text-champagne">
          {dict.hero.blessing}
        </p>

        <h1 className="display-xl mt-3 text-ivory">
          {dict.hero.headline.map((line) => (
            <span key={line} className="-mb-[0.18em] block overflow-hidden pb-[0.18em]">
              <span data-hero="line" className="block">
                {line}
              </span>
            </span>
          ))}
        </h1>

        <div className="mt-8 flex flex-col gap-8 md:flex-row md:items-end md:justify-between">
          <p data-hero="copy" className="measure text-[1.02rem] font-light leading-relaxed text-ivory/75">
            {dict.hero.copy}
          </p>

          <div className="flex items-end justify-between gap-6 md:contents">
          <div className="flex flex-col gap-4 md:order-3 md:items-end">
            <div data-hero="cta" className="flex flex-wrap items-center gap-3 sm:gap-4">
              <ButtonLink href="/properties">{dict.hero.explore}</ButtonLink>
              <ButtonLink href="/#contact" variant="outline">{dict.contact.contactUs}</ButtonLink>
            </div>
            {/* One tap straight into what most visitors came for. */}
            <nav data-hero="quick" aria-label={dict.nav.search} className="flex flex-wrap gap-2">
              {QUICK.map((q) => (
                <Link
                  key={q.key}
                  href={q.href}
                  className="label rounded-full border border-ivory/25 bg-black/20 px-4 py-2 text-ivory/85 backdrop-blur-sm transition-colors duration-500 hover:border-champagne hover:text-champagne"
                >
                  {dict.nav[q.key]}
                </Link>
              ))}
            </nav>
          </div>

          {socials.length > 0 && (
            <nav data-hero="social" aria-label="Social" className="flex flex-col gap-3 md:order-2 md:mb-1 md:flex-row">
              {socials.map((s) => (
                <a
                  key={s.label}
                  href={s.href}
                  target="_blank"
                  rel="noreferrer"
                  aria-label={s.label}
                  title={s.label}
                  className="flex h-11 w-11 items-center justify-center rounded-full border border-ivory/25 bg-black/25 text-ivory/85 backdrop-blur-sm transition-colors duration-500 hover:border-champagne hover:text-champagne"
                >
                  {SOCIAL_ICONS[s.label] ?? s.label.slice(0, 2)}
                </a>
              ))}
            </nav>
          )}
          </div>
        </div>

        <div className="mt-8 flex items-center justify-between border-t border-ivory/12 pt-5" data-hero="scroll">
          <a href="#search" className="label group flex items-center gap-3 text-ivory/60 transition-colors hover:text-ivory">
            {dict.hero.scroll}
            <span className="inline-block animate-[bounce_2.8s_ease-in-out_infinite] text-champagne" aria-hidden>↓</span>
          </a>
          <p className="label hidden text-ivory/40 sm:block">{dict.brand.city}, {dict.brand.country}</p>
        </div>
      </div>
    </section>
  );
}
