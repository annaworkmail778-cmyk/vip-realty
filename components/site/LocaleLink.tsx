"use client";

import Link from "next/link";
import type { ComponentProps } from "react";
import { useLocale } from "@/components/site/LocaleProvider";
import { localizeHref } from "@/lib/i18n/paths";

/** next/link for the public site: a plain site path ("/properties") opens in the page's language. */
export default function LocaleLink({ href, ...props }: Omit<ComponentProps<typeof Link>, "href"> & { href: string }) {
  const { locale } = useLocale();
  return <Link href={localizeHref(locale, href)} {...props} />;
}
