import { describe, expect, it } from "vitest";
import { AVIRA_BRAND, AVIRA_SECTOR_LABEL } from "../constants/brand";

describe("avira identity",
  () => {
    it("exposes product naming",
      () => {
        expect(AVIRA_BRAND.name).toBe("A.V.I.R.A.");
        expect(AVIRA_BRAND.product).toBe("Creative Studio");
        expect(AVIRA_BRAND.wordmark).toBe("AVIRA");
      });

    it("labels every sector",
      () => {
        expect(AVIRA_SECTOR_LABEL.photo).toBe("PHOTO");
        expect(AVIRA_SECTOR_LABEL.video).toBe("VIDEO");
        expect(AVIRA_SECTOR_LABEL.wallpaper).toBe("WALLPAPER");
      });
  });
