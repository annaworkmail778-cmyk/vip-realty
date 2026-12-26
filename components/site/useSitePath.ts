"use client";

import { usePathname } from "next/navigation";
import { splitLocale } from "@/lib/i18n/paths";

/** The current path without its language prefix, the same on the server and in the browser. */
export const useSitePath = () => splitLocale(usePathname()).path;
