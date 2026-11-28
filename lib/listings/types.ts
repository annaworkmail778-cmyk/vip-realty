/* ----------------------------------------------------------------------------
   Public listing model — what the website renders.

   Produced only by lib/listings/mappers.ts from Supabase rows. It carries public
   fields only (no address, coordinates, agent, review or automation data).
   Unknown values are `null`, never 0 or an empty string.

   Client-safe: types only, no runtime code, no server imports.
---------------------------------------------------------------------------- */

/** Transaction intent as stored in the database. */
export type ListingIntent = "buy" | "rent";

/** The website's search intents: land is searched as its own intent. */
export type SearchIntent = ListingIntent | "land";

export type PropertyTypeCode =
  | "apartment"
  | "penthouse"
  | "house"
  | "villa"
  | "townhouse"
  | "commercial"
  | "office"
  | "retail"
  | "warehouse"
  | "land"
  | "garage"
  | "other";

/** Website collection a property type is browsed under. */
export type Category = "apartments" | "houses" | "land" | "commercial";

export type CurrencyCode = "USD" | "AMD" | "EUR" | "RUB";

export type PricePeriod = "month" | "day" | "year";

/** Ids of the districts shown on the Yerevan map: all twelve administrative districts. */
export type MapDistrictId = import("./places").DistrictId;

export interface ListingImage {
  url: string;
  /** Stored alt text, or "" when none was stored: the renderer then derives a
   *  localised one from the display title (`fmt.imageAlt`). */
  alt: string;
  width: number | null;
  height: number | null;
}

export interface Listing {
  id: string;
  slug: string;
  name: string;
  /** Database intent (buy / rent). */
  transactionIntent: ListingIntent;
  /** Website search intent (buy / rent / land). */
  intent: SearchIntent;
  propertyType: PropertyTypeCode;
  typeLabel: string;
  category: Category | null;
  country: string | null;
  city: string;
  /** District as stored, e.g. "Arabkir" or "Արաբկիր". Render it with `fmt.districtName`. */
  districtLabel: string | null;
  /** URL id of the district, e.g. "arabkir" (lib/listings/places.ts), whatever script it was stored in. */
  district: string | null;
  price: number;
  currency: CurrencyCode;
  /** The price converted with the Central Bank of Armenia rate (database view), or null without a rate. */
  priceAmd: number | null;
  priceUsd: number | null;
  period: PricePeriod | null;
  priceNegotiable: boolean | null;
  area: number | null;
  landArea: number | null;
  rooms: number | null;
  bedrooms: number | null;
  bathrooms: number | null;
  /** Display string, e.g. "5 of 9". */
  floor: string | null;
  year: number | null;
  /** The agency's required listing facts; each is null when the agent did not state it. */
  details: ListingDetails;
  /** Description paragraphs; empty when there is no description. */
  description: string[];
  /** Human-readable feature labels. */
  features: string[];
  /** The stored feature codes ("air_conditioning"), same order — for icons and translations. */
  featureCodes: string[];
  featured: boolean;
  publishedAt: string | null;
  media: {
    cover: ListingImage | null;
    /** Every image in gallery order (sort_order). */
    images: ListingImage[];
  };
  /** Position on the stylized map, only when the district is one the map draws. */
  map: { district: MapDistrictId; lat: number; lng: number } | null;
  /** The agent who brought the listing (public name and numbers only), or null.
   *  The listing page contacts this agent and falls back to the agency. */
  agent: ListingAgent | null;
}

export type BuildingType = "stone" | "panel" | "monolith" | "brick" | "wood" | "other";

export interface ListingDetails {
  livingArea: number | null;
  /** Meters, e.g. 3 or 2.8. */
  ceiling: number | null;
  buildingType: BuildingType | null;
  newBuilding: boolean | null;
  elevator: boolean | null;
  furnished: boolean | null;
  appliances: boolean | null;
  renovated: boolean | null;
  openBalconies: number | null;
  closedBalconies: number | null;
  garage: boolean | null;
  basement: boolean | null;
  storage: boolean | null;
}

export interface ListingAgent {
  name: string | null;
  /** E.164, e.g. "+37494000000". */
  phone: string | null;
  /** Digits only, for wa.me / Viber links. */
  whatsapp: string | null;
}

export interface DistrictOption {
  id: string;
  label: string;
}

export interface ListingFacets {
  districts: DistrictOption[];
  cities: DistrictOption[];
}

export type CategoryCounts = Record<Category, number>;
