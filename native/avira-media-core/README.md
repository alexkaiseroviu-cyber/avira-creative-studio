# A.V.I.R.A. Native Media Core

This is the first C++17 foundation for A.V.I.R.A.'s future native media engine.

## Current scope

- Deterministic microsecond frame timing.
- Numeric keyframe interpolation.
- Deterministic aspect-ratio-preserving proxy dimension planning.
- Portable static-library build through CMake.
- No UI or project-document ownership.

The TypeScript timeline reducer remains the source of truth for editing semantics. The Swift adapter (iOS only) will later expose this core to React Native through the contract in `features/media/native-engine.ts`.

## Planned expansion

1. Native frame decoding and proxy encoding using the proxy planning primitive.
2. GPU-backed compositing and effects.
3. Audio waveform and mixing primitives.
4. Production export.
5. Offline AI inference kernels where justified by profiling.

All native work must preserve offline operation, bounded memory use, and deterministic preview behavior.
