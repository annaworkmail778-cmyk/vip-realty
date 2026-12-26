import type { SiteProfile } from "./profile";
import type { Format } from "@/lib/listings/format";
import type { Listing, PropertyTypeCode } from "@/lib/listings/types";

/* ----------------------------------------------------------------------------
   schema.org data for search engines, built from what the page itself shows.

   The same privacy rule as the page applies: the district is the most precise
   place published, never a street or a building. Unknown facts are left out.
   Client-safe and pure, so it is covered by structured-data.test.mjs.
---------------------------------------------------------------------------- */

type Json = Record<string, unknown>;

const ITEM_TYPES: Partial<Record<PropertyTypeCode, string>> = {
  apartment: "Apartment",
  penthouse: "Apartment",
  house: "House",
  villa: "House",
  townhouse: "House",
};

const RENT_UNITS = { month: "MON", day: "DAY", year: "ANN" } as const;

/** JSON for a <script> element: "<" is escaped so listing text can never close the tag. */
export const serializeJsonLd = (data: Json) => JSON.stringify(data).replace(/</g, "\\u003c");

/** The agency as a business, for the homepage. */
export function agencyJsonLd(profile: SiteProfile, origin: string, sameAs: string[], logo: string): Json {
  return {
    "@context": "https://schema.org",
    "@type": "RealEstateAgent",
    "@id": `${origin}/#agency`,
    name: profile.brandName,
    ...(profile.legalName !== profile.brandName ? { legalName: profile.legalName } : {}),
    url: `${origin}/`,
    logo: `${origin}${logo}`,
    image: `${origin}${logo}`,
    ...(profile.phone ? { telephone: profile.phone } : {}),
    ...(profile.email ? { email: profile.email } : {}),
    address: {
      "@type": "PostalAddress",
      ...(profile.officeAddress ? { streetAddress: profile.officeAddress } : {}),
      addressLocality: "Yerevan",
      addressCountry: "AM",
    },
    areaServed: { "@type": "City", name: "Yerevan" },
    ...(sameAs.length ? { sameAs } : {}),
  };
}

/** One published listing and its place in the site, for the property page. */
export function listingJsonLd(
  listing: Listing,
  fmt: Pick<Format, "title" | "districtName" | "cityName">,
  { origin, description, labels, brandName }: {
    origin: string; description: string; labels: { home: string; index: string }; brandName: string;
  },
): Json {
  const url = `${origin}/properties/${listing.slug}`;
  const name = fmt.title(listing);
  const images = listing.media.images.length ? listing.media.images : listing.media.cover ? [listing.media.cover] : [];
  const size = listing.area ?? listing.landArea;
  const rent = listing.transactionIntent === "rent";

  return {
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "RealEstateListing",
        "@id": url,
        url,
        name,
        description,
        ...(listing.publishedAt ? { datePosted: listing.publishedAt } : {}),
        ...(images.length ? { image: images.slice(0, 10).map((i) => i.url) } : {}),
        mainEntity: {
          "@type": ITEM_TYPES[listing.propertyType] ?? "Place",
          name,
          address: {
            "@type": "PostalAddress",
            ...(listing.districtLabel ? { addressLocality: `${fmt.districtName(listing.districtLabel)}, ${fmt.cityName(listing.city)}` } : { addressLocality: fmt.cityName(listing.city) }),
            ...(listing.country ? { addressCountry: listing.country } : {}),
          },
          ...(ITEM_TYPES[listing.propertyType] && size !== null
            ? { floorSize: { "@type": "QuantitativeValue", value: size, unitCode: "MTK" } } : {}),
          ...(ITEM_TYPES[listing.propertyType] && listing.rooms !== null ? { numberOfRooms: listing.rooms } : {}),
        },
        offers: {
          "@type": "Offer",
          url,
          price: listing.price,
          priceCurrency: listing.currency,
          availability: "https://schema.org/InStock",
          businessFunction: `http://purl.org/goodrelations/v1#${rent ? "LeaseOut" : "Sell"}`,
          ...(rent && listing.period
            ? { priceSpecification: { "@type": "UnitPriceSpecification", price: listing.price, priceCurrency: listing.currency, unitCode: RENT_UNITS[listing.period] } }
            : {}),
          seller: { "@type": "RealEstateAgent", "@id": `${origin}/#agency`, name: brandName },
        },
      },
      {
        "@type": "BreadcrumbList",
        itemListElement: [
          { "@type": "ListItem", position: 1, name: labels.home, item: `${origin}/` },
          { "@type": "ListItem", position: 2, name: labels.index, item: `${origin}/properties` },
          { "@type": "ListItem", position: 3, name },
        ],
      },
    ],
  };
}
