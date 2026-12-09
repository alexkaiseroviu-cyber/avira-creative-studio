import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * JS-to-native bridge contract for AVIRAMediaCore (bare React Native).
 *
 * Registration is RCT_EXTERN_* on iOS and @ReactMethod on Android — not
 * Expo Modules Core AsyncFunction("name") markers.
 *
 * Intentional asymmetry: composition player methods exist on iOS only.
 * Android reports compositing as unavailable.
 */

const IOS_ONLY = new Set([
  "compositionPlayerLoad",
  "compositionPlayerSetPlaying",
  "compositionPlayerSeek",
]);

function iosRegisteredMethods(bridgeSource: string): Set<string> {
  const names = new Set<string>();
  for (const match of bridgeSource.matchAll(
    /RCT_EXTERN(?:__BLOCKING_SYNCHRONOUS)?_METHOD\(([A-Za-z]+)[:)]/g,
  )) {
    names.add(match[1]);
  }
  return names;
}

function androidRegisteredMethods(source: string): Set<string> {
  const names = new Set<string>();
  for (const match of source.matchAll(/@ReactMethod(?:\([^)]*\))?\s*\n?\s*fun\s+([A-Za-z]+)\s*\(/g)) {
    names.add(match[1]);
  }
  for (const match of source.matchAll(/@ReactMethod\s+fun\s+([A-Za-z]+)\s*\(/g)) {
    names.add(match[1]);
  }
  return names;
}

const iosBridge = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreBridge.m", "utf8");
const iosModule = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreModule.swift", "utf8");
const android = readFileSync(
  "modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRAMediaCoreModule.kt",
  "utf8",
);
const engine = readFileSync("features/media/engine.ts", "utf8");
const photoRender = readFileSync("features/photo/render.ts", "utf8");

const SHARED_METHODS = [
  "getCapabilities",
  "renderPreview",
  "prepareProxy",
  "cancelProxy",
  "exportProject",
  "cancelExport",
  "exportComposition",
  "renderPhoto",
  "saveToPhotoLibrary",
  "probeMedia",
  "extractWaveformPeaks",
  "buildComposition",
];

describe("AVIRAMediaCore bridge contract (RN)", () => {
  it("registers every shared method on both platforms", () => {
    const iosNames = iosRegisteredMethods(iosBridge);
    const androidNames = androidRegisteredMethods(android);
    for (const method of SHARED_METHODS) {
      expect(iosNames.has(method), `iOS missing ${method}`).toBe(true);
      expect(androidNames.has(method), `Android missing ${method}`).toBe(true);
    }
  });

  it("documents iOS-only composition player methods", () => {
    const iosNames = iosRegisteredMethods(iosBridge);
    const androidNames = androidRegisteredMethods(android);
    for (const name of IOS_ONLY) {
      expect(iosNames.has(name), `iOS missing ${name}`).toBe(true);
      expect(androidNames.has(name), `Android should not register ${name}`).toBe(false);
    }
  });

  it("declares the iOS composition player view manager and status event", () => {
    expect(iosBridge).toContain("AVIRACompositionPlayerViewManager");
    expect(iosBridge).toContain("onPlaybackStatus");
    expect(iosModule).toContain('supportedEvents() -> [String]! { ["onProxyProgress", "onExportProgress"] }');
  });

  it("keeps Android capability reporting honest about compositing", () => {
    expect(android).toMatch(/["']compositing["']\s*to\s*false/);
  });

  it("only calls native methods from TS that are registered natively", () => {
    const called = new Set<string>();
    for (const source of [engine, photoRender]) {
      for (const match of source.matchAll(/module\.([A-Za-z]+)\s*[?!]?\(/g)) called.add(match[1]);
    }
    const nativeNames = new Set([
      ...iosRegisteredMethods(iosBridge),
      ...androidRegisteredMethods(android),
    ]);
    for (const name of called) {
      if (name === "getCapabilities" || name === "addListener") continue;
      expect(nativeNames.has(name), `TS calls unregistered native method ${name}`).toBe(true);
    }
    expect(called.has("exportProject")).toBe(true);
    expect(called.has("renderPhoto")).toBe(true);
  });
});
