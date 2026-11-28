import Link from "next/link";
import Image from "next/image";
import { PropertyGallery } from "@/components/PropertyGallery";
import { PropertyCard } from "@/components/PropertyCard";
import { ContactPanel } from "@/components/ContactPanel";
import { YerevanMap } from "@/components/YerevanMap";
import { StickyContactBar } from "@/components/inquiry/StickyContactBar";
import { ArrowLink } from "@/components/ui/ArrowLink";
import { FactIcon } from "@/components/ui/FactIcons";
import { fill } from "@/lib/i18n/fill";
import { getDictionary } from "@/lib/i18n/get-dictionary";
import type { Listing } from "@/lib/listings/types";

/* ----------------------------------------------------------------------------
   Reusable property detail page. Everything it renders comes from one published
   Supabase listing, so a new listing needs no new markup. Facts that are not
   known are left out rather than shown as zero or placeholder values. The
   actions are contact actions: request information, call and WhatsApp.

   Layout: photography first. A buyer arrives to look at the property, so the
   gallery opens the page rather than sitting below the description, and the
   page uses the ivory inventory surface so the images carry the contrast. The
   facts, description and features run down the left; the contact panel is
   sticky on the right. On a phone the panel is replaced by a sticky bottom bar.
---------------------------------------------------------------------------- */

export async function PropertyDetail({
  listing,
  related,
}: {
  listing: Listing;
  related: Listing[];
}) {
  const { dict, fmt } = await getDictionary();
  const title = fmt.title(listing);
  // Only public, display-ready values go to the client-side inquiry panel. The
  // dialog and the WhatsApp message print `location` next to the name, so a
  // generated title is passed without its place.
  const inquiry = {
    slug: listing.slug,
    name: fmt.title(listing, { short: true }),
    location: fmt.locationLine(listing),
    price: fmt.price(listing),
  };
  /* The four numbers a buyer looks for first, large; every other known fact as an icon card below. */
  const highlights = [
    ...(listing.area !== null ? [{ icon: "area", label: dict.property.area, value: fmt.area(listing.area) }]
      : listing.landArea !== null ? [{ icon: "land", label: dict.property.landArea, value: fmt.area(listing.landArea) }] : []),
    ...(listing.rooms !== null ? [{ icon: "rooms", label: dict.property.rooms, value: String(listing.rooms) }] : []),
    // The mapper writes the floor as "5 of 9"; the formatter re-words that pair.
    ...(listing.floor !== null ? [{ icon: "floor", label: dict.property.floor, value: fmt.floor(listing.floor) }] : []),
    ...(listing.details.ceiling !== null
      ? [{ icon: "ceiling", label: dict.details.ceiling, value: fill(dict.details.meters, { value: fmt.number(listing.details.ceiling) }) }]
      : listing.bedrooms !== null ? [{ icon: "bedrooms", label: dict.property.bedrooms, value: String(listing.bedrooms) }] : []),
  ].slice(0, 4);
  const shown = new Set(highlights.map((h) => h.icon));
  const facts = [
    { icon: "type", label: dict.property.type, value: fmt.type(listing) },
    ...(listing.area !== null && listing.landArea !== null ? [{ icon: "land", label: dict.property.landArea, value: fmt.area(listing.landArea) }] : []),
    ...(listing.bedrooms !== null && !shown.has("bedrooms") ? [{ icon: "bedrooms", label: dict.property.bedrooms, value: String(listing.bedrooms) }] : []),
    ...(listing.bathrooms !== null ? [{ icon: "bathrooms", label: dict.property.bathrooms, value: String(listing.bathrooms) }] : []),
    ...(listing.year !== null ? [{ icon: "year", label: dict.property.built, value: String(listing.year) }] : []),
    // living area, building, renovation, furniture, appliances, elevator, balconies, garage / basement / storage …
    ...fmt.details(listing).filter((f) => !shown.has(f.icon)),
  ];

  /* Amenities by their stored code, so each gets its icon. An unknown Latin code is dropped in a
     non-English UI (see `fmt.feature`) — the section shows only what can be named. */
  const covered = new Set(["furnished", "unfurnished", "renovated", "new_building", "elevator", "garage", "basement", "storage"]);
  const features = listing.featureCodes
    .filter((c) => !covered.has(c))
    .flatMap((c) => {
      const label = fmt.feature(c.replace(/_/g, " "));
      return label ? [{ code: c, label: label.charAt(0).toLocaleUpperCase() + label.slice(1) }] : [];
    });

  const cover = listing.media.cover;
  const gallery = listing.media.images;
  const price = fmt.price(listing);
  const priceAlt = fmt.priceAlt(listing);
  const isRent = listing.intent === "rent";
  /* The index filtered like this listing: same search intent, collection and district. */
  const similarHref = "/properties?" + new URLSearchParams({
    intent: listing.intent,
    ...(listing.category && listing.intent !== "land" ? { type: listing.category } : {}),
    ...(listing.district ? { district: listing.district } : {}),
  }).toString();

  return (
    <article data-nav-tone="light" className="bg-ivory text-ink">
      <div>
        <div className="shell pt-[calc(var(--nav-h)+clamp(1.5rem,4vw,2.5rem))]">
          <nav aria-label={dict.property.breadcrumbLabel} className="label text-espresso/55">
            <Link href="/properties" className="link-underline">{dict.property.breadcrumb}</Link>
            {listing.districtLabel && (
              <>
                <span className="mx-3 opacity-40">/</span>
                {/* Only link when the district has a URL id the index can filter on. */}
                {listing.district ? (
                  <Link href={`/properties?district=${listing.district}`} className="link-underline">
                    {fmt.districtName(listing.districtLabel)}
                  </Link>
                ) : (
                  <span>{fmt.districtName(listing.districtLabel)}</span>
                )}
              </>
            )}
            <span className="mx-3 opacity-40">/</span>
            <span className="text-gold">{fmt.type(listing)}</span>
          </nav>

          {/* ---------------------------------------------------------------- gallery first */}
          <div className="mt-6">
            {gallery.length > 0 ? (
              <PropertyGallery images={gallery} name={title} variant="hero" />
            ) : cover ? (
              <div className="relative aspect-[4/5] overflow-hidden bg-ivory-3 sm:aspect-[16/9]">
                <Image src={cover.url} alt={cover.alt || title} fill sizes="100vw" priority className="object-cover" />
              </div>
            ) : null}
          </div>

          {/* ---------------------------------------------------------------- title block */}
          <header className="mt-7 border-b border-espresso/12 pb-8 sm:mt-9 sm:pb-9">
            <div className="flex flex-wrap items-center gap-3">
              <span className={`badge ${isRent ? "bg-cocoa text-ivory" : "bg-espresso text-ivory"}`}>
                {fmt.intent(listing)}
              </span>
              {listing.priceNegotiable === true && (
                <span className="badge border border-espresso/20 text-espresso">{dict.property.negotiable}</span>
              )}
              <span className="label text-espresso/50">{fmt.type(listing)}</span>
            </div>

            {/* The place is on the line below, so a generated title omits it here. */}
            <h1 className="display-lg mt-5 max-w-[18ch] text-ink">{fmt.title(listing, { short: true })}</h1>

            <div className="mt-6 flex flex-wrap items-end justify-between gap-6">
              <p className="label text-cocoa">{fmt.districtFirstLine(listing)}</p>
              <div className="text-right">
                <p className="price price-lg text-ink">{price}</p>
                {priceAlt && <p className="label mt-2 text-espresso/60">{priceAlt}</p>}
              </div>
            </div>
          </header>
        </div>

        <div className="shell grid gap-14 pb-[var(--spacing-inventory)] pt-12 lg:grid-cols-[1fr_21rem] lg:gap-20">
          {/* main column */}
          <div className="min-w-0">
            {/* The headline numbers, large, with their icons. */}
            {highlights.length > 0 && (
              <dl className={`grid grid-cols-2 gap-3 sm:gap-4 ${highlights.length >= 4 ? "lg:grid-cols-4" : highlights.length === 3 ? "lg:grid-cols-3" : ""}`}>
                {highlights.map((h) => (
                  <div key={h.icon} data-reveal="up" className="card flex flex-col gap-4 p-5 sm:p-6">
                    <span className="flex h-12 w-12 items-center justify-center rounded-full border border-gold/35 bg-gold/[0.08] text-gold">
                      <FactIcon name={h.icon} size={22} />
                    </span>
                    <div>
                      <dd className="font-display text-[1.65rem] leading-none text-ink sm:text-[1.9rem]">{h.value}</dd>
                      <dt className="label mt-2 text-espresso/55">{h.label}</dt>
                    </div>
                  </div>
                ))}
              </dl>
            )}

            {/* Every other known fact: an icon, its name and its value. */}
            {facts.length > 0 && (
              <section className="mt-12">
                <h2 className="label text-espresso/50">{dict.details.title}</h2>
                <dl className="mt-5 grid gap-x-8 sm:grid-cols-2">
                  {facts.map((f) => (
                    <div key={f.label} className="flex items-center gap-4 border-b border-espresso/10 py-4">
                      <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full border border-gold/30 text-gold">
                        <FactIcon name={f.icon} size={19} />
                      </span>
                      <dt className="label flex-1 text-espresso/55">{f.label}</dt>
                      <dd className="text-right text-[0.98rem] text-ink">{f.value}</dd>
                    </div>
                  ))}
                </dl>
              </section>
            )}

            {/* Phone: the agent's contact card sits right after the facts, before the long text. */}
            <ContactPanel listing={listing} inquiry={inquiry} tone="light" className="mt-10 lg:hidden" />

            {listing.description.length > 0 && (
              <section className="mt-12">
                <div className="max-w-[62ch] space-y-5">
                  {listing.description.map((para, i) => (
                    <p key={i} data-reveal="up" className="text-[0.98rem] font-light leading-relaxed text-espresso/85">
                      {para}
                    </p>
                  ))}
                </div>
              </section>
            )}

            {features.length > 0 && (
              <section className="mt-14">
                <h2 className="label text-espresso/50">{dict.details.amenities}</h2>
                <ul className="mt-6 flex flex-wrap gap-2.5">
                  {features.map((f) => (
                    <li key={f.code} className="flex items-center gap-2.5 rounded-full border border-espresso/12 bg-ivory-2/60 py-2 pl-2.5 pr-4 text-[0.88rem] text-espresso/85">
                      <span className="flex h-7 w-7 items-center justify-center rounded-full bg-gold/10 text-gold">
                        <FactIcon name={f.code} size={16} />
                      </span>
                      {f.label}
                    </li>
                  ))}
                </ul>
              </section>
            )}

            <section className="mt-14 max-w-xl">
              <h2 className="label text-espresso/50">{dict.property.location}</h2>
              {listing.map && (
                <div className="mt-6">
                  <YerevanMap
                    selected={listing.map.district}
                    pins={[{ slug: listing.slug, map: listing.map }]}
                    activeSlug={listing.slug}
                  />
                </div>
              )}
              <p className={`label text-cocoa ${listing.map ? "mt-3" : "mt-6"}`}>
                {fmt.place(listing)}
              </p>
            </section>
          </div>

          <ContactPanel listing={listing} inquiry={inquiry} tone="light" className="hidden lg:block" />
        </div>

        {/* more */}
        {related.length > 0 && (
          <section className="shell border-t border-espresso/12 py-[var(--spacing-inventory)]">
            <div className="flex flex-wrap items-end justify-between gap-6">
              <h2 className="display-sm text-ink">{dict.property.similar}</h2>
              <ArrowLink href={similarHref} tone="ink">{dict.property.similarAll}</ArrowLink>
            </div>

            <ul className="mt-10 grid gap-5 sm:grid-cols-2 sm:gap-6 lg:grid-cols-3">
              {related.slice(0, 6).map((p) => (
                <li key={p.slug} className="flex">
                  <PropertyCard listing={p} sizes="(max-width: 640px) 100vw, (max-width: 1024px) 50vw, 30vw" />
                </li>
              ))}
            </ul>
          </section>
        )}
      </div>

      <StickyContactBar listing={inquiry} price={price} agent={listing.agent} />
    </article>
  );
}
