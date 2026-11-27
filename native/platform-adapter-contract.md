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
  timeUs,
  width,
  height,
  quality: "draft" | "preview" | "final"
}) -> Promise<{ frameUri, timeUs }>

exportProject({
  projectId,
  outputUri,
  width,
  height,
  frameRate
}) -> Promise<{ outputUri, durationUs }>
```

## Platform responsibilities

### iOS

- AVFoundation asset and track access.
- VideoToolbox hardware decode where available.
- Metal texture and surface lifecycle.
- Objective-C++ bridge to the C ABI.
- Background export task coordination.

### Android

- Media3 / MediaCodec asset and track access.
- SurfaceTexture and GPU lifecycle.
- JNI bridge to the C ABI.
- Foreground or scheduled export coordination.

## Invariants

- The TypeScript timeline document remains authoritative.
- Native methods consume immutable project snapshots.
- Native code must not mutate the durable project document.
- Preview requests must be cancellable and bounded by a memory budget.
- Offline requests must never wait on cloud services.
- Capability checks must degrade to the local TypeScript fallback.
- Errors return structured codes so the UI can explain recovery actions without exposing native stack traces.
