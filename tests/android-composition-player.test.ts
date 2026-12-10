import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const root = process.cwd();
const manager = readFileSync(
  `${root}/modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRACompositionPlayerViewManager.kt`,
  "utf8",
);
const playerView = readFileSync(
  `${root}/modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRACompositionPlayerView.kt`,
  "utf8",
);
const module = readFileSync(
  `${root}/modules/avira-media-core/android/src/main/java/com/avira/mediacore/AVIRAMediaCoreModule.kt`,
  "utf8",
);

describe("Android composition player bridge", () => {
  it("registers the native view and direct playback event", () => {
    expect(manager).toContain('getName(): String = "AVIRACompositionPlayerView"');
    expect(manager).toContain('"onPlaybackStatus"');
    expect(manager).toContain("RCTEventEmitter");
    expect(manager).toContain('receiveEvent(view.id, "onPlaybackStatus", event)');
    expect(manager).toContain("view.onPlaybackStatus = { event ->");
  });

  it("exposes the shared playback control methods", () => {
    expect(module).toMatch(/fun compositionPlayerLoad\(playerId: String, spec: ReadableMap, promise: Promise\)/);
    expect(module).toContain("fun compositionPlayerSetPlaying(playerId: String, playing: Boolean)");
    expect(module).toContain("fun compositionPlayerSeek(playerId: String, timeUs: Double)");
  });

  it("emits status payloads with the shared microsecond contract", () => {
    expect(playerView).toContain('putDouble("positionUs"');
    expect(playerView).toContain('putDouble("durationUs"');
    expect(playerView).toContain('putBoolean("isPlaying"');
    expect(playerView).toContain('putBoolean("didJustFinish"');
    expect(playerView).toContain("onPlaybackStatus?.invoke(map)");
  });

  it("does not claim multitrack parity while the native loader remains single-item", () => {
    expect(module).toContain("MediaItem.fromUri(uri)");
    expect(module).not.toContain("spec.getArray(\"videoClips\")");
    expect(module).not.toContain("spec.getArray(\"audioClips\")");
  });
});
