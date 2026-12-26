import type { Metadata } from "next";
import { Hero } from "@/components/Hero";
import { PropertySearch } from "@/components/PropertySearch";
import { LatestProperties } from "@/components/LatestProperties";
import { NextAddress } from "@/components/NextAddress";
import { ServicesSection } from "@/components/ServicesSection";
import { PropertyCollection } from "@/components/PropertyCollection";
import { AboutSection } from "@/components/AboutSection";
import { FaithSection } from "@/components/FaithSection";
import { PropertyMap } from "@/components/PropertyMap";
import { FeaturedProperty } from "@/components/FeaturedProperty";
import { getLocale } from "@/lib/i18n/get-dictionary";
import { getSiteProfile } from "@/lib/site/profile.server";
import { JsonLd } from "@/components/site/JsonLd";
import { agencyJsonLd } from "@/lib/site/structured-data";
import { canonical, siteOrigin } from "@/lib/site/url";
import { site } from "@/lib/site";
import { media } from "@/lib/media";
import { FinalCTA } from "@/components/FinalCTA";
import {
  getCategoryCounts,
  getFacetOptions,
  listFeaturedListings,
  listRecentListings,
} from "@/lib/listings/queries";

/* Title, description and Open Graph come from the root layout; only the
   canonical address is page-specific. */
export async function generateMetadata(): Promise<Metadata> {
  return canonical("/", (await getLocale()).locale);
}

/** How many listings the map section shows; the index has the full set. */
const MAP_LIMIT = 100;
/** Length of the scrubbed "next address" sequence. */
const SEQUENCE_LENGTH = 6;
/** Listings shown in the "latest properties" grid, directly under the search. */
const LATEST_LIMIT = 6;

/* Rendered per request so newly published listings appear immediately. If
   Supabase is unavailable the listing sections show their empty states and the
   rest of the page is unaffected. */
export default async function HomePage() {
  const [recent, featured, counts, facets, profile] = await Promise.all([
    listRecentListings(MAP_LIMIT),
    listFeaturedListings(1),
    getCategoryCounts(),
    getFacetOptions(),
    getSiteProfile(),
  ]);

  const origin = siteOrigin();
  const listings = recent.ok ? recent.data : [];
  const featuredListing = featured.ok ? featured.data[0] : undefined;

  return (
    <>
      {origin && (
        <JsonLd data={agencyJsonLd(profile, origin, site.social.flatMap((s) => (s.href ? [s.href] : [])), media.brand.og)} />
      )}
      <Hero />
      <PropertySearch districts={facets.districts} cities={facets.cities} />
      {/* Real inventory before the brand storytelling: a visitor should not have to
          scroll past several full-height sections to see a property. */}
      <LatestProperties listings={listings.slice(0, LATEST_LIMIT)} />
      <NextAddress listings={listings.slice(0, SEQUENCE_LENGTH)} />
      <ServicesSection profile={profile} />
      <PropertyCollection counts={counts.ok ? counts.data : null} />
      <AboutSection />
      <FaithSection />
      <PropertyMap properties={listings} />
      {featuredListing && <FeaturedProperty listing={featuredListing} />}
      <FinalCTA profile={profile} />
    </>
  );
}
