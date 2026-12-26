// schema.org data: only public facts, safe to embed. Run: npm run test:listings
import { test } from "node:test";
import assert from "node:assert/strict";
import { hy } from "../i18n/dictionaries/hy.ts";
import { createFormat } from "../listings/format.ts";
import { agencyJsonLd, listingJsonLd, serializeJsonLd } from "./structured-data.ts";

const fmt = createFormat("hy", hy);
const details = { livingArea: null, ceiling: null, buildingType: null, newBuilding: true, elevator: null, furnished: null,
  appliances: null, renovated: true, openBalconies: null, closedBalconies: null, garage: null, basement: null, storage: null };
const listing = {
  slug: "x-1", name: "3-room apartment for sale in Avan, Yerevan", propertyType: "apartment", transactionIntent: "buy",
  intent: "buy", rooms: 3, bedrooms: null, area: 72, landArea: null, districtLabel: "Avan", city: "Yerevan", country: "AM",
  price: 95000, currency: "USD", period: null, floor: "5 of 9", details, publishedAt: "2026-12-26T10:00:00Z",
  media: { cover: null, images: [{ url: "https://img/1.jpg", alt: "", width: null, height: null }] },
};
const options = { origin: "https://example.am", locale: "hy", description: "d", labels: { home: "h", index: "i" }, brandName: "B" };

test("a listing is described with its price, size and district", () => {
  const [page, crumbs] = listingJsonLd(listing, fmt, options)["@graph"];
  assert.equal(page.url, "https://example.am/properties/x-1");
  assert.equal(page.offers.price, 95000);
  assert.equal(page.offers.priceCurrency, "USD");
  assert.equal(page.mainEntity["@type"], "Apartment");
  assert.equal(page.mainEntity.floorSize.value, 72);
  assert.equal(page.mainEntity.address.addressLocality, "Ավան, Երևան");
  assert.deepEqual(crumbs.itemListElement.map((x) => x.item), [
    "https://example.am/", "https://example.am/properties", "https://example.am/yerevan/avan", undefined]);
  const [ru] = listingJsonLd(listing, fmt, { ...options, locale: "ru" })["@graph"];
  assert.equal(ru.url, "https://example.am/ru/properties/x-1");
});

test("unknown facts are left out and a rental carries its period", () => {
  const [page] = listingJsonLd({ ...listing, area: null, rooms: null, transactionIntent: "rent", period: "month" }, fmt, options)["@graph"];
  assert.equal("floorSize" in page.mainEntity, false);
  assert.equal("numberOfRooms" in page.mainEntity, false);
  assert.equal(page.offers.priceSpecification.unitCode, "MON");
  assert.match(page.offers.businessFunction, /LeaseOut$/);
});

test("a street address never appears, and markup in a title cannot close the script", () => {
  const html = serializeJsonLd(listingJsonLd({ ...listing, address: "Secret 5", name: "Բն </script><b>" }, fmt, options));
  assert.equal(html.includes("Secret"), false);
  assert.equal(html.includes("<"), false);
  assert.equal(JSON.parse(html)["@graph"][0].name, "Բն </script><b>");
});

test("the agency lists only the contact details it has", () => {
  const base = { brandName: "B", legalName: "B", phone: null, email: null, officeAddress: null };
  const a = agencyJsonLd(base, "https://example.am", [], "/l.jpg");
  assert.equal("telephone" in a || "email" in a || "sameAs" in a || "legalName" in a, false);
  assert.equal(agencyJsonLd({ ...base, phone: "+37410000000" }, "https://example.am", ["https://s"], "/l.jpg").telephone, "+37410000000");
});

test("the search description reads as a sentence with the main facts", () => {
  const text = fmt.metaDescription(listing);
  assert.match(text, /^Վաճառվում է 3 սենյականոց բնակարան, Ավան, Երևան։ 95.000.\$։ 72 քմ, /);
  assert.ok(text.length < 200, text);
});
