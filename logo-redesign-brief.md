# A.V.I.R.A. Kinetic Prism Identity

## Direction

The old flat eye/aperture-style mark is retired. It is not a source shape and must not be refined, traced, or reused.

The production identity is the A.V.I.R.A. Kinetic Prism: one architectural, folded-volume emblem built from three interlocking planes. Its silhouette is a compact abstract A/V construction with deliberate negative space. It communicates the transformation of still imagery, layered compositions, and moving frames without depicting an eye, camera lens, generic sparkle, or literal play button.

## One identity, three live sector configurations

The same emblem changes its internal plane arrangement according to the active editor route:

- Wallpaper: layered floating sheets / composed planes. The depth stack communicates spatial composition and a finished canvas.
- Photo: a precision frame made from folded surfaces. The negative space and inset plane communicate framing, tonal control, and image refinement without a lens symbol.
- Video: staggered, forward-moving frame planes. Their stepped arrangement communicates temporal progression and motion without reducing the logo to a generic play icon.

The external silhouette, proportions, and AVIRA recognition cues remain consistent across all three states. Only the facet arrangement and sector edge-light change.

## Motion language

- A persistent app-level identity instance observes editor-route changes; it must not remount between Wallpaper, Photo, and Video.
- Sector changes use a cinematic 3D hinge: the prism rotates toward edge-on, its facet arrangement changes at the transition midpoint, then the new state resolves with a controlled overshoot.
- Idle motion is extremely subtle: low-amplitude pitch/roll and a restrained metallic light response. It must never distract from editing.
- The launch reveal uses the same mark geometry and wordmark lockup.
- Reduced Motion must bypass continuous and transition animation and switch immediately to the correct static sector form.
- Animation must not block touch, editor rendering, playback, export, or navigation.

## Visual construction

- Three primary folded planes with visible front, side, and top facets.
- Layer separation is expressed through extrusion, light direction, and negative space—not outlines around every face.
- A restrained metallic highlight is allowed; the silhouette must remain recognizable in a single flat color.
- Sector accents are edge-light/status cues only:
  - Wallpaper: cyan #38BDF8
  - Photo: LUT/color magenta #EC4899
  - Video: clip blue #2D6CDF
- The sector accents must never be applied to media pixels or color-processing output.
- The identity must work at 16–24 px, app-icon scale, and large launch-lockup scale.

## Implementation status

The first native implementation uses layered SVG facet geometry with React Native perspective transforms and Reanimated. This is a lightweight extruded-vector / 2.5D implementation, not a GLB mesh or a real-time 3D scene. It avoids adding a 3D rendering runtime to the editor's critical path. If a true mesh renderer is adopted later, it must preserve the same geometry, route behavior, reduced-motion rules, and silhouette.

AviraMicroMark remains as a compatibility API and renders the three-plane prism, so the app-level launch, Home, Profile, and reusable icon imprints inherit the new identity. The Wallpaper, Photo, and Video editors render their sector construction through AviraSectorMark with a 680 ms perspective reveal when the editor mounts or the sector changes. resolveAviraSector maps a route pathname to the sector and is unit-tested, and AviraRouteMark renders the studio mark outside the editors and the sector facet inside them. AviraAdaptiveMark provides the hinge transition, subtle idle motion, and Reduced Motion behavior for a persistent identity instance.

Main has since replaced the Expo Router stack with the custom AppNavigator, so the original root-layout persistent overlay from PR #59 is superseded and is not mounted; the per-editor sector marks above are the current production behavior. Wiring AviraAdaptiveMark as one persistent instance above AppNavigator remains a follow-up integration, not a shipped behavior. The parent VECTRA SIGNAL remains separate and unchanged. Native launcher/adaptive icon PNGs and splash source artwork still require a separate binary-asset update and are not considered complete in this implementation pass; the editable SVG master is `assets/branding/avira-kinetic-prism.svg`.

## Acceptance criteria

1. The previous eye-like mark is absent from production identity artwork.
2. One emblem remains recognizable in all three sector states.
3. Wallpaper, Photo, and Video route changes transform the same mounted logo instance.
4. The transition is a perspective 3D hinge with a visible facet reconfiguration—not a cross-fade between three unrelated icons.
5. Sector state is announced accessibly.
6. Reduced Motion produces a stable, immediate state change.
7. No additional 3D runtime or native dependency is required for this implementation.
8. The logo remains independent of source media and export rendering.
9. TypeScript, lint, unit tests, web export, Android native compile, and iOS simulator compile pass.
10. Physical-device animation quality and performance are validated on iPhone and iPad before release.
