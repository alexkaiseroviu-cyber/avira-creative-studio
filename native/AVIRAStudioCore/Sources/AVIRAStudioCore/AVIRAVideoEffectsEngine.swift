import Foundation
#if canImport(CoreImage)
import CoreImage
import CoreGraphics
#endif

// MARK: - Transition model

/// The native transition library. `AVIRAClipTransition.type` is a string in
/// the shared schema; this enum defines the set the native pipeline actually
/// renders and how unknown or unsupported values degrade (explicitly, with a
/// diagnostic — never silently).
public enum AVIRATransitionKind: String, CaseIterable, Sendable {
    case crossDissolve
    case fadeIn
    case fadeOut
    case dipToBlack
    case dipToWhite
    case wipeLeft
    case wipeRight
    case wipeUp
    case wipeDown
    case zoom
    case blur

    /// Parses a stored transition type. Returns nil for unsupported strings;
    /// the composer then emits an explicit diagnostic and renders the stored
    /// type as a cross dissolve instead of dropping the transition.
    public init?(storedType: String) {
        let normalized = storedType.trimmingCharacters(in: .whitespaces)
        guard !normalized.isEmpty else { return nil }
        if let known = AVIRATransitionKind(rawValue: normalized) {
            self = known
            return
        }
        // Accepted aliases kept for cross-client compatibility.
        switch normalized.lowercased() {
        case "dissolve", "cross-fade", "crossfade": self = .crossDissolve
        case "fade-in", "fadein": self = .fadeIn
        case "fade-out", "fadeout": self = .fadeOut
        case "dip-to-black", "diptoblack": self = .dipToBlack
        case "dip-to-white", "diptowhite": self = .dipToWhite
        case "zoom-in", "zoomin": self = .zoom
        case "blur-transition", "blurtransition": self = .blur
        default: return nil
        }
    }

    /// True when the transition blends two clips (needs an outgoing and an
    /// incoming frame). False for single-clip fades at the timeline edges.
    public var blendsTwoClips: Bool {
        switch self {
        case .fadeIn, .fadeOut: return false
        default: return true
        }
    }
}

public enum AVIRATransitionEasing: String, CaseIterable, Sendable {
    case linear
    case easeIn
    case easeOut
    case easeInOut

    public init(stored: String?) {
        self = stored.flatMap(AVIRATransitionEasing.init(rawValue:)) ?? .linear
    }

    /// Maps the transition progress fraction 0...1 through the easing curve.
    /// easeIn/Out/InOut use standard smoothstep variants; all are deterministic.
    public func apply(_ fraction: Double) -> Double {
        let f = min(1, max(0, fraction))
        switch self {
        case .linear: return f
        case .easeIn: return f * f
        case .easeOut: return 1 - (1 - f) * (1 - f)
        case .easeInOut:
            return f < 0.5 ? 2 * f * f : 1 - 2 * (1 - f) * (1 - f)
        }
    }
}

// MARK: - Transition windows

/// A rendered transition boundary between two adjacent clips (or at the
/// timeline edge). Computed from the document by
/// `AVIRATransitionPlanner.transitionWindows(on:)` and consumed by the
/// compositor and the composer's insert logic.
public struct AVIRATransitionWindow: Equatable, Sendable {
    /// Timeline range where the transition renders.
    public let startUs: Int64
    public let endUs: Int64
    public let kind: AVIRATransitionKind
    public let easing: AVIRATransitionEasing
    /// Clip that is on screen at the window start (nil for fadeIn).
    public let outgoingClipID: String?
    /// Clip that is on screen at the window end (nil for fadeOut).
    public let incomingClipID: String?
    /// How much the outgoing clip's media insert must be extended past its
    /// clip end so the outgoing frame exists during the window.
    public let outgoingExtensionUs: Int64

    public var durationUs: Int64 { endUs - startUs }

    /// Progress through the window at `timeUs`, already eased.
    public func easedProgress(at timeUs: Int64) -> Double {
        guard durationUs > 0 else { return 0 }
        let raw = Double(min(max(timeUs, startUs), endUs) - startUs) / Double(durationUs)
        return easing.apply(raw)
    }
}

/// Diagnostics codes added in the effects phase. The composer reuses
/// AVIRAPipelineDiagnostic; these extend its meaning through message content
/// while the original `Code` enum stays source-compatible.
extension AVIRAPipelineDiagnostic.Code {
    public static let unsupportedTransitionType = AVIRAPipelineDiagnostic.Code(rawValue: "unsupportedTransitionType") ?? .transitionsNotRendered
    public static let transitionSourceTooShort = AVIRAPipelineDiagnostic.Code(rawValue: "transitionSourceTooShort") ?? .transitionsNotRendered
    public static let transitionNotAdjacent = AVIRAPipelineDiagnostic.Code(rawValue: "transitionNotAdjacent") ?? .transitionsNotRendered
}

/// Plans transition windows for the primary video track's clips.
public enum AVIRATransitionPlanner {

    public struct Plan: Equatable, Sendable {
        public let windows: [AVIRATransitionWindow]
        /// Extra microseconds each clip's source insert needs beyond its
        /// clip duration (keyed by clip id).
        public let extensionsUs: [String: Int64]
        public let diagnostics: [AVIRAPipelineDiagnostic]

        public static let empty = Plan(windows: [], extensionsUs: [:], diagnostics: [])
    }

    /// Requires `sourceAvailableUs`: for each clip, how many microseconds of
    /// additional media exist in the source after the clip's current source
    /// range (asset duration − sourceStart − duration). Clips without that
    /// data report 0.
    public static func plan(
        clips: [AVIRATimelineClip],
        sourceAvailableUs: [String: Int64],
        diagnostics: [AVIRAPipelineDiagnostic] = []
    ) -> Plan {
        var windows: [AVIRATransitionWindow] = []
        var extensions: [String: Int64] = [:]
        var diagnostics = diagnostics

        guard !clips.isEmpty else { return .empty }

        for (index, clip) in clips.enumerated() {
            let next = index + 1 < clips.count ? clips[index + 1] : nil
            let previous = index > 0 ? clips[index - 1] : nil

            // Boundary between this clip and the next: the outgoing side owns
            // the spec; the incoming side's spec is only used when the
            // outgoing side has none.
            if let next, next.startUs == AVIRATimelineMath.clipEndUs(clip) {
                let storedSpec = clip.transitionOut ?? next.transitionIn
                if let storedSpec {
                    let rawKind = AVIRATransitionKind(storedType: storedSpec.type)
                    var kind = rawKind ?? .crossDissolve
                    if rawKind == nil {
                        diagnostics.append(AVIRAPipelineDiagnostic(
                            severity: .warning,
                            code: .unsupportedTransitionType,
                            message: "Transition type '\(storedSpec.type)' is not supported natively; '\(clip.name)' renders it as a cross dissolve.",
                            clipID: clip.id
                        ))
                    }
                    // A single-clip fade between two clips renders as a dip
                    // through black (a fade never makes sense mid-timeline).
                    if !kind.blendsTwoClips {
                        kind = .dipToBlack
                    }
                    let cappedDuration = min(max(1, storedSpec.durationUs), next.durationUs)
                    let available = max(0, sourceAvailableUs[clip.id] ?? 0)
                    let extensionUs = min(cappedDuration, available)
                    if extensionUs < cappedDuration {
                        diagnostics.append(AVIRAPipelineDiagnostic(
                            severity: .warning,
                            code: .transitionSourceTooShort,
                            message: "The transition after '\(clip.name)' was shortened to \(extensionUs) µs: the source has no more media past the clip's range.",
                            clipID: clip.id
                        ))
                    }
                    if extensionUs > 0 {
                        windows.append(AVIRATransitionWindow(
                            startUs: AVIRATimelineMath.clipEndUs(clip),
                            endUs: AVIRATimelineMath.clipEndUs(clip) + extensionUs,
                            kind: kind,
                            easing: AVIRATransitionEasing(stored: storedSpec.easing),
                            outgoingClipID: clip.id,
                            incomingClipID: next.id,
                            outgoingExtensionUs: extensionUs
                        ))
                        extensions[clip.id, default: 0] += extensionUs
                    }
                    continue
                }
                // No boundary spec between the pair: fall through so edge
                // fades stored on either clip still render where they apply.
            }

            // Clip end with NO successor at all: an outgoing fade renders
            // over the clip's own tail; no media extension needed. A
            // successor that is merely non-adjacent is reported below.
            if let storedSpec = clip.transitionOut, next == nil {
                let capped = min(max(1, storedSpec.durationUs), clip.durationUs)
                if capped > 0 {
                    windows.append(AVIRATransitionWindow(
                        startUs: AVIRATimelineMath.clipEndUs(clip) - capped,
                        endUs: AVIRATimelineMath.clipEndUs(clip),
                        kind: AVIRATransitionKind(storedType: storedSpec.type) == .fadeIn ? .crossDissolve : (AVIRATransitionKind(storedType: storedSpec.type) ?? .fadeOut),
                        easing: AVIRATransitionEasing(stored: storedSpec.easing),
                        outgoingClipID: clip.id,
                        incomingClipID: nil,
                        outgoingExtensionUs: 0
                    ))
                }
            }

            // Clip start with NO predecessor at all: an incoming fade
            // renders over the clip's own head.
            if let storedSpec = clip.transitionIn, previous == nil {
                let capped = min(max(1, storedSpec.durationUs), clip.durationUs)
                if capped > 0 {
                    windows.append(AVIRATransitionWindow(
                        startUs: clip.startUs,
                        endUs: clip.startUs + capped,
                        kind: AVIRATransitionKind(storedType: storedSpec.type) == .fadeOut ? .crossDissolve : (AVIRATransitionKind(storedType: storedSpec.type) ?? .fadeIn),
                        easing: AVIRATransitionEasing(stored: storedSpec.easing),
                        outgoingClipID: nil,
                        incomingClipID: clip.id,
                        outgoingExtensionUs: 0
                    ))
                }
            }

            // A transition stored against a non-adjacent neighbor is reported,
            // never silently dropped.
            if clip.transitionOut != nil, let next, next.startUs != AVIRATimelineMath.clipEndUs(clip) {
                diagnostics.append(AVIRAPipelineDiagnostic(
                    severity: .warning,
                    code: .transitionNotAdjacent,
                    message: "The transition after '\(clip.name)' is skipped: the next clip is not adjacent to it.",
                    clipID: clip.id
                ))
            }
            if let storedSpec = clip.transitionIn, let previous, AVIRATimelineMath.clipEndUs(previous) != clip.startUs {
                diagnostics.append(AVIRAPipelineDiagnostic(
                    severity: .warning,
                    code: .transitionNotAdjacent,
                    message: "The transition into '\(clip.name)' is skipped: the previous clip is not adjacent to it.",
                    clipID: clip.id
                ))
            }
        }

        return Plan(windows: windows, extensionsUs: extensions, diagnostics: diagnostics)
    }
}

// MARK: - Clip render state

/// Everything the compositor needs to render one clip's frame. Derived from
/// the document by the composer; identical data drives preview playback and
/// final export, which is what makes preview and export agree.
public struct AVIRAClipRenderState: Equatable, Sendable {
    public let clipID: String
    public let trackID: Int64
    public let startUs: Int64
    public let endUs: Int64
    public let colorGrade: AVIRAClipColorGrade?
    public let keyframes: [AVIRAKeyframe]
    public let effects: [AVIRAClipEffect]

    public init(
        clipID: String,
        trackID: Int64,
        startUs: Int64,
        endUs: Int64,
        colorGrade: AVIRAClipColorGrade?,
        keyframes: [AVIRAKeyframe],
        effects: [AVIRAClipEffect]
    ) {
        self.clipID = clipID
        self.trackID = trackID
        self.startUs = startUs
        self.endUs = endUs
        self.colorGrade = colorGrade
        self.keyframes = keyframes
        self.effects = effects
    }
}

// MARK: - Per-frame render math (pure, unit-tested)

/// Deterministic per-frame math shared by the compositor and tests.
public enum AVIRAVideoRenderMath {

    /// Parameters applied to one clip's frame at one instant.
    public struct FrameState: Equatable, Sendable {
        public var opacity: Double
        public var scale: Double
        public var rotationDegrees: Double
        /// Normalized 0...1 anchor.
        public var positionX: Double
        public var positionY: Double
        public var colorGrade: AVIRAClipColorGrade?
        public var effects: [AVIRAClipEffect]
    }

    /// Evaluates a clip's animated state at `timelineTimeUs`. Keyframes are
    /// local to the clip (`AVIRAKeyframeEvaluation.evaluate` takes local time).
    public static func frameState(
        for clip: AVIRAClipRenderState,
        timelineTimeUs: Int64
    ) -> FrameState {
        // Build a lightweight clip view for the existing evaluator: it reads
        // base values and keyframes from an AVIRATimelineClip.
        var view = AVIRATimelineClip(
            id: clip.clipID,
            kind: .video,
            name: clip.clipID,
            startUs: clip.startUs,
            durationUs: max(1, clip.endUs - clip.startUs)
        )
        view.colorGrade = clip.colorGrade
        view.keyframes = clip.keyframes
        let localTime = max(0, timelineTimeUs - clip.startUs)

        var state = FrameState(
            opacity: AVIRAKeyframeEvaluation.evaluate(view, parameter: .opacity, localTimeUs: localTime),
            scale: AVIRAKeyframeEvaluation.evaluate(view, parameter: .scale, localTimeUs: localTime),
            rotationDegrees: AVIRAKeyframeEvaluation.evaluate(view, parameter: .rotation, localTimeUs: localTime),
            positionX: AVIRAKeyframeEvaluation.evaluate(view, parameter: .positionX, localTimeUs: localTime),
            positionY: AVIRAKeyframeEvaluation.evaluate(view, parameter: .positionY, localTimeUs: localTime),
            colorGrade: clip.colorGrade,
            effects: clip.effects
        )
        state.opacity = min(1, max(0, state.opacity))
        state.scale = min(8, max(0.05, state.scale))
        return state
    }

    /// Opacity factors for the outgoing and incoming clip inside a transition
    /// window at eased progress `f` (0 = window start, 1 = window end).
    /// Returns (outgoingOpacityFactor, incomingOpacityFactor). The compositor
    /// multiplies each clip's own animated opacity by its factor.
    public static func transitionOpacityFactors(kind: AVIRATransitionKind, progress f: Double) -> (outgoing: Double, incoming: Double) {
        let clamped = min(1, max(0, f))
        switch kind {
        case .crossDissolve:
            return (1 - clamped, clamped)
        case .fadeIn:
            return (1, clamped)
        case .fadeOut:
            return (1 - clamped, 1)
        case .dipToBlack, .dipToWhite:
            // First half: outgoing collapses to the dip color; second half:
            // incoming rises from it.
            if clamped <= 0.5 {
                return (1 - clamped * 2, 0)
            }
            return (0, (clamped - 0.5) * 2)
        case .wipeLeft, .wipeRight, .wipeUp, .wipeDown:
            // A wipe keeps both frames fully opaque; the mask moves.
            return (1, 1)
        case .zoom:
            return (1 - clamped, clamped)
        case .blur:
            return (1 - clamped, clamped)
        }
    }

    /// Core Image gradient mask progress for directional wipes: the mask edge
    /// position as a fraction of the frame dimension along the wipe axis,
    /// drawn so that `incoming` is revealed from the direction implied by the
    /// kind (wipeLeft: incoming enters from the right edge moving left).
    public static func wipeMaskProgress(kind: AVIRATransitionKind, progress f: Double) -> Double {
        let clamped = min(1, max(0, f))
        return clamped
    }

    /// Zoom-transition extra scale factors for (outgoing, incoming) at eased
    /// progress. The outgoing clip pushes toward the viewer while the incoming
    /// clip settles back to 1.
    public static func zoomScaleFactors(progress f: Double) -> (outgoing: Double, incoming: Double) {
        let clamped = min(1, max(0, f))
        return (1 + clamped * 0.15, 1 + (1 - clamped) * 0.15)
    }

    /// Gaussian blur radii (in pixels for a 1080-class frame) for the blur
    /// transition at eased progress.
    public static func blurTransitionRadii(progress f: Double, maxRadius: Double = 40) -> (outgoing: Double, incoming: Double) {
        let clamped = min(1, max(0, f))
        return ((1 - clamped) * maxRadius, clamped * maxRadius)
    }
}

#if canImport(CoreImage)

// MARK: - Core Image mapping (shared by preview and export)

/// Builds the Core Image operation for one clip's frame: color grade, per-clip
/// effect stack, and the animated transform/opacity. Used identically by the
/// playback compositor and the export compositor.
public enum AVIRAVideoEffectMapper {

    /// Applies a clip color grade to a CIImage. Grade values are -100...100.
    public static func applyColorGrade(_ input: CIImage, grade: AVIRAClipColorGrade?) -> CIImage {
        guard let grade, grade != .identity else { return input }
        var output = input

        if abs(grade.exposure) > 0.01 {
            if let filter = CIFilter(name: "CIExposureAdjust") {
                filter.setValue(output, forKey: kCIInputImageKey)
                // ±100 maps to ±1.5 EV, matching the photo engine's contract.
                filter.setValue((grade.exposure / 100.0) * 1.5, forKey: kCIInputEVKey)
                output = filter.outputImage ?? output
            }
        }

        if abs(grade.contrast) > 0.01 || abs(grade.saturation) > 0.01 {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(1.0 + (grade.contrast / 100.0) * 0.5, forKey: kCIInputContrastKey)
                filter.setValue(max(0, min(2, 1.0 + grade.saturation / 100.0)), forKey: kCIInputSaturationKey)
                output = filter.outputImage ?? output
            }
        }

        if abs(grade.temperature) > 0.01 {
            if let filter = CIFilter(name: "CITemperatureAndTint") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(CIVector(x: 6500.0, y: 0.0), forKey: "inputNeutral")
                let shifted = 6500.0 - max(-3000, min(3000, grade.temperature * 20.0))
                filter.setValue(CIVector(x: shifted, y: 0.0), forKey: "inputTargetNeutral")
                output = filter.outputImage ?? output
            }
        }

        return output
    }

    /// Applies the ordered per-clip effect stack. Disabled effects and zero
    /// intensities are skipped; order in the array is application order.
    public static func applyEffects(_ input: CIImage, effects: [AVIRAClipEffect], frameSize: CGSize) -> CIImage {
        var output = input
        for effect in effects where effect.isEnabled && effect.intensity > 0.001 {
            output = applyEffect(output, effect: effect, frameSize: frameSize)
        }
        return output
    }

    public static func applyEffect(_ input: CIImage, effect: AVIRAClipEffect, frameSize: CGSize) -> CIImage {
        let intensity = min(1, max(0, effect.intensity))
        let diagonal = hypot(frameSize.width, frameSize.height)
        switch effect.kind {
        case .vignette:
            if let filter = CIFilter(name: "CIVignette") {
                filter.setValue(input, forKey: kCIInputImageKey)
                filter.setValue(intensity * 2.0, forKey: "inputIntensity")
                filter.setValue(max(1, diagonal * 0.35), forKey: "inputRadius")
                return filter.outputImage ?? input
            }
            return input
        case .filmGrain:
            return applyFilmGrain(input, intensity: intensity)
        case .gaussianBlur:
            return dissolve(input, over: blurred(input, radius: intensity * diagonal * 0.02), weight: 1.0)
        case .sharpen:
            if let filter = CIFilter(name: "CISharpenLuminance") {
                filter.setValue(input, forKey: kCIInputImageKey)
                filter.setValue(intensity * 1.5, forKey: "inputSharpness")
                return filter.outputImage ?? input
            }
            return input
        case .bloom:
            if let filter = CIFilter(name: "CIBloom") {
                filter.setValue(input, forKey: kCIInputImageKey)
                filter.setValue(intensity * 1.0, forKey: "inputIntensity")
                filter.setValue(max(1, diagonal * 0.02 * intensity), forKey: "inputRadius")
                return filter.outputImage ?? input
            }
            return input
        }
    }

    /// Luminance grain: deterministic white noise (CIRandomGenerator) blended
    /// with the frame through soft light at the requested strength.
    private static func applyFilmGrain(_ input: CIImage, intensity: Double) -> CIImage {
        guard let random = CIFilter(name: "CIRandomGenerator"),
              let monochrome = CIFilter(name: "CIColorControls"),
              let softLight = CIFilter(name: "CISoftLightBlendMode") else {
            return input
        }
        // CIRandomGenerator takes no source image.
        guard let noise = random.outputImage?.cropped(to: input.extent) else { return input }
        monochrome.setValue(noise, forKey: kCIInputImageKey)
        monochrome.setValue(1.0, forKey: kCIInputSaturationKey)
        monochrome.setValue(0.45, forKey: kCIInputContrastKey)
        let grain = monochrome.outputImage ?? noise
        softLight.setValue(input, forKey: kCIInputImageKey)
        softLight.setValue(grain, forKey: kCIInputBackgroundImageKey)
        guard let blended = softLight.outputImage else { return input }
        return dissolve(input, over: blended, weight: intensity)
    }

    /// Crossfades `top` over `base` at `weight` (0 = base, 1 = top).
    static func dissolve(_ base: CIImage, over top: CIImage, weight: Double) -> CIImage {
        guard weight < 0.999 else { return top }
        guard weight > 0.001 else { return base }
        if let filter = CIFilter(name: "CIDissolveTransition") {
            filter.setValue(base, forKey: "inputImage")
            filter.setValue(top, forKey: "inputTargetImage")
            filter.setValue(NSNumber(value: weight), forKey: "inputTime")
            return filter.outputImage ?? base
        }
        return base
    }

    static func blurred(_ input: CIImage, radius: Double) -> CIImage {
        guard radius > 0.25 else { return input }
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        var output = filter.outputImage ?? input
        // CIGaussianBlur extends the extent; re-clamp to the original frame.
        output = output.cropped(to: input.extent)
        return output
    }
}

#endif
