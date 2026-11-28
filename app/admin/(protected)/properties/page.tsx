import Link from "next/link";
import { DataNotice, EmptyState, ListingStatusPill, PageHeader, ReviewStatusPill, StatCard } from "@/components/admin/pieces";
import { BLOCKER_LABELS, REQUIRED_FIELD_LABELS, label } from "@/lib/admin/labels";
import { getAdminT } from "@/lib/admin/i18n.server";
import { code, type AdminT } from "@/lib/admin/i18n";
import {
  ADMIN_DISTRICTS, ADMIN_PROPERTY_TYPES, BUILDING_TYPES, FLAG_FILTERS, QUEUE_FILTERS, countReviewQueue, hasActiveFilters,
  listReviewQueue, parseListingFilters, type FlagFilter, type ListingFilters, type QueueFilter,
} from "@/lib/admin/properties";

export const dynamic = "force-dynamic";

type Search = Record<string, string | string[] | undefined>;

const FILTER_LABEL: Record<QueueFilter, string> = {
  review: "Pending review",
  waiting: "Waiting for the agent",
  approved: "Draft · approved",
  rejected: "Draft · rejected",
  published: "Published",
  paused: "Paused",
  sold: "Sold",
  rented: "Rented",
  archived: "Archived",
  all: "All",
};

const FLAG_LABEL: Record<FlagFilter, string> = {
  is_new_building: "New building",
  is_renovated: "Renovated",
  is_furnished: "Furniture",
  has_appliances: "Appliances",
  has_elevator: "Elevator",
  has_balcony: "Balcony",
  has_garage: "Garage",
  has_basement: "Basement",
  has_storage_room: "Storage room",
};

const date = (dl: string, iso: string | null) =>
  iso ? new Intl.DateTimeFormat(dl, { day: "2-digit", month: "short", year: "numeric", timeZone: "Asia/Yerevan" }).format(new Date(iso)) : "—";

const price = (t: AdminT, value: number | null, currency: string | null, period: string | null) => {
  if (value === null || !currency) return "—";
  const amount = new Intl.NumberFormat("en-US", { style: "currency", currency, maximumFractionDigits: 0 }).format(value);
  return period ? `${amount} / ${code(t, period)}` : amount;
};

const usd = (value: number | null) =>
  value === null ? null : "≈ " + new Intl.NumberFormat("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 0 }).format(value);

const input = "mt-1.5 w-full border border-ivory/15 bg-ink px-3 py-2 text-[0.85rem] text-ivory outline-none focus:border-champagne";

function Range({ t, label: l, min, max, nameMin, nameMax }: {
  t: AdminT; label: string; min: number | null; max: number | null; nameMin: string; nameMax: string;
}) {
  return (
    <div>
      <span className="label text-ivory/40">{t(l)}</span>
      <div className="flex gap-2">
        <input name={nameMin} defaultValue={min ?? ""} inputMode="numeric" placeholder={t("from")} className={input} />
        <input name={nameMax} defaultValue={max ?? ""} inputMode="numeric" placeholder={t("to")} className={input} />
      </div>
    </div>
  );
}

function Choice({ t, name, label: l, value, options }: {
  t: AdminT; name: string; label: string; value: string | null; options: { value: string; label: string }[];
}) {
  return (
    <label className="block">
      <span className="label text-ivory/40">{t(l)}</span>
      <select name={name} defaultValue={value ?? ""} className={input}>
        <option value="">{t("Any")}</option>
        {options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
      </select>
    </label>
  );
}

/* Find listings for a client: every required fact is a filter. GET form, so a search can be bookmarked or shared. */
function FilterPanel({ t, filter, f }: { t: AdminT; filter: QueueFilter; f: ListingFilters }) {
  const active = hasActiveFilters(f);
  const yesNo = [{ value: "yes", label: t("Yes") }, { value: "no", label: t("No") }];
  return (
    <details open={active} className="mt-8 border border-ivory/12 bg-ivory/[0.02]">
      <summary className="label cursor-pointer select-none px-5 py-4 text-ivory/70 hover:text-champagne">
        {t("Find listings for a client")}{active ? ` · ${t("filters on")}` : ""}
      </summary>
      <form method="get" className="grid gap-4 border-t border-ivory/10 p-5 sm:grid-cols-2 lg:grid-cols-4">
        <input type="hidden" name="status" value={filter} />
        <label className="block sm:col-span-2">
          <span className="label text-ivory/40">{t("Search (title, reference, agent)")}</span>
          <input name="q" defaultValue={f.q ?? ""} className={input} />
        </label>
        <Choice t={t} name="intent" label="Sale / rent" value={f.intent}
                options={[{ value: "buy", label: code(t, "buy") }, { value: "rent", label: code(t, "rent") }]} />
        <Choice t={t} name="type" label="Property type" value={f.type}
                options={ADMIN_PROPERTY_TYPES.map((v) => ({ value: v, label: code(t, v) }))} />
        <Choice t={t} name="district" label="District" value={f.district}
                options={ADMIN_DISTRICTS.map((v) => ({ value: v, label: t(v) }))} />
        <Range t={t} label="Price, USD" min={f.priceMin} max={f.priceMax} nameMin="price_min" nameMax="price_max" />
        <Range t={t} label="Rooms" min={f.roomsMin} max={f.roomsMax} nameMin="rooms_min" nameMax="rooms_max" />
        <Range t={t} label="Total area, m²" min={f.areaMin} max={f.areaMax} nameMin="area_min" nameMax="area_max" />
        <Range t={t} label="Floor" min={f.floorMin} max={f.floorMax} nameMin="floor_min" nameMax="floor_max" />
        <Choice t={t} name="building" label="Stone / panel / monolith" value={f.building}
                options={BUILDING_TYPES.map((v) => ({ value: v, label: code(t, "building_" + v) }))} />
        {FLAG_FILTERS.map((k) => (
          <Choice key={k} t={t} name={k} label={FLAG_LABEL[k]} value={f.flags[k] === undefined ? null : f.flags[k] ? "yes" : "no"}
                  options={yesNo} />
        ))}
        <div className="flex items-end gap-3 sm:col-span-2 lg:col-span-4">
          <button type="submit" className="label bg-ivory px-5 py-2.5 text-ink hover:bg-champagne">{t("Search")}</button>
          {active && (
            <Link href={`/admin/properties?status=${filter}`} className="label link-underline text-ivory/50">{t("Clear filters")}</Link>
          )}
          <p className="label ml-auto text-ivory/30">{t("Prices in other currencies are compared in dollars at the Central Bank rate.")}</p>
        </div>
      </form>
    </details>
  );
}

/* Review queue: drafts waiting for a decision first, then every lifecycle state. */
export default async function AdminPropertiesPage({ searchParams }: { searchParams: Promise<Search> }) {
  const sp = await searchParams;
  const raw = Array.isArray(sp.status) ? sp.status[0] : sp.status;
  const filter: QueueFilter = (QUEUE_FILTERS as readonly string[]).includes(raw ?? "") ? (raw as QueueFilter) : "review";
  const f = parseListingFilters(sp);

  const [rows, counts, { t, dateLocale }] = await Promise.all([listReviewQueue(filter, f), countReviewQueue(), getAdminT()]);

  return (
    <div>
      <PageHeader
        title={t("Listings")}
        subtitle={t("Complete WhatsApp listings are published automatically. Incomplete ones wait for the agent's answer in Telegram. Only published listings are on the website.")}
      />

      {!rows.ok ? (
        <DataNotice reason={rows.reason === "unconfigured" ? "unconfigured" : "unavailable"} />
      ) : (
        <>
          {counts.ok && (
            <div className="mt-8 grid grid-cols-2 gap-3 sm:grid-cols-5 xl:grid-cols-10">
              {QUEUE_FILTERS.map((q) => (
                <StatCard
                  key={q}
                  value={counts.data[q]}
                  label={t(FILTER_LABEL[q])}
                  tone={q === "review" || q === "waiting" ? "accent" : q === "archived" ? "muted" : "default"}
                  href={`/admin/properties?status=${q}`}
                  active={filter === q}
                />
              ))}
            </div>
          )}

          <FilterPanel t={t} filter={filter} f={f} />

          <div className="mt-8 overflow-x-auto">
            <table className="w-full min-w-[78rem] border-collapse text-left">
              <thead>
                <tr className="border-b border-ivory/15">
                  {["Listing", "Status", "Intent · Type", "Price", "Location", "Agent · Agency", "Facts", "Photos", "Publishable", "Created"].map((h) => (
                    <th key={h} className="label py-3 pr-4 font-normal text-ivory/35">{t(h)}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.data.length === 0 ? (
                  <tr>
                    <td colSpan={10}>
                      <EmptyState>
                        {hasActiveFilters(f)
                          ? t("No listings match these filters.")
                          : filter === "review" ? t("Nothing waiting for review.") : t("No listings in “{filter}”.", { filter: t(FILTER_LABEL[filter]) })}
                      </EmptyState>
                    </td>
                  </tr>
                ) : (
                  rows.data.map((p) => {
                    const pending = (p.mediaCounts.received ?? 0) + (p.mediaCounts.downloading ?? 0) + (p.mediaCounts.downloaded ?? 0)
                      + (p.mediaCounts.validating ?? 0) + (p.mediaCounts.attaching ?? 0) + (p.mediaCounts.uploaded ?? 0);
                    const problems = (p.mediaCounts.rejected ?? 0) + (p.mediaCounts.failed ?? 0) + (p.mediaCounts.expired ?? 0);
                    const facts = [
                      p.rooms !== null ? t("{n} rooms", { n: p.rooms }) : null,
                      p.areaSqm !== null ? `${p.areaSqm} m²` : null,
                      p.floor !== null ? (p.totalFloors !== null ? `${p.floor}/${p.totalFloors}` : String(p.floor)) : null,
                      p.facts.buildingType ? code(t, "building_" + p.facts.buildingType) : null,
                      p.facts.isRenovated === true ? t("Renovated") : null,
                      p.facts.isFurnished === true ? t("Furniture") : null,
                    ].filter(Boolean);
                    const waiting = p.listingStatus === "draft" && p.infoRequest?.status === "open";
                    return (
                      <tr key={p.id} className="border-b border-ivory/10 align-top transition-colors duration-300 hover:bg-ivory/[0.03]">
                        <td className="py-3.5 pr-4">
                          <Link href={`/admin/properties/${p.id}`} className="link-underline text-[0.95rem] text-ivory">
                            {p.title ?? <span className="text-ivory/40">{t("Untitled draft")}</span>}
                          </Link>
                          <p className="label mt-1 text-ivory/35">{p.slug}</p>
                        </td>
                        <td className="space-y-1.5 py-3.5 pr-4">
                          <ListingStatusPill status={p.listingStatus} />
                          <div><ReviewStatusPill status={p.reviewStatus} /></div>
                        </td>
                        <td className="label py-3.5 pr-4 text-ivory/70">{code(t, p.intent)} · {code(t, p.propertyType)}</td>
                        <td className="label py-3.5 pr-4 text-champagne">
                          {price(t, p.price, p.currency, p.pricePeriod)}
                          {p.currency !== "USD" && usd(p.priceUsd) && <p className="mt-1 text-ivory/40">{usd(p.priceUsd)}</p>}
                        </td>
                        <td className="label py-3.5 pr-4 text-ivory/70">{[p.district, p.city].filter(Boolean).join(", ") || "—"}</td>
                        <td className="label py-3.5 pr-4 text-ivory/70">
                          {p.agentName ?? "—"}{p.agentActive === false ? ` (${t("inactive")})` : ""}
                          <p className="mt-1 text-ivory/40">{p.agencyName ?? t("no agency")}</p>
                        </td>
                        <td className="label py-3.5 pr-4 text-ivory/70">{facts.join(" · ") || "—"}</td>
                        <td className="label py-3.5 pr-4 text-ivory/70">
                          {p.imageCount}
                          {pending > 0 && <p className="mt-1 text-ivory/45">{t("{n} processing", { n: pending })}</p>}
                          {problems > 0 && <p className="mt-1 text-champagne">{t("{n} problem(s)", { n: problems })}</p>}
                        </td>
                        <td className="label py-3.5 pr-4">
                          {p.listingStatus === "published" ? (
                            <span className="text-ivory/40">{t("live")}</span>
                          ) : waiting ? (
                            <span className="text-champagne" title={p.missingFields.map((m) => t(label(REQUIRED_FIELD_LABELS, m))).join("; ")}>
                              {t("Waiting for the agent")}
                              <span className="mt-1 block text-ivory/45">{t("{n} missing", { n: p.missingFields.length })}</span>
                            </span>
                          ) : p.publication.publishable ? (
                            <span className="text-champagne">{t("Ready")}</span>
                          ) : (
                            <span className="text-ivory/55" title={p.publication.blockers.map((b) => t(label(BLOCKER_LABELS, b))).join("; ")}>
                              {t(label(BLOCKER_LABELS, p.publication.blockers[0]))}
                              {p.publication.blockers.length > 1 ? ` +${p.publication.blockers.length - 1}` : ""}
                            </span>
                          )}
                        </td>
                        <td className="label py-3.5 pr-4 text-ivory/50">{date(dateLocale, p.createdAt)}</td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
        </>
      )}
    </div>
  );
}
