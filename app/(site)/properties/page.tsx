import type { Metadata } from "next";
import { PropertiesIndex, IndexFooterNote } from "@/components/PropertiesIndex";
import type { FilterState } from "@/components/PropertyFilters";
import { parseListingSearch } from "@/lib/listings/filters";
import { getFacetOptions, searchListings } from "@/lib/listings/queries";
import { getDictionary } from "@/lib/i18n/get-dictionary";
import { canonical } from "@/lib/site/url";
import { PRICE_BANDS } from "@/lib/listings/taxonomy";

/* Locale-aware, so the tab title and the description follow the chosen language.
   The route was already rendered per request, so this changes no caching. Every
   filtered view canonicalises to the unfiltered index. */
export async function generateMetadata(): Promise<Metadata> {
  const { dict, locale } = await getDictionary();
  return {
    title: dict.page.indexMetaTitle,
    description: dict.page.indexMetaDescription,
    ...canonical("/properties", locale),
  };
}

type Search = Record<string, string | string[] | undefined>;

/* Rendered per request: the filters in the URL become a Supabase query, and
   only the matching published listings are sent to the browser. */
export default async function PropertiesPage({ searchParams }: { searchParams: Promise<Search> }) {
  const search = parseListingSearch(await searchParams);
  const [result, facets, { dict }] = await Promise.all([
    searchListings(search),
    getFacetOptions(),
    getDictionary(),
  ]);

  // Links shared before the sliders (?price=150-300, ?rooms=3) still open the same search.
  const band = PRICE_BANDS.find((p) => p.id === search.price);
  const filters: FilterState = {
    location: search.district !== "any" ? `d:${search.district}` : search.city ? `c:${search.city}` : "any",
    type: search.type,
    priceMin: search.priceMin ?? (band && band.id !== "any" && band.min > 0 ? band.min : null),
    priceMax: search.priceMax ?? (band && Number.isFinite(band.max) ? band.max : null),
    roomsMin: search.roomsMin ?? (search.rooms !== "any" ? Number(search.rooms) : null),
    roomsMax: search.roomsMax,
    areaMin: search.areaMin,
    areaMax: search.areaMax,
    floorMin: search.floorMin,
    floorMax: search.floorMax,
    building: search.building,
    features: search.features,
  };

  const queryKey = JSON.stringify(search);

  return (
    <div className="bg-ink text-ivory">
      {/* A dark editorial band introduces the page, then the inventory below sits on
          ivory. The Navbar samples data-nav-tone per section, so its colour follows. */}
      <header
        data-nav-tone="dark"
        className="shell pb-[clamp(2.5rem,6vw,4rem)] pt-[calc(var(--nav-h)+clamp(2.5rem,8vh,5.5rem))]"
      >
        <div className="flex items-center gap-4">
          <span className="h-px w-10 gold-rule" aria-hidden />
          <p className="label text-champagne">{dict.page.indexLabel}</p>
        </div>
        <h1 className="display-lg mt-6 max-w-[14ch]">{dict.page.indexTitle}</h1>
      </header>

      <PropertiesIndex
        key={queryKey}
        listings={result.ok ? result.data : []}
        unavailable={!result.ok}
        districts={facets.districts}
        cities={facets.cities}
        initialFilters={filters}
        initialIntent={search.intent}
      />
      <IndexFooterNote />
    </div>
  );
}
