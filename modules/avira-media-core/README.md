# AVIRA Media Core

Native media adapter for A.V.I.R.A. Creative Studio.

## Domains

### Video / audio (existing)
- Proxy preparation (`prepareProxy`)
- Frame preview (`renderPreview`)
- Production export (`exportProject`)

### Photo (new)
- `getPhotoCapabilities()` — honest capability map
- `renderPhotoPreview({ documentJson, maxDimension, quality })` — adjusted preview JPEG
- `renderPhotoFull({ documentJson })` — full-resolution render
- `exportPhoto({ documentJson, format, quality, outputUri })` — export to disk
- `cancelPhoto(operationId)`

### iOS
- `AVIRAPhotoPipeline.swift` — Core Image adjustment graph (exposure, contrast, HSL-ish, crop/transform)
- Requires CoreImage (podspec updated)

### Android
- `AVIRAPhotoPipeline.kt` — ColorMatrix + Canvas path for core adjustments

## Capability honesty

| Flag | Meaning |
|------|---------|
| preview | Native adjusted preview available |
| fullResolution | Full-res render available |
| rawDecode | DNG/RAW demosaic (currently false) |
| selective | Brush/gradient masks (architecture only) |
| layers | Layer compositing (architecture only) |

Expo Go / web: TypeScript engine reports all photo flags false and shows the source image.

Development builds that compile this module enable live pixel previews and export.
