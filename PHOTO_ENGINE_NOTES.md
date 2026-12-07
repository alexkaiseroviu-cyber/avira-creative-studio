# Professional Photo Engine — Implementation Notes

## Implemented
- Non-destructive v2 photo document (adjustments, crop/transform, history, snapshots, layer/mask contracts)
- Deterministic processing order
- Pure adjustment mathematics (unit-tested)
- TypeScript photo engine with native bridge
- iOS Core Image pipeline (real pixel processing)
- Android ColorMatrix pipeline (real pixel processing for core adjustments)
- Professional editor UI at app/editor/photo.tsx with live preview when native is present

## Honest limitations
- RAW/DNG demosaic: not implemented (`rawDecode: false`)
- Selective brush/gradient masks: architecture only (`selective: false`)
- Layer compositing: architecture only (`layers: false`)
- Native photo path requires a development build that includes the updated AVIRAMediaCore module
- Expo Go / web: capabilities report false; source image shown with status message

## Native build
Source is complete. Compilation requires Xcode / Android SDK (not available in CI sandbox for this agent session).
