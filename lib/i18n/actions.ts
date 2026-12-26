"use server";

import { cookies, headers } from "next/headers";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { LOCALE_COOKIE, LOCALE_COOKIE_MAX_AGE, isLocale } from "./config";
import { PATH_HEADER, localizeHref, splitLocale } from "./paths";

/* ----------------------------------------------------------------------------
   Sets the language and re-renders the site in it.

   A Server Action rather than a route handler, so `app/api/**` stays untouched.
   The cookie is deliberately NOT HttpOnly: the locale is not sensitive, and
   leaving it readable keeps client-side options open later. The server remains
   the source of truth for the first render either way.
---------------------------------------------------------------------------- */
export async function setLocale(formData: FormData): Promise<void> {
  const value = formData.get("locale");
  if (!isLocale(value)) return;

  (await cookies()).set(LOCALE_COOKIE, value, {
    path: "/",
    maxAge: LOCALE_COOKIE_MAX_AGE,
    sameSite: "lax",
    httpOnly: false,
    secure: process.env.NODE_ENV === "production",
  });

  // Re-render every route under the root layout in the new language.
  revalidatePath("/", "layout");

  // A public page continues at the same page's address in that language; the admin has one address.
  const path = (await headers()).get(PATH_HEADER);
  if (path) redirect(localizeHref(value, splitLocale(path).path));
}
