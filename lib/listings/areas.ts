import { YEREVAN_DISTRICT_IDS, districtIdOf, type DistrictId } from "./places";
import { categoryOf } from "./taxonomy";
import type { Listing, PropertyTypeCode } from "./types";

/* ----------------------------------------------------------------------------
   District pages: /yerevan/arabkir, /yerevan/arabkir/apartments.

   People search for a place and a type ("apartments in Arabkir"), so each
   district has an address of its own. A page is offered to search engines only
   when it has enough on it; a nearly empty one still opens for a visitor but is
   left out of the sitemap and marked noindex. Client-safe and pure.
---------------------------------------------------------------------------- */

export const AREA_TYPES = ["apartments", "houses"] as const;
export type AreaType = (typeof AREA_TYPES)[number];

/** Fewest listings for a page to be offered to search engines. */
const MIN_DISTRICT = 1;
const MIN_TYPE = 3;

export type DistrictCounts = Partial<Record<DistrictId, { total: number } & Record<AreaType, number>>>;

export const isDistrictId = (v: string): v is DistrictId => (YEREVAN_DISTRICT_IDS as readonly string[]).includes(v);
export const isAreaType = (v: string): v is AreaType => (AREA_TYPES as readonly string[]).includes(v);

/** The district's own page, or the filtered index for a place that is not one of the twelve districts. */
export const districtHref = (id: string, type?: AreaType) =>
  isDistrictId(id) ? `/yerevan/${id}${type ? `/${type}` : ""}` : `/properties?district=${encodeURIComponent(id)}`;

export function countByDistrict(rows: { district: string | null; property_type: string | null }[]): DistrictCounts {
  const counts: DistrictCounts = {};
  for (const row of rows) {
    const id = districtIdOf(row.district);
    if (!id) continue;
    const entry = (counts[id] ??= { total: 0, apartments: 0, houses: 0 });
    entry.total += 1;
    const category = categoryOf(row.property_type as PropertyTypeCode);
    if (category === "apartments" || category === "houses") entry[category] += 1;
  }
  return counts;
}

export function isIndexable(counts: DistrictCounts, district: DistrictId, type?: AreaType): boolean {
  const entry = counts[district];
  if (!entry) return false;
  return type ? entry[type] >= MIN_TYPE : entry.total >= MIN_DISTRICT;
}

/** Every district page worth listing in the sitemap. */
export const indexableAreaPaths = (counts: DistrictCounts): string[] =>
  YEREVAN_DISTRICT_IDS.flatMap((d) => [
    ...(isIndexable(counts, d) ? [districtHref(d)] : []),
    ...AREA_TYPES.filter((t) => isIndexable(counts, d, t)).map((t) => districtHref(d, t)),
  ]);

/** Lowest and highest sale price in dollars; null unless at least two sales with different prices are known. */
export function salePriceRange(listings: Pick<Listing, "transactionIntent" | "priceUsd" | "price" | "currency">[]) {
  const prices = listings
    .filter((l) => l.transactionIntent === "buy")
    .flatMap((l) => (l.currency === "USD" ? [l.price] : l.priceUsd ? [l.priceUsd] : []));
  const min = Math.min(...prices), max = Math.max(...prices);
  return prices.length >= 2 && min < max ? { min, max } : null;
}
