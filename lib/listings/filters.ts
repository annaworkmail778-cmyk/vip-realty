import {
  ROOM_OPTIONS,
  PRICE_BANDS,
  PROPERTY_TYPES,
  SEARCH_INTENTS,
  type PriceFilter,
  type RoomFilter,
  type TypeFilter,
} from "./taxonomy";
import type { BuildingType, SearchIntent } from "./types";

/* ----------------------------------------------------------------------------
   The properties index URL contract, parsed and validated.

     /properties?intent=buy&type=apartments&district=arabkir&price=150-300
                &rooms=2&city=yerevan&area_min=80&area_max=200

   `intent`, `type`, `district`, `price` and `rooms` are the public URL
   parameters. `bedrooms` is still read as an alias of `rooms`, so links shared
   before the filter was renamed keep working; `rooms` wins when both are given.
   `city`, `area_min` and `area_max` are accepted as additional server-side
   filters. Anything unrecognised is ignored. Client-safe.
---------------------------------------------------------------------------- */

export interface ListingSearch {
  intent: SearchIntent | "all";
  type: TypeFilter;
  district: string;
  price: PriceFilter;
  rooms: RoomFilter;
  city: string | null;
  areaMin: number | null;
  areaMax: number | null;
  /** Price range in US dollars (converted at the Central Bank rate); null = open end. */
  priceMin: number | null;
  priceMax: number | null;
  roomsMin: number | null;
  roomsMax: number | null;
  floorMin: number | null;
  floorMax: number | null;
  building: BuildingType | null;
  /** Yes-only filters: "with …". */
  features: ListingFeatureFilter[];
}

export const FEATURE_FILTERS = ["new_building", "renovated", "furnished", "balcony", "elevator"] as const;
export type ListingFeatureFilter = (typeof FEATURE_FILTERS)[number];
export const BUILDING_FILTERS = ["stone", "panel", "monolith"] as const;

type Params = Record<string, string | string[] | undefined>;

const one = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v);

const ID = /^[a-z0-9]+(-[a-z0-9]+)*$/;

const pick = <T extends string>(value: string | undefined, allowed: readonly T[], fallback: T): T =>
  value !== undefined && (allowed as readonly string[]).includes(value) ? (value as T) : fallback;

const area = (value: string | undefined) => {
  if (value === undefined || !/^\d{1,6}$/.test(value)) return null;
  const n = Number(value);
  return n > 0 ? n : null;
};

/** A whole number within [0, max]; anything else is no filter. */
const whole = (value: string | undefined, max: number) => {
  if (value === undefined || !/^\d{1,9}$/.test(value)) return null;
  const n = Number(value);
  return n >= 0 && n <= max ? n : null;
};

export function parseListingSearch(params: Params): ListingSearch {
  const intent = one(params.intent);
  const district = one(params.district)?.toLowerCase();
  const city = one(params.city)?.toLowerCase();
  return {
    intent: intent !== undefined && (SEARCH_INTENTS as readonly string[]).includes(intent) ? (intent as SearchIntent) : "all",
    type: pick(one(params.type), PROPERTY_TYPES.map((t) => t.id), "any"),
    district: district && ID.test(district) ? district : "any",
    price: pick(one(params.price), PRICE_BANDS.map((b) => b.id), "any"),
    rooms: pick(one(params.rooms) ?? one(params.bedrooms), ROOM_OPTIONS.map((r) => r.id), "any"),
    city: city && ID.test(city) ? city : null,
    areaMin: area(one(params.area_min)),
    areaMax: area(one(params.area_max)),
    priceMin: whole(one(params.price_min), 1e9),
    priceMax: whole(one(params.price_max), 1e9),
    roomsMin: whole(one(params.rooms_min), 50),
    roomsMax: whole(one(params.rooms_max), 50),
    floorMin: whole(one(params.floor_min), 200),
    floorMax: whole(one(params.floor_max), 200),
    building: pick(one(params.building), [...BUILDING_FILTERS, "none"] as const, "none") === "none"
      ? null : (one(params.building) as BuildingType),
    features: (one(params.with) ?? "").split(",").filter((f): f is ListingFeatureFilter =>
      (FEATURE_FILTERS as readonly string[]).includes(f)),
  };
}
