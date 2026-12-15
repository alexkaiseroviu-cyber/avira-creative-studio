import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * JS-to-native bridge contract for AVIRAMediaCore (bare React Native).
 *
 * Registration is RCT_EXTERN_* on iOS and @ReactMethod on Android — not
 * Expo Modules Core AsyncFunction("name") markers.
 *
 * Composition-player methods are registered on both platforms. Android's
 * current renderer remains a partial single-item foundation; full multitrack
 * parity remains a separate acceptance gate; status events are wired below.
 */

const COMPOSITION_PLAYER_METHODS = [
  "compositionPlayerLoad",
  "compositionPlayerSetPlaying",
  "compositionPlayerSeek",
] as const;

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
const iosPlayerView = readFileSync("modules/avira-media-core/ios/AVIRACompositionPlayerView.swift", "utf8");
const android = readFileSync(
  "modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRAMediaCoreModule.kt",
  "utf8",
);
const androidPlayerView = readFileSync(
  "modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRACompositionPlayerView.kt",
  "utf8",
);
const androidPlayerManager = readFileSync(
  "modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRACompositionPlayerViewManager.kt",
  "utf8",
);
const engine = readFileSync("features/media/engine.ts", "utf8");
const photoRender = readFileSync("features/photo/render.ts", "utf8");
const videoEditor = readFileSync("app/editor/video.tsx", "utf8");
const appNavigator = readFileSync("navigation/app-navigator.tsx", "utf8");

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

  it("registers composition player bridge methods on both platforms", () => {
    const iosNames = iosRegisteredMethods(iosBridge);
    const androidNames = androidRegisteredMethods(android);
    for (const name of COMPOSITION_PLAYER_METHODS) {
      expect(iosNames.has(name), `iOS missing ${name}`).toBe(true);
      expect(androidNames.has(name), `Android missing ${name}`).toBe(true);
    }
  });

  it("declares the iOS composition player view manager and status event", () => {
    expect(iosBridge).toContain("AVIRACompositionPlayerViewManager");
    expect(iosBridge).toContain("onPlaybackStatus");
    expect(iosPlayerView).toContain("onPlaybackStatus?(");
    expect(iosModule).toContain('supportedEvents() -> [String]! { ["onProxyProgress", "onExportProgress"] }');
  });

  it("connects the registered video-editor route to the native player view", () => {
    expect(appNavigator).toContain('"/editor/video": VideoEditorScreen');
    expect(videoEditor).toContain('import { CompositionPlayerView } from "@/components/composition-player-view"');
    expect(videoEditor).toContain("<CompositionPlayerView playerId={playerId}");
    expect(videoEditor).toContain("loadCompositionPlayer(playerId, spec)");
    expect(videoEditor).toContain("onPlaybackStatus={handlePlaybackStatus}");
  });

  it("cleans up composition-player lifecycle observers and invalidates detached loads", () => {
    expect(iosPlayerView).toContain("UIApplication.willResignActiveNotification");
    expect(iosPlayerView).toContain("UIApplication.didEnterBackgroundNotification");
    expect(iosPlayerView).toContain("lifecycleObservers.forEach(NotificationCenter.default.removeObserver)");
    expect(iosPlayerView).toContain("requestToken = UUID()");
    expect(iosPlayerView).toContain("teardownObservers(); player.pause(); player.replaceCurrentItem(with: nil)");
  });

  it("restores the retained composition item when the native view reattaches", () => {
    expect(iosPlayerView).toContain("private var retainedItem: AVPlayerItem?");
    expect(iosPlayerView).toContain("let token = beginLoading(retaining: retainedItem)");
    expect(iosPlayerView).toContain("load(item: retainedItem, token: token)");
    expect(iosPlayerView).toContain("retainedItem = nil");
  });

  it("keeps composition load asynchronous on both native bridges", () => {
    expect(iosBridge).toContain("compositionPlayerLoad:(NSString *)playerId spec:(NSDictionary *)spec resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject");
    expect(iosModule).toContain("@objc(compositionPlayerLoad:spec:resolver:rejecter:)");
    expect(android).toMatch(/fun compositionPlayerLoad\(playerId: String, spec: ReadableMap, promise: Promise\)/);
  });

  it("wires Android playback status events to the React Native view", () => {
    expect(androidPlayerManager).toContain("RCTEventEmitter");
    expect(androidPlayerManager).toContain("view.onPlaybackStatus = { event ->");
    expect(androidPlayerManager).toContain('receiveEvent(view.id, "onPlaybackStatus", event)');
    expect(androidPlayerView).toContain("onPlaybackStatus?.invoke");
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
