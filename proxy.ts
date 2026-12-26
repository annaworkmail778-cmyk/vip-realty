import { NextResponse, type NextRequest } from "next/server";
import { DEFAULT_LOCALE, LOCALE_COOKIE, isLocale } from "@/lib/i18n/config";
import { LOCALE_HEADER, PATH_HEADER, PREFIXED_HEADER, localizeHref, splitLocale } from "@/lib/i18n/paths";

/* ----------------------------------------------------------------------------
   Language in the address (lib/i18n/paths.ts).

   /ru/… and /en/… are served by the same routes as the unprefixed pages: the
   prefix is removed and the locale travels in a request header. A visitor who
   chose Russian or English before is taken from an unprefixed link to the same
   page in that language. Search engines send no cookie, so for them each address
   always has exactly one language. Admin, API and files never pass through here.
---------------------------------------------------------------------------- */

export function proxy(request: NextRequest) {
  const { pathname, search } = request.nextUrl;
  const { locale: prefix, path } = splitLocale(pathname);

  // Armenian has no prefix: one address per page.
  if (prefix === DEFAULT_LOCALE) return NextResponse.redirect(new URL(path + search, request.url), 308);

  const cookie = request.cookies.get(LOCALE_COOKIE)?.value;
  const chosen = isLocale(cookie) ? cookie : null;
  // Only when a page is opened, not when the router fetches a part of the page already on screen.
  const opening = request.method === "GET" && (request.headers.get("sec-fetch-dest") ?? "document") === "document";

  if (!prefix && chosen && chosen !== DEFAULT_LOCALE && opening) {
    const response = NextResponse.redirect(new URL(localizeHref(chosen, path) + search, request.url), 307);
    response.headers.set("cache-control", "private, no-store");
    return response;
  }

  const headers = new Headers(request.headers);
  headers.set(LOCALE_HEADER, prefix ?? DEFAULT_LOCALE);
  headers.set(PATH_HEADER, path + search);
  headers.set(PREFIXED_HEADER, prefix ? "1" : "0");

  return prefix
    ? NextResponse.rewrite(new URL(path + search, request.url), { request: { headers } })
    : NextResponse.next({ request: { headers } });
}

export const config = {
  // Pages only: no admin, API, framework or Netlify paths, and nothing with a file extension.
  matcher: ["/((?!admin(?:/|$)|api(?:/|$)|_next/|\\.netlify/|.*\\.[a-zA-Z0-9]+$).*)"],
};
