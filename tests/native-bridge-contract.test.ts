import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * JS-to-native bridge contract for AVIRAMediaCore (bare React Native).
 *
 * Registration is RCT_EXTERN_* on iOS, not Expo Modules Core
 * AsyncFunction("name") markers.
 *
 * Composition-player methods are registered on the iOS bridge.
 */

const COMPOSITION_PLAYER_METHODS = [
  "compositionPlayerLoad",
  "compositionPlayerSetPlaying",
  "compositionPlayerSeek",
  "compositionPlayerSetMuted",
  "compositionPlayerSetRate",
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

const iosBridge = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreBridge.m", "utf8");
const iosModule = readFileSync("modules/avira-media-core/ios/AVIRAMediaCoreModule.swift", "utf8");
const iosPlayerView = readFileSync("modules/avira-media-core/ios/AVIRACompositionPlayerView.swift", "utf8");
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
  it("registers every shared method on the iOS bridge", () => {
    const iosNames = iosRegisteredMethods(iosBridge);
    for (const method of SHARED_METHODS) {
      expect(iosNames.has(method), `iOS missing ${method}`).toBe(true);
    }
  });

  it("registers composition player bridge methods on iOS", () => {
    const iosNames = iosRegisteredMethods(iosBridge);
    for (const name of COMPOSITION_PLAYER_METHODS) {
      expect(iosNames.has(name), `iOS missing ${name}`).toBe(true);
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
    // The Darkroom editor wraps the player in EditorCanvas, so the JSX
    // props span multiple lines; assert the wiring, not the formatting.
    expect(videoEditor).toMatch(/<CompositionPlayerView\s+playerId=\{playerId\}/);
    expect(videoEditor).toContain("loadCompositionPlayer(playerId, spec)");
    expect(videoEditor).toContain("onPlaybackStatus={handlePlaybackStatus}");
    expect(videoEditor).toContain("setCompositionPlayerMuted(playerId, next)");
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

  it("keeps composition load asynchronous on the iOS bridge", () => {
    expect(iosBridge).toContain("compositionPlayerLoad:(NSString *)playerId spec:(NSDictionary *)spec resolver:(RCTPromiseResolveBlock)resolve rejecter:(RCTPromiseRejectBlock)reject");
    expect(iosModule).toContain("@objc(compositionPlayerLoad:spec:resolver:rejecter:)");
  });

  it("only calls native methods from TS that are registered natively", () => {
    const called = new Set<string>();
    for (const source of [engine, photoRender]) {
      for (const match of source.matchAll(/module\.([A-Za-z]+)\s*[?!]?\(/g)) called.add(match[1]);
    }
    const nativeNames = new Set(iosRegisteredMethods(iosBridge));
    for (const name of called) {
      if (name === "getCapabilities" || name === "addListener") continue;
      expect(nativeNames.has(name), `TS calls unregistered native method ${name}`).toBe(true);
    }
    expect(called.has("exportProject")).toBe(true);
    expect(called.has("renderPhoto")).toBe(true);
  });
});
