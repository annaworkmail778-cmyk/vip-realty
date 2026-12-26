import { DEFAULT_LOCALE, LOCALES, isLocale, type Locale } from "./config";

/* ----------------------------------------------------------------------------
   Locale-prefixed addresses.

     Armenian  /            /properties        /yerevan/arabkir
     Russian   /ru          /ru/properties     /ru/yerevan/arabkir
     English   /en          /en/properties     /en/yerevan/arabkir

   Armenian keeps the unprefixed address, so every link shared before the
   prefixes existed still opens. There is one set of routes: proxy.ts removes the
   prefix and passes the locale on in a request header. Client-safe and pure.
---------------------------------------------------------------------------- */

/** Set by proxy.ts on every public page request, never trusted from the visitor. */
export const LOCALE_HEADER = "x-vr-locale";
export const PATH_HEADER = "x-vr-path";
/** "1" when the language comes from the address rather than from the cookie or the default. */
export const PREFIXED_HEADER = "x-vr-prefixed";

/** "/ru/properties" → { locale: "ru", path: "/properties" }; an unprefixed path has no locale. */
export function splitLocale(pathname: string): { locale: Locale | null; path: string } {
  // Leading slashes are collapsed: "//host" would otherwise be read as another site's address.
  const clean = pathname.replace(/^\/+/, "/");
  const [, first = "", ...rest] = clean.split("/");
  if (!isLocale(first)) return { locale: null, path: clean };
  return { locale: first, path: `/${rest.join("/")}`.replace(/^\/+/, "/") };
}

/** The address of a site path in a language. External, hash-only, admin and API addresses are left alone. */
export function localizeHref(locale: Locale, href: string): string {
  if (locale === DEFAULT_LOCALE || !href.startsWith("/") || href.startsWith("//")) return href;
  if (/^\/(admin|api)(\/|$|\?)/.test(href)) return href;
  if (splitLocale(href.split(/[?#]/)[0]).locale) return href;
  return `/${locale}${/^\/($|[?#])/.test(href) ? href.slice(1) : href}`;
}

/** Every language's address of a path. */
export const localizedPaths = (path: string) =>
  Object.fromEntries(LOCALES.map((l) => [l, localizeHref(l, path)])) as Record<Locale, string>;
