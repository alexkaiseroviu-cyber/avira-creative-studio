import { describe, expect, it } from "vitest";
import { AVIRA_FONT_CATALOG, AVIRA_FONT_COUNT, getAviraFontStyle } from "../constants/font-catalog";

describe("A.V.I.R.A. font catalog", () => {
  it("registers all 100 branded styles", () => {
    expect(AVIRA_FONT_COUNT).toBe(100);
    expect(new Set(AVIRA_FONT_CATALOG.map((font) => font.id)).size).toBe(100);
    expect(new Set(AVIRA_FONT_CATALOG.map((font) => font.category))).toEqual(new Set(["display", "editorial", "utility", "mono"]));
  });

  it("resolves each catalog style to a usable React Native text style", () => {
    for (const font of AVIRA_FONT_CATALOG) {
      const style = getAviraFontStyle(font.id);
      expect(style.fontFamily).toBeTruthy();
      expect(style.fontSize).toBeGreaterThan(0);
      expect(style.lineHeight).toBeGreaterThan(0);
    }
  });
});
