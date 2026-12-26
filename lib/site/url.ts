import type { Metadata } from "next";
import { DEFAULT_LOCALE, HREFLANG, LOCALES, type Locale } from "@/lib/i18n/config";
import { localizeHref, localizedPaths } from "@/lib/i18n/paths";

/* ----------------------------------------------------------------------------
   The public site's own address, from NEXT_PUBLIC_SITE_URL.

   Set on the host per deployment (Netlify URL today, the agency's domain at
   launch) and compiled into the build, so changing it needs a redeploy. Nothing
   here hard-codes a domain: with the variable unset or invalid, canonical links,
   the sitemap and the robots.txt sitemap line are simply left out rather than
   pointing at a guessed host. Every language has its own address, and each page
   names the others.
---------------------------------------------------------------------------- */

/** "https://example.am", or null when NEXT_PUBLIC_SITE_URL is unset or not an http(s) URL. */
export function siteOrigin(): string | null {
  const raw = process.env.NEXT_PUBLIC_SITE_URL?.trim();
  if (!raw) return null;
  try {
    const url = new URL(raw);
    return url.protocol === "https:" || url.protocol === "http:" ? url.origin : null;
  } catch {
    return null;
  }
}

/** Absolute URL of a site path, or null without a configured origin. */
export const absoluteUrl = (path: string) => {
  const origin = siteOrigin();
  return origin ? `${origin}${path.startsWith("/") ? path : `/${path}`}` : null;
};

/** The page's own address in this language and its address in every other one (hreflang), only when the
 *  origin is known. `path` is the unprefixed site path, without a query string. */
export function canonical(path: string, locale: Locale): Pick<Metadata, "alternates"> {
  if (!siteOrigin()) return {};
  return { alternates: { canonical: localizeHref(locale, path), languages: languageAlternates(path) } };
}

/** hreflang → absolute address; the Armenian page is the default for any other language. */
export function languageAlternates(path: string): Record<string, string> {
  const paths = localizedPaths(path);
  return {
    ...Object.fromEntries(LOCALES.map((l) => [HREFLANG[l], absoluteUrl(paths[l])!])),
    "x-default": absoluteUrl(paths[DEFAULT_LOCALE])!,
  };
}
