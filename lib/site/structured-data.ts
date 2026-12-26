import type { SiteProfile } from "./profile";
import { localizeHref } from "@/lib/i18n/paths";
import { HTML_LANG, type Locale } from "@/lib/i18n/config";
import { districtHref } from "@/lib/listings/areas";
import { districtIdOf } from "@/lib/listings/places";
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

const breadcrumbs = (items: { name: string; url?: string }[]): Json => ({
  "@type": "BreadcrumbList",
  itemListElement: items.map((x, i) => ({
    "@type": "ListItem", position: i + 1, name: x.name, ...(x.url ? { item: x.url } : {}),
  })),
});

/** A list page: where it is in the site and which listings it shows. */
export function collectionJsonLd(
  { url, name, description, locale, trail, listingUrls }: {
    url: string; name: string; description: string; locale: Locale; trail: { name: string; url?: string }[]; listingUrls: string[];
  },
): Json {
  return {
    "@context": "https://schema.org",
    "@graph": [
      {
        "@type": "CollectionPage", "@id": url, url, name, description, inLanguage: HTML_LANG[locale],
        mainEntity: {
          "@type": "ItemList", numberOfItems: listingUrls.length,
          itemListElement: listingUrls.map((u, i) => ({ "@type": "ListItem", position: i + 1, url: u })),
        },
      },
      breadcrumbs(trail),
    ],
  };
}

/** One published listing and its place in the site, for the property page. */
export function listingJsonLd(
  listing: Listing,
  fmt: Pick<Format, "title" | "districtName" | "cityName">,
  { origin, locale, description, labels, brandName }: {
    origin: string; locale: Locale; description: string; labels: { home: string; index: string }; brandName: string;
  },
): Json {
  const at = (path: string) => `${origin}${localizeHref(locale, path)}`;
  const url = at(`/properties/${listing.slug}`);
  const district = districtIdOf(listing.districtLabel);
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
        inLanguage: HTML_LANG[locale],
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
      breadcrumbs([
        { name: labels.home, url: at("/") },
        { name: labels.index, url: at("/properties") },
        ...(district ? [{ name: fmt.districtName(listing.districtLabel!), url: at(districtHref(district)) }] : []),
        { name },
      ]),
    ],
  };
}
