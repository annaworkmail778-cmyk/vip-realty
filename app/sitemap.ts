import type { MetadataRoute } from "next";
import { LOCALES } from "@/lib/i18n/config";
import { localizeHref } from "@/lib/i18n/paths";
import { indexableAreaPaths } from "@/lib/listings/areas";
import { getDistrictCounts, listSitemapListings } from "@/lib/listings/queries";
import { absoluteUrl, languageAlternates, siteOrigin } from "@/lib/site/url";

/* The homepage, the index, the district pages and every published listing, each
   at its address in every language with links to the other two. Built per request
   (the listing queries opt into request-time rendering), so a listing published
   over WhatsApp is in the sitemap without a rebuild. Without NEXT_PUBLIC_SITE_URL
   there is no address to list pages under, and the sitemap is empty rather than
   pointing at a guessed host. If the database cannot be read, the two fixed pages
   are still listed. */
export default async function sitemap(): Promise<MetadataRoute.Sitemap> {
  if (!siteOrigin()) return [];

  type Entry = Omit<MetadataRoute.Sitemap[number], "url" | "alternates">;
  const page = (path: string, entry: Entry): MetadataRoute.Sitemap =>
    LOCALES.map((l) => ({
      url: absoluteUrl(localizeHref(l, path))!, alternates: { languages: languageAlternates(path) }, ...entry,
    }));

  const [listings, counts] = await Promise.all([listSitemapListings(), getDistrictCounts()]);

  return [
    ...page("/", { changeFrequency: "daily", priority: 1 }),
    ...page("/properties", { changeFrequency: "daily", priority: 0.9 }),
    ...(counts.ok ? indexableAreaPaths(counts.data).flatMap((p) => page(p, { changeFrequency: "daily", priority: 0.8 })) : []),
    ...(listings.ok
      ? listings.data.flatMap((l) => page(`/properties/${encodeURIComponent(l.slug)}`, {
          ...(l.updatedAt ? { lastModified: new Date(l.updatedAt) } : {}), changeFrequency: "weekly", priority: 0.7,
        }))
      : []),
  ];
}
