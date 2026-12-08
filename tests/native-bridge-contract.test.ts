import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * JS-to-native bridge contract for AVIRAMediaCore.
 *
 * The TypeScript adapters call native methods by name through
 * requireNativeModule; a method registered on only one platform (or
 * renamed on one side) otherwise fails only on a physical device. This
 * test pins the registration surface of both native modules to the
 * documented contract so drift fails CI instead.
 *
 * The single intentional asymmetry: the composition player
 * (compositionPlayerLoad / compositionPlayerSetPlaying /
 * compositionPlayerSeek + the AVIRACompositionPlayerView) is iOS-only.
 * Android reports compositing as unavailable and the JS surface treats
 * those functions as optional — see features/media/composition-player.ts.
 */

const IOS_ONLY = new Set(["compositionPlayerLoad", "compositionPlayerSetPlaying", "compositionPlayerSeek"]);

function registeredFunctions(source: string): Set<string> {
  const names = new Set<string>();
  for (const match of source.matchAll(/(?:AsyncFunction|Function)\("([A-Za-z]+)"\)/g)) {
    names.add(match[1]);
  }
  return names;
}

function registeredEvents(source: string): Set<string> {
  const names = new Set<string>();
  for (const match of source.matchAll(/Events\(([^)]*)\)/g)) {
    for (const name of match[1].matchAll(/"([A-Za-z]+)"/g)) names.add(name[1]);
  }
  return names;
}

const ios = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreModule.swift", "utf8");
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

describe("AVIRAMediaCore bridge contract", () => {
  it("registers every shared method on both platforms", () => {
    const iosNames = registeredFunctions(ios);
    const androidNames = registeredFunctions(android);
    for (const method of SHARED_METHODS) {
      expect(iosNames.has(method), `iOS missing ${method}`).toBe(true);
      expect(androidNames.has(method), `Android missing ${method}`).toBe(true);
    }
  });

  it("has no undocumented platform-only methods", () => {
    const iosNames = registeredFunctions(ios);
    const androidNames = registeredFunctions(android);
    for (const name of iosNames) {
      if (!androidNames.has(name)) expect(IOS_ONLY.has(name), `iOS-only method ${name} is not documented`).toBe(true);
    }
    for (const name of androidNames) {
      expect(iosNames.has(name), `Android-only method ${name}`).toBe(true);
    }
  });

  it("declares the iOS composition player view and its status event", () => {
    expect(ios).toContain("View(AVIRACompositionPlayerView.self)");
    expect(registeredEvents(ios).has("onPlaybackStatus")).toBe(true);
    expect(android).not.toContain("compositionPlayerLoad");
  });

  it("registers identical progress events on both platforms", () => {
    const shared = (names: Set<string>) => [...names].filter((name) => name !== "onPlaybackStatus").sort();
    expect(shared(registeredEvents(ios))).toEqual(["onExportProgress", "onProxyProgress"]);
    expect(shared(registeredEvents(android))).toEqual(["onExportProgress", "onProxyProgress"]);
  });

  it("keeps Android capability reporting honest about compositing", () => {
    expect(android).toContain('"compositing" to false');
  });

  it("only calls native methods from TS that are registered natively", () => {
    const called = new Set<string>();
    for (const source of [engine, photoRender]) {
      for (const match of source.matchAll(/module\.([A-Za-z]+)\s*[?!]?\(/g)) called.add(match[1]);
      for (const match of source.matchAll(/module\.([A-Za-z]+)\s*[?!]?\./g)) called.add(match[1]);
    }
    const nativeNames = new Set([...registeredFunctions(ios), ...registeredFunctions(android)]);
    for (const name of called) {
      // getMediaEngine's capability probe is a property read, not a call,
      // and addListener is the Expo Modules core event API, not an
      // AVIRAMediaCore registration.
      if (name === "getCapabilities" || name === "addListener") continue;
      expect(nativeNames.has(name), `TS calls unregistered native method ${name}`).toBe(true);
    }
    expect(called.has("exportProject")).toBe(true);
    expect(called.has("renderPhoto")).toBe(true);
  });
});
