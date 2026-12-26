// Language prefixes and district pages. Run: npm run test:listings
import { test } from "node:test";
import assert from "node:assert/strict";
import { localizeHref, localizedPaths, splitLocale } from "../i18n/paths.ts";
import { countByDistrict, districtHref, indexableAreaPaths, isIndexable, salePriceRange } from "../listings/areas.ts";

test("a site path gets the language prefix, Armenian has none", () => {
  assert.equal(localizeHref("hy", "/properties"), "/properties");
  assert.equal(localizeHref("ru", "/"), "/ru");
  assert.equal(localizeHref("ru", "/#contact"), "/ru#contact");
  assert.equal(localizeHref("en", "/?a=1"), "/en?a=1");
  assert.equal(localizeHref("en", "/properties?type=houses"), "/en/properties?type=houses");
  assert.equal(localizeHref("ru", "/ru/properties"), "/ru/properties", "never prefixed twice");
  for (const same of ["/admin", "/admin/agents", "/api/x", "https://a.b/c", "//a.b", "#x", "tel:1", "viber://chat"]) {
    assert.equal(localizeHref("ru", same), same);
  }
  assert.deepEqual(localizedPaths("/yerevan/avan"), { hy: "/yerevan/avan", ru: "/ru/yerevan/avan", en: "/en/yerevan/avan" });
});

test("the prefix is split off and a path can never point at another host", () => {
  assert.deepEqual(splitLocale("/ru/properties/x"), { locale: "ru", path: "/properties/x" });
  assert.deepEqual(splitLocale("/en"), { locale: "en", path: "/" });
  assert.deepEqual(splitLocale("/ru/"), { locale: "ru", path: "/" });
  assert.deepEqual(splitLocale("/rush"), { locale: null, path: "/rush" });
  assert.equal(splitLocale("/ru//evil.example").path, "/evil.example");
  assert.equal(splitLocale("//evil.example").path, "/evil.example");
});

test("district pages are offered to search engines only when they have listings", () => {
  const rows = [
    ...Array(3).fill({ district: "Avan", property_type: "apartment" }), { district: "Ավան", property_type: "villa" },
    { district: "Monument", property_type: "apartment" }, { district: null, property_type: "house" },
  ];
  const counts = countByDistrict(rows);
  assert.deepEqual(counts, { avan: { total: 4, apartments: 3, houses: 1 } });
  assert.deepEqual(indexableAreaPaths(counts), ["/yerevan/avan", "/yerevan/avan/apartments"]);
  assert.equal(isIndexable(counts, "kentron"), false);
  assert.equal(districtHref("monument"), "/properties?district=monument");
});

test("the price range covers sales only and needs two prices", () => {
  const sale = (price, currency = "USD", priceUsd = null) => ({ transactionIntent: "buy", price, currency, priceUsd });
  assert.deepEqual(salePriceRange([sale(90000), sale(50000000, "AMD", 130000), { ...sale(500), transactionIntent: "rent" }]), { min: 90000, max: 130000 });
  assert.equal(salePriceRange([sale(90000)]), null);
  assert.equal(salePriceRange([]), null);
});
