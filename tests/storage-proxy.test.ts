import { describe, expect, it } from "vitest";
import { isSafeStorageKey } from "../server/_core/storageProxy";
import { isUserStorageKey, userStorageKey, userStoragePrefix } from "../server/_core/storageOwnership";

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

describe("storage object ownership", () => {
  it("creates deterministic, isolated per-user object prefixes", () => {
    const aliceKey = userStorageKey("alice-open-id", "projects/cover.png");
    const bobKey = userStorageKey("bob-open-id", "projects/cover.png");
    expect(aliceKey).toBe(`${userStoragePrefix("alice-open-id")}projects/cover.png`);
    expect(aliceKey).not.toBe(bobKey);
    expect(isUserStorageKey("alice-open-id", aliceKey)).toBe(true);
    expect(isUserStorageKey("bob-open-id", aliceKey)).toBe(false);
  });

  it("rejects legacy unscoped keys and unsafe relative object paths", () => {
    expect(isUserStorageKey("alice-open-id", "generated/cover.png")).toBe(false);
    for (const key of ["/absolute.png", "../secret.png", "nested/../secret.png", "nested//empty.png", "nested\\secret.png", "x".repeat(901)]) {
      expect(() => userStorageKey("alice-open-id", key)).toThrow("Invalid user storage key");
    }
    expect(() => userStorageKey("cron_job", "project/file.png")).toThrow("regular authenticated user");
  });
});
