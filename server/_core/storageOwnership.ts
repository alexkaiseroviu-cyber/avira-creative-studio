/**
 * Storage objects are partitioned by the authenticated OAuth subject.
 * Base64url keeps the subject out of path syntax while remaining deterministic.
 */
export function userStoragePrefix(openId: string): string {
  if (!openId || openId.startsWith("cron_")) {
    throw new Error("A regular authenticated user is required for storage access");
  }
  return `users/${Buffer.from(openId, "utf8").toString("base64url")}/`;
}

export function userStorageKey(openId: string, relativeKey: string): string {
  if (
    !relativeKey ||
    relativeKey.length > 900 ||
    relativeKey.startsWith("/") ||
    relativeKey.includes("\\\\") ||
    relativeKey.includes("\\0")
  ) {
    throw new Error("Invalid user storage key");
  }
  const segments = relativeKey.split("/");
  if (segments.some((segment) => !segment || segment === "." || segment === "..")) {
    throw new Error("Invalid user storage key");
  }
  return `${userStoragePrefix(openId)}${relativeKey}`;
}

export function isUserStorageKey(openId: string, key: string): boolean {
  try {
    return key.startsWith(userStoragePrefix(openId)) && key.length > userStoragePrefix(openId).length;
  } catch {
    return false;
  }
}
