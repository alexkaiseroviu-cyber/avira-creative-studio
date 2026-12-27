import type { Express } from "express";
import { currentSessionCookie } from "./cookies";
import { ENV } from "./env";
import { sdk } from "./sdk";
import { isUserStorageKey } from "./storageOwnership";

export function isSafeStorageKey(key: string): boolean {
  if (!key || key.length > 1024 || key.startsWith("/") || key.includes("\\") || key.includes("\0")) return false;
  const segments = key.split("/");
  return segments.every((segment) => segment.length > 0 && segment !== "." && segment !== "..");
}

export function registerStorageProxy(app: Express) {
  app.get("/manus-storage/*", async (req, res) => {
    // Express 5 exposes a named wildcard ("/manus-storage/*") as a string[]
    // of path segments under params[0]; older typings exposed a string.
    const wildcard = (req.params as Record<string, string | string[] | undefined>)[0];
    const key = Array.isArray(wildcard) ? wildcard.join("/") : wildcard;
    if (!key || !isSafeStorageKey(key)) {
      res.status(400).send("Invalid storage key");
      return;
    }

    const authorization = req.headers.authorization;
    const bearerToken = typeof authorization === "string" && authorization.startsWith("Bearer ")
      ? authorization.slice("Bearer ".length).trim()
      : undefined;
    const session = await sdk.verifySession(bearerToken || currentSessionCookie(req));
    if (!session || !ENV.appId || session.appId !== ENV.appId || session.openId.startsWith("cron_")) {
      res.status(401).send("Authentication required");
      return;
    }

    if (!isUserStorageKey(session.openId, key)) {
      res.status(403).send("Storage object not found");
      return;
    }

    if (!ENV.forgeApiUrl || !ENV.forgeApiKey) {
      res.status(500).send("Storage proxy not configured");
      return;
    }

    try {
      const forgeUrl = new URL(
        "v1/storage/presign/get",
        ENV.forgeApiUrl.replace(/\/+$/, "") + "/",
      );
      forgeUrl.searchParams.set("path", key);

      const forgeResp = await fetch(forgeUrl, {
        headers: { Authorization: `Bearer ${ENV.forgeApiKey}` },
      });

      if (!forgeResp.ok) {
        await forgeResp.body?.cancel().catch(() => undefined);
        console.error("[StorageProxy] forge request failed");
        res.status(502).send("Storage backend error");
        return;
      }

      const result = await forgeResp.json() as { url?: unknown };
      if (typeof result.url !== "string") {
        res.status(502).send("Empty signed URL from backend");
        return;
      }
      const signedUrl = new URL(result.url);
      if (signedUrl.protocol !== "https:") {
        res.status(502).send("Storage backend returned an invalid signed URL");
        return;
      }

      res.set("Cache-Control", "private, no-store");
      res.redirect(307, signedUrl.toString());
    } catch {
      console.error("[StorageProxy] failed");
      res.status(502).send("Storage proxy error");
    }
  });
}
