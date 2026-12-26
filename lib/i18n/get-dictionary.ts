import "server-only";
import { cookies, headers } from "next/headers";
import { DEFAULT_LOCALE, LOCALE_COOKIE, isLocale, type Locale } from "./config";
import { LOCALE_HEADER, PATH_HEADER, PREFIXED_HEADER } from "./paths";
import type { Dictionary } from "./types";
import { createFormat, type Format } from "@/lib/listings/format";
import { hy } from "./dictionaries/hy";
import { ru } from "./dictionaries/ru";
import { en } from "./dictionaries/en";

/* ----------------------------------------------------------------------------
   Server-side locale resolution.

   A public page's language comes from its address: proxy.ts passes it on in a
   request header. The admin, which has no language in its address, reads the
   cookie. Either is known before the first byte of HTML is produced, so the page is
   already in the right language when it reaches the browser: no client-side
   detection, no effect, no re-render, and therefore no flash and no hydration
   mismatch. `chosen` is false when the visitor has never picked a language,
   which is what the first-visit gate keys on.
---------------------------------------------------------------------------- */

const DICTIONARIES: Record<Locale, Dictionary> = { hy, ru, en };

export async function getLocale(): Promise<{ locale: Locale; chosen: boolean }> {
  const [jar, head] = await Promise.all([cookies(), headers()]);
  const cookie = jar.get(LOCALE_COOKIE)?.value;
  const fromAddress = head.get(LOCALE_HEADER);
  const chosen = isLocale(cookie) || head.get(PREFIXED_HEADER) === "1";
  if (isLocale(fromAddress)) return { locale: fromAddress, chosen };
  return { locale: isLocale(cookie) ? cookie : DEFAULT_LOCALE, chosen };
}

/** The public page's path without its language prefix, or null outside the public site. */
export async function getSitePath(): Promise<string | null> {
  return (await headers()).get(PATH_HEADER);
}

export function getDictionaryFor(locale: Locale): Dictionary {
  return DICTIONARIES[locale];
}

/** The active locale, its dictionary, and the formatter bound to both. Server
 *  components take `fmt` from here; client components use `useFormat()`. */
export async function getDictionary(): Promise<{
  locale: Locale;
  chosen: boolean;
  dict: Dictionary;
  fmt: Format;
}> {
  const { locale, chosen } = await getLocale();
  const dict = DICTIONARIES[locale];
  return { locale, chosen, dict, fmt: createFormat(locale, dict) };
}
