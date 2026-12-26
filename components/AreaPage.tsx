import type { Metadata } from "next";
import { cache } from "react";
import Link from "@/components/site/LocaleLink";
import { PropertyCard } from "@/components/PropertyCard";
import { JsonLd } from "@/components/site/JsonLd";
import { ArrowLink } from "@/components/ui/ArrowLink";
import { fill } from "@/lib/i18n/fill";
import { getDictionary } from "@/lib/i18n/get-dictionary";
import { localizeHref } from "@/lib/i18n/paths";
import { AREA_TYPES, districtHref, isIndexable, salePriceRange, type AreaType } from "@/lib/listings/areas";
import { parseListingSearch } from "@/lib/listings/filters";
import { YEREVAN_DISTRICT_IDS, type DistrictId } from "@/lib/listings/places";
import { getDistrictCounts, searchListings } from "@/lib/listings/queries";
import { collectionJsonLd } from "@/lib/site/structured-data";
import { canonical, siteOrigin } from "@/lib/site/url";

/* ----------------------------------------------------------------------------
   One district's listings, optionally of one type (lib/listings/areas.ts).

   The same cards as the index, under a heading people actually search for, with
   links to the neighbouring districts. Counts and prices are of the listings
   shown, so nothing here has to be written or kept up to date by hand.
---------------------------------------------------------------------------- */

const load = cache(async (district: DistrictId, type?: AreaType) => {
  const [result, counts, { dict, fmt, locale }] = await Promise.all([
    searchListings(parseListingSearch({ district, type })),
    getDistrictCounts(),
    getDictionary(),
  ]);
  const listings = result.ok ? result.data : [];
  const t = dict.area;
  const title = fill(t[type ?? "all"], { districtIn: dict.districtsIn[district] });
  const range = salePriceRange(listings);
  const usd = (price: number) => fmt.price({ price: Math.round(price / 1000) * 1000, currency: "USD", period: null });
  const prices = range ? fill(t.prices, { from: usd(range.min), to: usd(range.max) }) : "";
  return {
    listings, ok: result.ok, counts: counts.ok ? counts.data : null, dict, fmt, locale, t, title, prices,
    description: fill(t.metaDescription, { title, count: fmt.count(listings.length, "listed"), prices }),
  };
});

export async function areaMetadata(district: DistrictId, type?: AreaType): Promise<Metadata> {
  const { t, title, description, locale, counts } = await load(district, type);
  return {
    title: fill(t.metaTitle, { title }),
    description,
    // An unreadable database is not an empty district: only a known shortage hides the page.
    ...(counts && !isIndexable(counts, district, type) ? { robots: { index: false, follow: true } } : {}),
    ...canonical(districtHref(district, type), locale),
  };
}

const chip = "label rounded-full border px-4 py-2 transition-colors duration-500";

export async function AreaPage({ district, type }: { district: DistrictId; type?: AreaType }) {
  const { listings, ok, counts, dict, fmt, locale, t, title, prices, description } = await load(district, type);
  const origin = siteOrigin();
  const at = (path: string) => `${origin}${localizeHref(locale, path)}`;
  const others = YEREVAN_DISTRICT_IDS.filter((d) => d !== district && counts?.[d]?.total);
  const types = AREA_TYPES.filter((x) => x === type || counts?.[district]?.[x]);

  return (
    <div className="bg-ink text-ivory">
      {origin && (
        <JsonLd data={collectionJsonLd({
          url: at(districtHref(district, type)), name: title, description, locale,
          trail: [
            { name: dict.page.home, url: at("/") },
            { name: dict.property.breadcrumb, url: at("/properties") },
            { name: dict.districts[district], ...(type ? { url: at(districtHref(district)) } : {}) },
            ...(type ? [{ name: dict.taxonomy.categories[type] }] : []),
          ],
          listingUrls: listings.map((l) => at(`/properties/${l.slug}`)),
        })} />
      )}

      <header
        data-nav-tone="dark"
        className="shell pb-[clamp(2.5rem,6vw,4rem)] pt-[calc(var(--nav-h)+clamp(2.5rem,8vh,5.5rem))]"
      >
        <nav aria-label={dict.property.breadcrumbLabel} className="label text-ivory/55">
          <Link href="/properties" className="link-underline">{dict.property.breadcrumb}</Link>
          <span className="mx-3 opacity-40">/</span>
          {type
            ? <Link href={districtHref(district)} className="link-underline">{dict.districts[district]}</Link>
            : <span className="text-champagne">{dict.districts[district]}</span>}
          {type && <><span className="mx-3 opacity-40">/</span><span className="text-champagne">{dict.taxonomy.categories[type]}</span></>}
        </nav>
        <h1 className="display-md mt-6 max-w-[18ch]">{title}</h1>
        {ok && listings.length > 0 && (
          <p className="measure mt-5 text-sm font-light leading-relaxed text-ivory/70">
            {fmt.count(listings.length, "listed")}{prices ? ` ·${prices}` : ""}
          </p>
        )}
        {types.length > 0 && (
          <nav aria-label={t.types} className="mt-8 flex flex-wrap gap-2.5">
            {[undefined, ...types].map((x) => (
              <Link
                key={x ?? "all"}
                href={districtHref(district, x)}
                aria-current={x === type ? "page" : undefined}
                className={`${chip} ${x === type ? "border-champagne text-champagne" : "border-ivory/25 text-ivory/80 hover:border-champagne hover:text-champagne"}`}
              >
                {x ? dict.taxonomy.categories[x] : t.everything}
              </Link>
            ))}
          </nav>
        )}
      </header>

      <div data-nav-tone="light" className="bg-ivory text-ink">
        <div className="shell pb-[var(--spacing-inventory)] pt-[clamp(2rem,5vw,3.5rem)]">
          {!ok ? (
            <p className="py-16 text-center text-cocoa">{dict.results.unavailable}</p>
          ) : listings.length === 0 ? (
            <p className="py-16 text-center text-cocoa">{t.empty}</p>
          ) : (
            <ul className="grid gap-5 sm:grid-cols-2 sm:gap-6 xl:grid-cols-3">
              {listings.map((listing, i) => (
                <li key={listing.slug} className="flex">
                  <PropertyCard listing={listing} priority={i < 3} />
                </li>
              ))}
            </ul>
          )}

          <div className="mt-12">
            <ArrowLink href={`/properties?district=${district}${type ? `&type=${type}` : ""}`} tone="ink">{t.filter}</ArrowLink>
          </div>

          {others.length > 0 && (
            <nav aria-label={t.other} className="mt-12 border-t border-espresso/12 pt-8">
              <h2 className="label text-espresso/55">{t.other}</h2>
              <ul className="mt-5 flex flex-wrap gap-2.5">
                {others.map((d) => (
                  <li key={d}>
                    <Link
                      href={districtHref(d, type && counts?.[d]?.[type] ? type : undefined)}
                      className={`${chip} block border-espresso/15 text-espresso/80 hover:border-gold hover:text-espresso`}
                    >
                      {dict.districts[d]} <span className="text-gold">{counts?.[d]?.[type ?? "total"] || counts?.[d]?.total}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            </nav>
          )}
        </div>
      </div>
    </div>
  );
}
