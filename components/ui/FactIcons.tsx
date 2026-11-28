/* Line icons for listing facts and amenities (24px grid, 1.5 stroke, currentColor).
   Decorative: the text beside each icon carries the meaning. Unknown names get a check mark. */

const P: Record<string, React.ReactNode> = {
  type: <><path d="M3.5 11 12 4l8.5 7" /><path d="M5.5 9.5V20h13V9.5" /><path d="M10 20v-5.5h4V20" /></>,
  area: <><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" /><path d="M8 12h8M12 8v8" /></>,
  land: <><path d="M3 19h18" /><path d="M7 19v-5M5 14h4l-2-5-2 5Z" /><path d="M14 19l3-9 4 9" /></>,
  rooms: <><rect x="3.5" y="4" width="17" height="16" rx="1" /><path d="M12 4v9M12 16v4M3.5 12H9" /></>,
  bedrooms: <><path d="M3 18v-7.5A1.5 1.5 0 0 1 4.5 9h15a1.5 1.5 0 0 1 1.5 1.5V18" /><path d="M3 15h18M3 18v2M21 18v2" /><path d="M6 9V6.5A1.5 1.5 0 0 1 7.5 5h9A1.5 1.5 0 0 1 18 6.5V9" /></>,
  bathrooms: <><path d="M4 12h16v2a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5v-2Z" /><path d="M6 12V5.5A1.5 1.5 0 0 1 9 5" /><path d="M7 19l-1 2M17 19l1 2" /></>,
  floor: <><path d="M4 20h4v-4h4v-4h4V8h4" /><path d="M4 20h16" /></>,
  year: <><rect x="3.5" y="5" width="17" height="15" rx="1.5" /><path d="M3.5 10h17M8 3v4M16 3v4" /></>,
  livingArea: <><path d="M4 18v-5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v5" /><path d="M6 11V8a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v3M4 18h16M6 18v2M18 18v2" /></>,
  ceiling: <><path d="M3 4h18M3 20h18" /><path d="M12 7v10M9.5 9.5 12 7l2.5 2.5M9.5 14.5 12 17l2.5-2.5" /></>,
  buildingType: <><rect x="5" y="3.5" width="14" height="17" rx="1" /><path d="M9 7.5h1.5M13.5 7.5H15M9 11h1.5M13.5 11H15M9 14.5h1.5M13.5 14.5H15M10.5 20.5v-3h3v3" /></>,
  newBuilding: <><path d="M12 3l1.8 4.2L18 9l-4.2 1.8L12 15l-1.8-4.2L6 9l4.2-1.8L12 3Z" /><path d="M5 17l.8 1.7L7.5 19.5l-1.7.8L5 22l-.8-1.7-1.7-.8 1.7-.8L5 17Z" /></>,
  elevator: <><rect x="5" y="3" width="14" height="18" rx="1.5" /><path d="M12 3v18M8.5 9.5 9.5 8l1 1.5M13.5 14.5l1 1.5 1-1.5" /></>,
  furnished: <><path d="M5 11V8a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v3" /><path d="M3 13a2 2 0 0 1 4 0v2h10v-2a2 2 0 0 1 4 0v4H3v-4ZM5 17v2M19 17v2" /></>,
  appliances: <><rect x="6" y="3" width="12" height="18" rx="1.5" /><path d="M6 9.5h12M9 6.5v1M9 12.5v3" /></>,
  renovated: <><rect x="4" y="3.5" width="13" height="5" rx="1" /><path d="M17 6h2.5v5H11v3" /><rect x="9.5" y="14" width="3" height="7" rx="0.8" /></>,
  balconies: <><path d="M4 12h16M4 20h16M6 12v8M10 12v8M14 12v8M18 12v8" /><path d="M7 12V5h10v7" /></>,
  garage: <><path d="M3 10 12 4l9 6v10H3V10Z" /><path d="M7 20v-6h10v6M7 17h10" /></>,
  basement: <><path d="M3 9 12 4l9 5" /><path d="M5 20V12h3v3h3v3h3v2" /><path d="M5 20h14" /></>,
  storage: <><path d="M4 8 12 4l8 4v8l-8 4-8-4V8Z" /><path d="M4 8l8 4 8-4M12 12v8" /></>,
  // amenities
  air_conditioning: <><path d="M12 3v18M4.2 7.5l15.6 9M4.2 16.5l15.6-9" /><path d="M10 4.5 12 6l2-1.5M10 19.5 12 18l2 1.5" /></>,
  heating: <><path d="M12 3c3 3.5 5 6 5 9a5 5 0 0 1-10 0c0-2 1-3.5 2-4.5 0 2 1 3 2 3 0-3 0-5 1-7.5Z" /></>,
  intercom: <><rect x="6.5" y="3" width="11" height="18" rx="1.5" /><circle cx="12" cy="8.5" r="2" /><path d="M9.5 14h5M9.5 17h5" /></>,
  dishwasher: <><rect x="5" y="3" width="14" height="18" rx="1.5" /><path d="M5 7.5h14M8.5 5.2h1M12 11v6M9 14h6" /></>,
  washing_machine: <><rect x="4.5" y="3" width="15" height="18" rx="1.5" /><path d="M4.5 7h15M8 5h1" /><circle cx="12" cy="14" r="4" /></>,
  refrigerator: <><rect x="6" y="2.5" width="12" height="19" rx="1.5" /><path d="M6 9h12M9 5.5v1.5M9 11.5v3" /></>,
  stove: <><rect x="4" y="3.5" width="16" height="17" rx="1.5" /><circle cx="9" cy="8" r="1.6" /><circle cx="15" cy="8" r="1.6" /><path d="M4 12h16M8 16h8" /></>,
  parking: <><rect x="4" y="4" width="16" height="16" rx="3" /><path d="M10 16V8h3a2.5 2.5 0 0 1 0 5h-3" /></>,
  security: <><path d="M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6l7-3Z" /><path d="m9 12 2 2 4-4" /></>,
  view: <><path d="M2.5 18 8 10l4 5 3-3.5L21.5 18" /><circle cx="16.5" cy="6.5" r="2" /></>,
  garden: <><path d="M12 21v-7" /><path d="M12 14c-4 0-6-2.5-6-6 3.5 0 6 2 6 6ZM12 12c0-3.5 2.5-6 6-6 0 3.5-2 6-6 6Z" /><path d="M6 21h12" /></>,
  pool: <><path d="M3 17c1.5 1.2 3 1.2 4.5 0s3-1.2 4.5 0 3 1.2 4.5 0 3-1.2 4.5 0" /><path d="M8 14V5.5a1.5 1.5 0 0 1 3 0M16 14V5.5a1.5 1.5 0 0 1 3 0M8 8.5h8M8 11.5h8" /></>,
  fireplace: <><path d="M3 21V6h18v15M3 9h18" /><path d="M12 13c1.8 1.6 2.5 3 2.5 4a2.5 2.5 0 0 1-5 0c0-1 .7-2.4 2.5-4Z" /></>,
  playground: <><path d="M4 21 9 5h6l5 16" /><path d="M9 5v6h6V5M12 11v6" /></>,
  pet_friendly: <><circle cx="7" cy="9" r="1.6" /><circle cx="11" cy="6" r="1.6" /><circle cx="15" cy="6.5" r="1.6" /><circle cx="18" cy="10" r="1.6" /><path d="M8 17.5c0-2.5 2-5 4.5-5s4 2.5 4 4-1.5 2.5-4 2-4.5 1.5-4.5-1Z" /></>,
  terrace: <><path d="M3 10 12 4l9 6" /><path d="M5 21v-6h14v6M9 15v6M15 15v6M4 15h16" /></>,
  attic: <><path d="M3 20 12 5l9 15H3Z" /><rect x="10" y="13" width="4" height="4" /></>,
  wifi: <><path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.5a9.5 9.5 0 0 1 13 0M8.5 16a5 5 0 0 1 7 0" /><circle cx="12" cy="19" r="0.9" fill="currentColor" stroke="none" /></>,
  check: <path d="m5 12.5 4.5 4.5L19 7.5" />,
};

/** Amenity codes that share a picture. */
const ALIASES: Record<string, string> = {
  central_heating: "heating", gas_heating: "heating", floor_heating: "heating", gas: "heating",
  swimming_pool: "pool", city_view: "view", mountain_view: "view", ararat_view: "view", yard_view: "garden",
  park_view: "garden", street_view: "view", furnished: "furnished", unfurnished: "furnished", renovated: "renovated",
  new_building: "newBuilding", elevator: "elevator", balcony: "balconies", garage: "garage", basement: "basement",
  storage: "storage", oven: "stove", internet: "wifi", video_surveillance: "security", concierge: "security",
  unoccupied: "newBuilding",
};

export function FactIcon({ name, size = 22, className = "" }: { name: string; size?: number; className?: string }) {
  const body = P[name] ?? P[ALIASES[name] ?? ""] ?? P.check;
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5"
         strokeLinecap="round" strokeLinejoin="round" className={className} aria-hidden>
      {body}
    </svg>
  );
}
