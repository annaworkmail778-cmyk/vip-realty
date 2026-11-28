/* ----------------------------------------------------------------------------
   The website shows the city, the district and the street, but never the
   house, building or apartment number. Agents write the full address into the
   listing text ("📍Երևան, Բաղյան փողոց 3զ", "ул. Малхасянц 12/4"), so on every
   address line (a 📍 line or one naming a street) the numbers are removed.
   Other lines ("Հարկ՝ 13/15", prices) are left untouched. Client-safe.
---------------------------------------------------------------------------- */

/** Street words in Armenian, Russian, English and Latin transliteration. */
const STREET = new RegExp(
  [
    "փողոց", "փող\\.", "պողոտա", "պող\\.", "նրբանցք", "նրբ\\.", "խճուղի", "թաղամաս", "զանգված",
    "улиц", "(?:^|[\\s,(])ул\\.", "(?:^|[\\s,(])ул\\s", "проспект", "(?:^|[\\s,(])пр-т", "(?:^|[\\s,(])пр\\.", "переул", "шоссе", "бульвар",
    "\\bstreet\\b", "\\bstr\\.", "\\bst\\.", "\\bavenue\\b", "\\bave\\b", "\\bblvd\\b", "\\blane\\b",
    "poxoc", "poghots", "poxots", "pox\\.", "\\bulica\\b", "\\bulitsa\\b",
  ].join("|"),
  "i",
);

/** "շենք 5", "տուն 12", "բն. 7", "д. 4", "кв. 9", "apt 3": a label followed by its number. */
const NUMBER_LABELS =
  /(^|[\s,(])(շենք|շ\.|տուն|տ\.|բնակարան|բն\.|մուտք|дом|д\.|корпус|корп\.|кв\.|квартира|building|bldg\.?|house|apt\.?|apartment|№)\s*\d[\p{L}\d/\\-]*/giu;

/** A bare house number: "25", "3զ", "12/4", "15а", "7-ա" (1–4 digits, optional letter or /part). */
const BARE_NUMBER = /(^|[\s,(])\d{1,4}(?:\s*[/\\-]\s*\d{1,4})?(?:\s*-?\s*[\p{L}](?![\p{L}]))?(?=$|[\s,.;)])/gu;

function redactLine(line: string): string {
  const isAddress = /^\s*[^\p{L}\p{N}\s]*\s*📍/u.test(line) || STREET.test(line);
  if (!isAddress) return line;
  return line
    .replace(NUMBER_LABELS, "$1")
    .replace(BARE_NUMBER, "$1")
    .replace(/\s+([,.;)])/g, "$1")
    .replace(/,\s*,/g, ",")
    .replace(/[ \t]{2,}/g, " ")
    .replace(/[,\s]+$/, "");
}

/** The description without house, building or apartment numbers. */
export function redactAddress(text: string): string {
  return text.split("\n").map(redactLine).join("\n").replace(/\n{3,}/g, "\n\n").trim();
}
