# A.V.I.R.A. Native Platform Adapter Contract

The native adapter is intentionally split into two layers:

1. **Platform adapter** — Swift/Objective-C++ on iOS and Kotlin/JNI on Android. It owns permissions, device media APIs, hardware surfaces, and lifecycle.
2. **C++ media core** — shared deterministic timing, interpolation, decoding orchestration, compositing, audio DSP, and export primitives.

## Module name

The React Native module is exposed as `AVIRAMediaCore`.

## Required methods

```text
getCapabilities() -> {
  decoding: boolean,
  proxyGeneration: boolean,
  compositing: boolean,
  audioMixing: boolean,
  productionExport: boolean
}

renderPreview({
  projectId,
  sourceUri?,
  timeUs,
  width,
  height,
  quality: "draft" | "preview" | "final"
}) -> Promise<{ frameUri, timeUs }>

prepareProxy({
  assetId,
  inputUri,
  outputUri,
  kind: "photo" | "video" | "audio",
  width?,
  height?,
  maxWidth?,
  maxHeight?,
  audioBitrateKbps?,
  quality: "draft" | "preview",
  operationId: string
}) -> Promise<{ proxyUri }>

cancelProxy(operationId: string) -> Promise<void>

onProxyProgress({ operationId, progress: 0..1 })

exportProject({
  projectId,
  sourceUri,
  sourceStartUs?,
  sourceEndUs?,
  durationUs?,
  outputUri,
  width,
  height,
  frameRate,
  format: "mp4" | "mov",
  quality: "balanced" | "high" | "maximum",
  includeAudio,
  timeline,
  operationId: string
}) -> Promise<{ outputUri, durationUs }>

cancelExport(operationId: string) -> Promise<void>

onExportProgress({ operationId, progress: 0..1 })

Native failures reject with:

```text
{
  domain: "AVIRAMediaCore",
  code: "cancelled" | "unavailable" | "proxy_failed" | "preview_failed" | "export_failed" | "storage" | "unknown",
  message: string,
  recoverable: boolean,
  details?: object
}
```

The iOS adapter maps `domain` to `NSError.domain` and stores `code`, `recoverable`, and
`message` in `NSError.userInfo`. The Android adapter exposes the same fields on its
`AVIRAMediaError` exception so the React Native bridge can serialize the same envelope.
```

## Platform responsibilities

### iOS

- AVFoundation asset and track access.
- The current adapter includes AVFoundation video frame extraction, AVFoundation video/audio proxy export, and ImageIO/Core Graphics JPEG photo proxy generation when those frameworks are compiled.
- VideoToolbox hardware decode where available.
- Metal texture and surface lifecycle.
- Objective-C++ bridge to the C ABI.
- Background export task coordination.

### Android

- Media3 / MediaCodec asset and track access.
- The current Android adapter uses MediaMetadataRetriever for bounded JPEG video preview extraction.
- The proxy implementation targets `androidx.media3:media3-transformer` with matching Media3 module versions, H.264/AAC output, optional height scaling, listener completion/error callbacks, and progress polling.
- SurfaceTexture and GPU lifecycle.
- JNI bridge to the C ABI.
- Foreground or scheduled export coordination.

## Invariants

- The TypeScript timeline document remains authoritative.
- Native methods consume immutable project snapshots.
- Export requests are validated and shallow-frozen in TypeScript before operation IDs or native work are created; invalid dimensions, paths, durations, and source ranges fail locally.
- The TypeScript adapter normalizes platform bridge rejection shapes into the `AVIRAMediaCore` error envelope; an aborted queue signal takes precedence over a late native failure so cancellation cannot surface as an export error.
- Proxy requests are validated and frozen before crossing the native boundary; invalid paths or non-positive dimensions fail before platform work begins.
- Native code must not mutate the durable project document.
- Preview requests must be cancellable and bounded by a memory budget.
- Proxy requests must honor queue cancellation through `cancelProxy`, write only to the supplied output URI, and emit operation-scoped progress so the TypeScript media-job queue can update the UI without cross-talk between jobs.
- Eligible native production exports require exactly one source-backed video clip on the sole video track and no other clips on any track. The request source URI must match that clip. Exports use the resolved local `sourceUri` and optional source interval, write only to the supplied output destination, honor queue cancellation through `cancelExport`, return the exported duration and actual file URI, and emit operation-scoped progress. `local://` destinations are virtual project paths and must be resolved by each native adapter into durable app-owned storage — the iOS documents directory or the Android internal files directory — before encoding; the purgeable cache directory must not be used for exports or proxies (Phase 0). Native encoders render into a temporary sibling file and rename it into the destination only after a validated completion, deleting the temp file on failure or cancellation. Layered timelines, text/audio clips, multiple video clips, and clips without a matching source URI must be blocked rather than partially exported. The single-clip exporter supports audio inclusion or silence: Android removes the audio track when disabled, while iOS applies a zero-volume audio mix and may retain a silent audio track. `audioMixing` remains false because multi-source audio mixing is not implemented.
- Offline requests must never wait on cloud services.
- Capability checks must degrade to the local TypeScript fallback.
- If `proxyGeneration` is unavailable, TypeScript must preserve the Expo local proxy adapter and continue editing without native media support.
- Errors return the structured envelope above so the UI can explain recovery actions without exposing native stack traces.
