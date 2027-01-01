import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const brandSource = readFileSync(new URL("../components/avira-brand.tsx", import.meta.url), "utf8");
const typographySource = readFileSync(new URL("../constants/typography.ts", import.meta.url), "utf8");
const darkroomSource = readFileSync(new URL("../constants/darkroom.ts", import.meta.url), "utf8");

describe("Avira geometric A mark", () => {
  it("renders the single-stroke A with one crossbar and no gradients in the micro mark", () => {
    const microMark = brandSource.slice(brandSource.indexOf("export function AviraMicroMark"), brandSource.indexOf("export type AviraCreativeSector"));
    expect(microMark).toContain('d="M12 54 32 10 52 54"');
    expect(microMark).toContain('d="M20.5 38H43.5"');
    expect(microMark).not.toContain("LinearGradient");
    expect(microMark).not.toContain("prism");
  });

  it("retires the teal metallic wordmark treatment", () => {
    expect(brandSource).not.toContain("#0F5961");
    expect(brandSource).not.toContain("#0D7C7D");
    expect(brandSource).not.toContain("AVIRADisplayPrototype");
  });

  it("keeps the sector mark on the same plain A geometry", () => {
    const sectorMark = brandSource.slice(brandSource.indexOf("export function AviraSectorMark"), brandSource.indexOf("export function AviraWordmark"));
    expect(sectorMark).toContain('d="M12 54 32 10 52 54"');
    expect(sectorMark).not.toContain("url(#avira-sector");
  });
});

describe("Native typography and contrast tokens", () => {
  it("resolves the app type system to the iOS system face, not prototype fonts", () => {
    expect(typographySource).toContain('ios: "System"');
    expect(typographySource).not.toContain("AVIRAStudioSansPrototype");
    expect(typographySource).not.toContain("AVIRADisplayPrototype");
  });

  it("keeps faint text at the accessible #98989F step", () => {
    expect(darkroomSource).toContain('inkFaint: "#98989F"');
    expect(darkroomSource).not.toContain("#636368");
    expect(brandSource).not.toContain("#636368");
  });
});
