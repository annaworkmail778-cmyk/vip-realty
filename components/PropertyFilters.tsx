"use client";

import { useState } from "react";
import { Select, type SelectOption } from "@/components/ui/Select";
import { RangeSlider } from "@/components/ui/RangeSlider";
import { useDict, useFormat } from "@/components/site/LocaleProvider";
import { PROPERTY_TYPES, type TypeFilter } from "@/lib/listings/taxonomy";
import { BUILDING_FILTERS, FEATURE_FILTERS, type ListingFeatureFilter } from "@/lib/listings/filters";
import type { BuildingType, DistrictOption } from "@/lib/listings/types";

export interface FilterState {
  /** "any", "d:<district id>" or "c:<city id>" — only places that have published listings. */
  location: string;
  type: TypeFilter;
  /** Dollars; null = open end. */
  priceMin: number | null;
  priceMax: number | null;
  roomsMin: number | null;
  roomsMax: number | null;
  areaMin: number | null;
  areaMax: number | null;
  floorMin: number | null;
  floorMax: number | null;
  building: BuildingType | null;
  features: ListingFeatureFilter[];
}

export const EMPTY_FILTERS: FilterState = {
  location: "any", type: "any", priceMin: null, priceMax: null, roomsMin: null, roomsMax: null,
  areaMin: null, areaMax: null, floorMin: null, floorMax: null, building: null, features: [],
};

/* Slider scales: a sale is priced in hundreds of thousands, a rent per month. The top means "and more". */
const PRICE_SCALE = { sale: { max: 500_000, step: 5_000 }, rent: { max: 5_000, step: 50 } } as const;
const ROOMS_MAX = 10;
const AREA = { max: 300, step: 5 };
const FLOOR_MAX = 25;

/* ----------------------------------------------------------------------------
   The search filters, reused by: the editorial search section, the navigation
   search overlay, and the properties index.

   Main row: location (all of Armenia, then the cities and Yerevan districts that
   have published listings), property type, a price slider ($0 – $500,000+, or
   $0 – $5,000+ a month for rentals) and a rooms slider (1 – 10+). `extended`
   adds "More filters": area, floor, building type and five "with …" toggles —
   the questions buyers ask most. Option ids are the frozen ids of the URL;
   only labels are translated.
---------------------------------------------------------------------------- */

export function PropertyFilters({
  value,
  onChange,
  districts,
  cities = [],
  intent = "all",
  extended = false,
  tone = "dark",
  className = "",
}: {
  value: FilterState;
  onChange: (next: FilterState) => void;
  districts: DistrictOption[];
  cities?: DistrictOption[];
  intent?: string;
  extended?: boolean;
  tone?: "dark" | "light";
  className?: string;
}) {
  const dict = useDict();
  const fmt = useFormat();
  const f = dict.filters;
  const moreActive = value.areaMin !== null || value.areaMax !== null || value.floorMin !== null
    || value.floorMax !== null || value.building !== null || value.features.length > 0;
  const [more, setMore] = useState(moreActive);

  const set = (patch: Partial<FilterState>) => onChange({ ...value, ...patch });
  const field = (key: string) => `${tone}:${key}`;
  const dark = tone === "dark";

  /* Location: all of Armenia, each city with listings, and under Yerevan its districts with listings. */
  const byLabel = (a: { label: string }, b: { label: string }) => a.label.localeCompare(b.label);
  const cityOptions = cities.map((c) => ({ id: `c:${c.id}`, label: fmt.cityName(c.label) })).sort(byLabel);
  const districtOptions = districts
    .map((d) => ({ id: `d:${d.id}`, label: `${dict.cities.yerevan} · ${fmt.districtName(d.label)}` }))
    .sort(byLabel);
  const locations: SelectOption[] = [{ id: "any", label: f.allArmenia }, ...cityOptions, ...districtOptions];
  if (value.location !== "any" && !locations.some((o) => o.id === value.location)) {
    locations.push({ id: value.location, label: value.location.slice(2) });
  }

  const types: SelectOption[] = PROPERTY_TYPES.map((o) => ({ id: o.id, label: dict.taxonomy.types[o.id] ?? o.id }));
  const scale = intent === "rent" ? PRICE_SCALE.rent : PRICE_SCALE.sale;
  const money = (n: number, open: boolean) => `$${fmt.number(n)}${open ? "+" : ""}${intent === "rent" ? f.perMonth : ""}`;

  const chip = (on: boolean) =>
    `label rounded-full border px-4 py-2 transition-colors duration-300 ${
      on
        ? "border-gold bg-gold/15 text-espresso"
        : dark ? "border-ivory/20 text-ivory/75 hover:border-champagne" : "border-espresso/15 text-espresso/70 hover:border-gold"
    }`;
  const toggle = (feature: ListingFeatureFilter) =>
    set({ features: value.features.includes(feature) ? value.features.filter((x) => x !== feature) : [...value.features, feature] });
  const featureLabel: Record<ListingFeatureFilter, string> = {
    new_building: dict.details.newBuilding,
    renovated: dict.details.renovated,
    furnished: dict.details.furnished,
    balcony: dict.details.balconies,
    elevator: dict.details.elevator,
  };

  return (
    <div className={className}>
      <div className="grid gap-px sm:grid-cols-2 lg:grid-cols-4">
        <Select tone={tone} name={field("location")} label={f.location} value={value.location}
                onChange={(v) => set({ location: v })} options={locations} />
        <Select tone={tone} name={field("type")} label={f.propertyType} value={value.type}
                onChange={(v) => set({ type: v as TypeFilter })} options={types} />
        {/* keyed by the scale, so switching sale / rent starts the slider over */}
        <RangeSlider key={`price-${intent === "rent" ? "rent" : "sale"}`} name={field("price")} tone={tone}
                     label={f.priceUsd} min={0} max={scale.max} step={scale.step}
                     value={[value.priceMin, value.priceMax]} format={money}
                     onCommit={([a, b]) => set({ priceMin: a, priceMax: b })} />
        <RangeSlider name={field("rooms")} tone={tone} label={f.rooms} min={1} max={ROOMS_MAX} step={1}
                     value={[value.roomsMin, value.roomsMax]}
                     format={(n, open) => `${n}${open ? "+" : ""}`}
                     onCommit={([a, b]) => set({ roomsMin: a, roomsMax: b })} />
      </div>

      {extended && (
        <>
          <button type="button" onClick={() => setMore(!more)} aria-expanded={more}
                  className={`label mt-4 inline-flex items-center gap-2 ${dark ? "text-ivory/70 hover:text-champagne" : "text-espresso/70 hover:text-gold"}`}>
            <span aria-hidden className={`transition-transform duration-300 ${more ? "rotate-45" : ""}`}>＋</span>
            {more ? f.fewer : f.more}
            {moreActive && !more && <span className="h-1.5 w-1.5 rounded-full bg-gold" aria-hidden />}
          </button>

          {more && (
            <div className="mt-4 space-y-4">
              <div className="grid gap-px sm:grid-cols-2 lg:grid-cols-3">
                <RangeSlider name={field("area")} tone={tone} label={f.area} min={0} max={AREA.max} step={AREA.step}
                             value={[value.areaMin, value.areaMax]}
                             format={(n, open) => `${fmt.number(n)}${open ? "+" : ""} ${dict.units.area}`}
                             onCommit={([a, b]) => set({ areaMin: a, areaMax: b })} />
                <RangeSlider name={field("floor")} tone={tone} label={f.floor} min={1} max={FLOOR_MAX} step={1}
                             value={[value.floorMin, value.floorMax]}
                             format={(n, open) => `${n}${open ? "+" : ""}`}
                             onCommit={([a, b]) => set({ floorMin: a, floorMax: b })} />
                <Select tone={tone} name={field("building")} label={dict.details.buildingType}
                        value={value.building ?? "any"}
                        onChange={(v) => set({ building: v === "any" ? null : (v as BuildingType) })}
                        options={[{ id: "any", label: f.any }, ...BUILDING_FILTERS.map((b) => ({ id: b, label: dict.details.building[b] }))]} />
              </div>
              <div className="flex flex-wrap gap-2">
                {FEATURE_FILTERS.map((x) => (
                  <button key={x} type="button" aria-pressed={value.features.includes(x)} onClick={() => toggle(x)}
                          className={chip(value.features.includes(x))}>
                    {value.features.includes(x) ? "✓ " : ""}{featureLabel[x]}
                  </button>
                ))}
              </div>
            </div>
          )}
        </>
      )}
    </div>
  );
}

/** Turns filter state into the query string the properties index reads. */
export function filtersToQuery(f: FilterState, intent?: string) {
  const q = new URLSearchParams();
  if (intent && intent !== "all") q.set("intent", intent);
  if (f.location.startsWith("d:")) q.set("district", f.location.slice(2));
  if (f.location.startsWith("c:")) q.set("city", f.location.slice(2));
  if (f.type !== "any") q.set("type", f.type);
  const n = (k: string, v: number | null) => { if (v !== null) q.set(k, String(v)); };
  n("price_min", f.priceMin); n("price_max", f.priceMax);
  n("rooms_min", f.roomsMin); n("rooms_max", f.roomsMax);
  n("area_min", f.areaMin); n("area_max", f.areaMax);
  n("floor_min", f.floorMin); n("floor_max", f.floorMax);
  if (f.building) q.set("building", f.building);
  if (f.features.length) q.set("with", f.features.join(","));
  const s = q.toString();
  return s ? `?${s}` : "";
}
