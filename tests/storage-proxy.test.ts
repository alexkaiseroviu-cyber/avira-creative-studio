import { describe, expect, it } from "vitest";
import { isSafeStorageKey } from "../server/_core/storageProxy";

describe("storage proxy key validation", () => {
  it("accepts ordinary nested object keys", () => {
    expect(isSafeStorageKey("generated/avira-image_123.png")).toBe(true);
    expect(isSafeStorageKey("users/42/projects/intro.mp4")).toBe(true);
  });

  it("rejects empty, absolute, traversal, and malformed keys", () => {
    for (const key of ["", "/private/file.png", "../secrets", "users/../secrets", "users//file.png", "users\\file.png", "users/./file.png", "x".repeat(1025)]) {
      expect(isSafeStorageKey(key)).toBe(false);
    }
  });
});
