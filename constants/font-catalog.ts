export type AviraFontCategory = "display" | "editorial" | "utility" | "mono";
export type AviraFontFamily = "AVIRADisplayPrototype" | "AVIRAStudioSansPrototype" | "system" | "mono";
export type AviraFontWeight = "400" | "500" | "700" | "800";
export type AviraFontStyle = "normal" | "italic";
export type AviraTextStyle = { fontFamily: string; fontSize: number; lineHeight: number; fontWeight: AviraFontWeight; letterSpacing: number; fontStyle: AviraFontStyle };

export type AviraFontDefinition = {
  id: string;
  name: string;
  category: AviraFontCategory;
  family: AviraFontFamily;
  weight: AviraFontWeight;
  size: number;
  lineHeight: number;
  tracking: number;
  style: AviraFontStyle;
};

const displayNames = ["Apex", "Arc", "Axis", "Beacon", "Blackline", "Carbon", "Cinematic", "Cipher", "Coda", "Contour", "Crown", "Delta", "Drift", "Eclipse", "Flux", "Frame", "Halo", "Index", "Lumen", "Monument", "Orbit", "Pulse", "Signal", "Vector", "Zenith"];
const editorialNames = ["Aperture", "Archive", "Canvas", "Chapter", "Contour Serif", "Current", "Draft", "Ember", "Gallery", "Grain", "Heritage", "Ink", "Journal", "Ledger", "Manifest", "Muse", "Negative", "Outline", "Paper", "Platinum", "Proof", "Raw", "Still", "Studio", "Vellum"];
const utilityNames = ["Anchor", "Array", "Bracket", "Caption", "Command", "Control", "Cursor", "Datum", "Detail", "Edit", "Field", "Focus", "Grid", "Guide", "Label", "Layer", "Measure", "Module", "Node", "Panel", "Pixel", "Range", "Scale", "Track", "Trim"];
const monoNames = ["Bit", "Byte", "Clock", "Code", "Console", "Coordinate", "Data", "Debug", "Framecode", "Hash", "Hex", "Key", "Log", "Marker", "Matrix", "Metric", "Offset", "Packet", "Proxy", "Render", "Scope", "Stream", "Sync", "Token", "Trace"];

function makeFont(id: string, name: string, category: AviraFontCategory, index: number): AviraFontDefinition {
  const isMono = category === "mono";
  const isDisplay = category === "display";
  return {
    id,
    name,
    category,
    family: isMono ? "mono" : isDisplay ? "AVIRADisplayPrototype" : "AVIRAStudioSansPrototype",
    weight: isMono ? "500" : index % 4 === 0 ? "800" : index % 2 === 0 ? "700" : "400",
    size: isDisplay ? 36 - (index % 5) * 2 : category === "editorial" ? 18 - (index % 3) : isMono ? 12 : 13,
    lineHeight: isDisplay ? 40 - (index % 4) * 2 : category === "editorial" ? 25 : isMono ? 16 : 19,
    tracking: isMono ? 0.2 : isDisplay ? -0.5 + (index % 4) * 0.15 : (index % 5) * 0.12,
    style: category === "editorial" && index % 7 === 0 ? "italic" : "normal",
  };
}

function buildCatalog(): AviraFontDefinition[] {
  const groups: [AviraFontCategory, string[]][] = [
    ["display", displayNames],
    ["editorial", editorialNames],
    ["utility", utilityNames],
    ["mono", monoNames],
  ];
  return groups.flatMap(([category, names]) => names.map((name, index) => makeFont(`${category}-${String(index + 1).padStart(2, "0")}`, `AVIRA ${name}`, category, index)));
}

/** The complete 100-style AVIRA typography catalog. */
export const AVIRA_FONT_CATALOG = buildCatalog();

export const AVIRA_FONT_COUNT = AVIRA_FONT_CATALOG.length;

export const AVIRA_PLATFORM_MONO = "monospace";

export function getAviraFont(id: string): AviraFontDefinition {
  return AVIRA_FONT_CATALOG.find((font) => font.id === id) ?? AVIRA_FONT_CATALOG[0];
}

export function getAviraFontFamily(font: AviraFontDefinition): string {
  if (font.family === "mono") return AVIRA_PLATFORM_MONO;
  if (font.family === "system") return "system-ui";
  return font.family;
}

export function getAviraFontStyle(id: string): AviraTextStyle {
  const font = getAviraFont(id);
  return {
    fontFamily: getAviraFontFamily(font),
    fontSize: font.size,
    lineHeight: font.lineHeight,
    fontWeight: font.weight,
    letterSpacing: font.tracking,
    fontStyle: font.style,
  };
}
