import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const brandSource = readFileSync(new URL("../components/avira-brand.tsx", import.meta.url), "utf8");
const typographySource = readFileSync(new URL("../constants/typography.ts", import.meta.url), "utf8");
const darkroomSource = readFileSync(new URL("../constants/darkroom.ts", import.meta.url), "utf8");

describe("Avira geometric A mark", () => {
  it("renders the sliced tapered A split at the slice with an evenodd counter hole, no gradients", () => {
    const microMark = brandSource.slice(brandSource.indexOf("export function AviraMicroMark"), brandSource.indexOf("export type AviraCreativeSector"));
    expect(microMark).toContain('d="M26.5 9H37.5L49.14 39.6H14.86Z M32 28L38.2 37H25.8Z"');
    expect(microMark).toContain('fillRule="evenodd"');
    expect(microMark).toContain('d="M13.98 41.9H50.02L55 55H43.5L38.81 44H25.19L20.5 55H9Z"');
    expect(microMark).not.toContain("LinearGradient");
    expect(microMark).not.toContain("prism");
    expect(microMark).not.toContain("strokeWidth");
  });

  it("retires the teal metallic wordmark treatment", () => {
    expect(brandSource).not.toContain("#0F5961");
    expect(brandSource).not.toContain("#0D7C7D");
    expect(brandSource).not.toContain("AVIRADisplayPrototype");
  });

  it("keeps the sector mark on the same plain A geometry", () => {
    const sectorMark = brandSource.slice(brandSource.indexOf("export function AviraSectorMark"), brandSource.indexOf("export function AviraWordmark"));
    expect(sectorMark).toContain('d="M26.5 9H37.5L49.14 39.6H14.86Z M32 28L38.2 37H25.8Z"');
    expect(sectorMark).toContain('fillRule="evenodd"');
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
