"use client";

import type { ComponentProps } from "react";
import { setLocale } from "@/lib/i18n/actions";
import { LOCALE_COOKIE, LOCALE_COOKIE_MAX_AGE, isLocale } from "@/lib/i18n/config";
import { localizeHref, splitLocale } from "@/lib/i18n/paths";

/* ----------------------------------------------------------------------------
   The form behind the public site's language buttons (name="locale").

   It opens the same page's address in the chosen language as a full page load.
   All languages are served by one set of routes, so the router's in-browser
   cache could otherwise show a part of the page in the previous language. Before
   (and without) JavaScript the form posts to the Server Action instead.
---------------------------------------------------------------------------- */
export function LocaleForm(props: Omit<ComponentProps<"form">, "action" | "onSubmit">) {
  return (
    <form
      {...props}
      action={setLocale}
      onSubmit={(e) => {
        const button = (e.nativeEvent as SubmitEvent).submitter;
        const locale = button instanceof HTMLButtonElement ? button.value : null;
        if (!isLocale(locale)) return;
        e.preventDefault();
        const secure = window.location.protocol === "https:" ? "; secure" : "";
        document.cookie = `${LOCALE_COOKIE}=${locale}; path=/; max-age=${LOCALE_COOKIE_MAX_AGE}; samesite=lax${secure}`;
        window.location.assign(localizeHref(locale, splitLocale(window.location.pathname).path) + window.location.search);
      }}
    />
  );
}
