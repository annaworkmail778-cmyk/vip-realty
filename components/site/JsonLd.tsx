import { serializeJsonLd } from "@/lib/site/structured-data";

/** Structured data for search engines; renders nothing visible. */
export function JsonLd({ data }: { data: Record<string, unknown> }) {
  return <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: serializeJsonLd(data) }} />;
}
