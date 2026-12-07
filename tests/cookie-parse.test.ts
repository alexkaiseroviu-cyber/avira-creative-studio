import { describe, expect, it } from "vitest";
import { parseCookie } from "cookie";
import {
  currentSessionCookie,
  getSessionCookieName,
} from "../server/_core/cookies";
import type { Request } from "express";
import { SESSION_COOKIE_SUFFIX } from "../shared/const";

function mockReq(cookieHeader?: string, secure = false): Request {
  return {
    headers: { cookie: cookieHeader },
    protocol: secure ? "https" : "http",
    hostname: "localhost",
  } as unknown as Request;
}

describe("cookie v2 parseCookie migration", () => {
  it("parses a single session cookie via the library API", () => {
    const name = `manus_local_session_${SESSION_COOKIE_SUFFIX}`;
    const header = `${name}=abc123; Path=/; HttpOnly`;
    const parsed = parseCookie(header);
    expect(parsed[name]).toBe("abc123");
  });

  it("returns the session value from currentSessionCookie on insecure request", () => {
    const name = `manus_local_session_${SESSION_COOKIE_SUFFIX}`;
    const req = mockReq(`${name}=token-value; other=1`);
    expect(getSessionCookieName(req)).toBe(name);
    expect(currentSessionCookie(req)).toBe("token-value");
  });

  it("returns the Host-prefixed session on secure request", () => {
    const name = `__Host-manus_session_${SESSION_COOKIE_SUFFIX}`;
    const req = mockReq(`${name}=secure-token`, true);
    expect(getSessionCookieName(req)).toBe(name);
    expect(currentSessionCookie(req)).toBe("secure-token");
  });

  it("returns undefined when Cookie header is missing", () => {
    const req = mockReq(undefined);
    expect(currentSessionCookie(req)).toBeUndefined();
  });

  it("handles empty cookie values and multiple pairs", () => {
    const name = `manus_local_session_${SESSION_COOKIE_SUFFIX}`;
    const header = `a=; ${name}=val; b=2`;
    const parsed = parseCookie(header);
    expect(parsed.a).toBe("");
    expect(parsed[name]).toBe("val");
    expect(parsed.b).toBe("2");
  });
});
