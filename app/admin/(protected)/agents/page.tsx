import Link from "next/link";
import { DataNotice, EmptyState, PageHeader } from "@/components/admin/pieces";
import { DismissSenderButton, LinkIdentityForm } from "@/components/admin/ManagementForms";
import { listAgencies, listAgents, listUnlinkedSenders } from "@/lib/admin/management";
import { getAdminT } from "@/lib/admin/i18n.server";

export const dynamic = "force-dynamic";

const dateTimeIn = (dl: string) => (iso: string | null) =>
  iso
    ? new Intl.DateTimeFormat(dl, {
        day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit", timeZone: "Asia/Yerevan",
      }).format(new Date(iso))
    : "—";

/** Identities are shown to the operator only; they never reach a public page. */
const mask = (value: string | null) =>
  value === null ? "—" : value.length <= 8 ? value : `${value.slice(0, 5)}…${value.slice(-4)}`;

const REASONS: Record<string, string> = {
  unknown_sender: "not registered",
  identity_conflict: "conflicts with a registered identity",
  agent_inactive: "agent is inactive",
  agency_mismatch: "wrong agency",
  agency_inactive: "agency is inactive",
  bsuid_not_registered: "user id not registered for this agent",
  lid_not_registered: "not registered",
};

/* Agents and their WhatsApp identities: the people whose submissions become listings. */
export default async function AgentsPage() {
  const [agents, agencies, unlinked, { t, dateLocale }] =
    await Promise.all([listAgents(), listAgencies(), listUnlinkedSenders(), getAdminT()]);
  const dateTime = dateTimeIn(dateLocale);

  if (!agents.ok) {
    return (
      <div>
        <PageHeader title={t("Agents")} />
        <DataNotice reason={agents.reason === "unconfigured" ? "unconfigured" : "unavailable"} />
      </div>
    );
  }
  const hasAgency = agencies.ok && agencies.data.length > 0;

  return (
    <div>
      <PageHeader title={t("Agents")} subtitle={t("The agents whose listings in the WhatsApp group become listings on the website.")}>
        {hasAgency && (
          <Link href="/admin/agents/new" className="label bg-ivory px-4 py-2.5 text-ink hover:bg-champagne">
            + {t("Add agent")}
          </Link>
        )}
      </PageHeader>

      {/* Step by step, for whoever adds the next agent. */}
      <details open={agents.data.length < 3} className="mt-8 border border-champagne/30 bg-champagne/[0.04]">
        <summary className="label cursor-pointer select-none px-5 py-4 text-champagne">{t("How to add a new agent — 5 steps")}</summary>
        <ol className="space-y-3 border-t border-champagne/20 px-5 py-5 text-[0.9rem] leading-relaxed text-ivory/80">
          {[
            t("Add the agent to the WhatsApp listings group and ask them to write any message there (for example “Hello”)."),
            t("Here, press “+ Add agent”: enter their name and the phone number to show on the website, and choose their message from the list — this links their WhatsApp. Save."),
            t("Open the agent (“Edit”), find “Their Telegram” and press “Copy link”. Send the link to the agent on WhatsApp."),
            t("The agent opens the link and presses Start in Telegram. Refresh this page: the Telegram column shows ✓."),
            t("Send the agent the rules: post the listing with photos, end it with ❗❗❗❗, and answer the bot (Reply) if it asks for missing facts."),
          ].map((step, i) => (
            <li key={i} className="flex gap-4">
              <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full border border-champagne/50 text-champagne">{i + 1}</span>
              <span className="pt-0.5">{step}</span>
            </li>
          ))}
          <li className="pt-2 text-[0.82rem] text-ivory/50">
            {t("Until steps 1–2 are done, listings from that person are ignored. Until steps 3–4 are done, the bot's questions about their listings come to the admin chat.")}
          </li>
        </ol>
      </details>

      {!hasAgency ? (
        <div className="mt-8">
          <EmptyState>{t("Create an agency first — every agent belongs to one.")}</EmptyState>
          <Link href="/admin/agency/new" className="label bg-ivory px-5 py-2.5 text-ink hover:bg-champagne">
            {t("Create an agency")}
          </Link>
        </div>
      ) : agents.data.length === 0 ? (
        <EmptyState>{t("No agents yet. Add the agents who will send listings from their WhatsApp.")}</EmptyState>
      ) : (
        <div className="mt-8 overflow-x-auto">
          <table className="w-full min-w-[52rem] border-collapse text-left">
            <thead>
              <tr className="border-b border-ivory/15">
                {["Agent", "Phone shown on listings", "WhatsApp group", "Telegram", "Listings (published)", "Last message", ""].map((h) => (
                  <th key={h} className="label py-2 pr-3 font-normal text-ivory/35">{h && t(h)}</th>
                ))}
              </tr>
            </thead>
            <tbody>
              {agents.data.map((a) => (
                <tr key={a.id} className="border-b border-ivory/10">
                  <td className="py-3 pr-3 text-[0.9rem] text-ivory/85">
                    {a.name}
                    {!a.isActive && <span className="label ml-2 text-ivory/40">{t("inactive")}</span>}
                  </td>
                  <td className="py-3 pr-3 label text-ivory/70">{a.phone ?? a.whatsappPhone ?? "—"}</td>
                  <td className="py-3 pr-3 label">
                    {a.groupIdentity
                      ? <span className="text-champagne">✓ {a.groupIdentity.profileName ?? t("Linked")}</span>
                      : <Link href={`/admin/agents/${a.id}`} className="link-underline text-ivory/70">✗ {t("Not linked")}</Link>}
                  </td>
                  <td className="py-3 pr-3 label">
                    {a.telegram.linked
                      ? <span className="text-champagne">✓ {a.telegram.username ? "@" + a.telegram.username : t("Linked")}</span>
                      : <Link href={`/admin/agents/${a.id}`} className="link-underline text-ivory/70">✗ {t("Not linked")}</Link>}
                  </td>
                  <td className="py-3 pr-3 label text-ivory/60">{a.listingCount} ({a.publishedCount})</td>
                  <td className="py-3 pr-3 label text-ivory/40">{dateTime(a.lastMessageAt)}</td>
                  <td className="py-3 text-right">
                    <Link href={`/admin/agents/${a.id}`} className="label link-underline text-champagne">{t("Edit")}</Link>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <section className="mt-14">
        <h2 className="label text-ivory/40">{t("Unrecognised senders in the WhatsApp group")}</h2>
        <p className="mt-3 max-w-[70ch] text-[0.85rem] leading-relaxed text-ivory/55">
          {t("Messages from people who are not linked to an agent yet. Nothing was created from them. If one of them is an agent, choose who it is and press Link — their listings will be processed from then on.")}
        </p>
        {!unlinked.ok ? (
          <DataNotice reason={unlinked.reason === "unconfigured" ? "unconfigured" : "unavailable"} />
        ) : unlinked.data.length === 0 ? (
          <EmptyState>{t("None.")}</EmptyState>
        ) : (
          <ul className="mt-4 divide-y divide-ivory/10 border-y border-ivory/10">
            {unlinked.data.map((s) => (
              <li key={s.messageId} className="grid gap-3 py-4 lg:grid-cols-[1fr_22rem]">
                <div className="text-[0.85rem]">
                  <p className="text-ivory/85">
                    {s.profileName ?? s.senderPhone ?? (mask(s.whatsappUserId) !== "—" ? `id ${mask(s.whatsappUserId)}` : t("unknown sender"))}
                    <span className="text-ivory/40"> · {s.agencyName} · {dateTime(s.receivedAt)}</span>
                  </p>
                  <p className="label mt-1 text-ivory/40">
                    {t(REASONS[s.reason ?? ""] ?? s.reason ?? "unattributed")} · {t("{n} message(s)", { n: s.messageCount })}
                    {s.profileName ? ` · ${t("WhatsApp profile name (not verified)")}` : ""}
                  </p>
                  {s.bodyPreview && <p className="mt-2 text-ivory/55">“{s.bodyPreview}”</p>}
                </div>
                <div className="space-y-3">
                  <LinkIdentityForm sender={s} agents={agents.data} />
                  <DismissSenderButton messageId={s.messageId} />
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}
