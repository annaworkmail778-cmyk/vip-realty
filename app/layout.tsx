import type { Metadata, Viewport } from "next";
import { preload } from "react-dom";
import "./fonts.css";
import "./globals.css";
import { SiteProfileProvider } from "@/components/site/SiteProfileProvider";
import { LocaleProvider } from "@/components/site/LocaleProvider";
import { media } from "@/lib/media";
import { getSiteProfile } from "@/lib/site/profile.server";
import { siteOrigin } from "@/lib/site/url";
import { getDictionary } from "@/lib/i18n/get-dictionary";
import { fill } from "@/lib/i18n/fill";
import { HTML_LANG, type Locale } from "@/lib/i18n/config";

/* Typography per locale.

   Latin and Cyrillic keep the brand pair, Cormorant Garamond and Jost. Neither
   has Armenian glyphs, so Armenian uses the Noto Armenian pair, which also covers
   Latin and renders a mixed Armenian/Latin listing title in one face.

   The files live in /public/fonts and are declared in fonts.css, so a build does
   not depend on Google Fonts. globals.css spells the stacks out by family name.
   Each family is subset with unicode-range, so a file is fetched only when a
   glyph needs it; the two faces the page opens with are preloaded per locale. */
const PRELOAD_FONTS: Record<Locale, string[]> = {
  hy: ["/fonts/noto-serif-armenian-armenian.32b78b6e.woff2", "/fonts/noto-sans-armenian-armenian.a646b88d.woff2"],
  ru: ["/fonts/cormorant-garamond-cyrillic.83d207b9.woff2", "/fonts/jost-cyrillic.3a360a07.woff2"],
  en: ["/fonts/cormorant-garamond-latin.5a7f94a1.woff2", "/fonts/jost-latin.180347d9.woff2"],
};

/* Title, template and Open Graph follow the configured agency (lib/site/profile.server.ts). */
export async function generateMetadata(): Promise<Metadata> {
  const [profile, { dict }] = await Promise.all([getSiteProfile(), getDictionary()]);
  const siteUrl = siteOrigin();
  const title = `${profile.brandName} — ${dict.page.siteTitle}`;
  /* Both inflected forms: Armenian uses the genitive here, Russian and English
     the locative, and each dictionary picks whichever its sentence needs. */
  const place = { cityIn: dict.brand.cityIn, cityOf: dict.brand.cityOf };
  return {
    ...(siteUrl ? { metadataBase: new URL(siteUrl) } : {}),
    title: {
      default: title,
      template: `%s — ${profile.brandName}`,
    },
    description: fill(dict.page.siteDescription, place),
    openGraph: {
      title,
      description: fill(dict.page.ogDescription, place),
      images: [{ url: media.brand.og, width: 1200, height: 630, alt: profile.brandName }],
      type: "website",
    },
  };
}

export const viewport: Viewport = {
  themeColor: "#14110f",
  colorScheme: "dark",
};

/* Document shell only. The public site's navigation and footer live in
   app/(site)/layout.tsx so /admin can render without them. */
export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const [profile, { locale, dict }] = await Promise.all([getSiteProfile(), getDictionary()]);
  // The locale is resolved from the address on the server, so the first byte of
  // HTML is already in the right language and carries the right `lang`.
  for (const href of PRELOAD_FONTS[locale]) preload(href, { as: "font", type: "font/woff2", crossOrigin: "anonymous" });

  return (
    <html lang={HTML_LANG[locale]}>
      <body>
        <LocaleProvider locale={locale} dict={dict}>
          <SiteProfileProvider profile={profile}>{children}</SiteProfileProvider>
        </LocaleProvider>
      </body>
    </html>
  );
}
