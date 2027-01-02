import Foundation
import AVFoundation
import CoreImage
import CoreVideo
import CoreGraphics

/// The authoritative native video renderer for AVIRA timelines.
///
/// One compositor renders preview playback and final export, so an effect,
/// color grade, keyframe animation, or transition looks the same in the
/// editor and in the exported file. It receives one composition track per
/// primary-track clip (built by `AVIRATimelineComposer`) and composites the
/// active frame(s) with Core Image:
///
/// - Per-clip color grade (`AVIRAClipColorGrade`).
/// - Ordered per-clip effect stack (`AVIRAClipEffect`).
/// - Keyframed opacity, scale, rotation, and position
///   (`AVIRAKeyframeEvaluation`, cubic Bézier easing included).
/// - Transitions from `AVIRATransitionPlanner` windows: cross dissolve,
///   fades, dips, directional wipes, zoom, and blur.
///
/// Frames for gaps between clips render as the background color (black),
/// never as garbage, and nothing is silently dropped: the composer reports
/// every degraded feature as a diagnostic.
public final class AVIRATransitionCompositor: NSObject, AVVideoCompositing {

    public struct Context: Sendable {
        public let clips: [AVIRAClipRenderState]
        public let transitions: [AVIRATransitionWindow]
        public let canvas: AVIRACanvas
        /// Default black. Dip-to-white renders its own dip color per frame.
        public let backgroundIsBlack: Bool

        public init(
            clips: [AVIRAClipRenderState],
            transitions: [AVIRATransitionWindow],
            canvas: AVIRACanvas,
            backgroundIsBlack: Bool = true
        ) {
            self.clips = clips
            self.transitions = transitions
            self.canvas = canvas
            self.backgroundIsBlack = backgroundIsBlack
        }
    }

    private let context: Context
    private let renderContext = CIContext(options: [.cacheIntermediates: false])
    private let outputColorSpace = CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()

    public init(context: Context) {
        self.context = context
        super.init()
    }

    // MARK: AVVideoCompositing

    public var sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]

    public var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]

    public func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    public func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        render(asynchronouslyVideoCompositionRequest: request)
    }

    public func render(asynchronouslyVideoCompositionRequest request: AVAsynchronousVideoCompositionRequest) {
        if cancelled {
            request.finish(with: CancelledRenderError())
            return
        }

        let timeUs = Int64((request.compositionTime.seconds * 1_000_000).rounded())

        do {
            let buffer = try renderFrame(atTimeUs: timeUs, request: request)
            request.finish(withComposedVideoFrame: buffer)
        } catch {
            request.finish(with: error)
        }
    }

    private struct CancelledRenderError: Error {}

    private struct RenderContextUnavailable: Error {}

    private var cancelled = false

    public func startVideoComposition(_ videoComposition: AVVideoComposition) {
        cancelled = false
    }

    public func cancelAllPendingVideoCompositionRequests() {
        cancelled = true
    }

    // MARK: - Frame composition

    private func renderFrame(atTimeUs timeUs: Int64, request: AVAsynchronousVideoCompositionRequest) throws -> CVPixelBuffer {
        let canvasSize = CGSize(width: context.canvas.width, height: context.canvas.height)
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: CGRect(origin: .zero, size: canvasSize))

        let activeClipIDs = activeClipIDs(atTimeUs: timeUs)

        // Base clip: the one whose range contains the time; during a
        // transition window both boundary clips are active.
        var rendered: [(state: AVIRAClipRenderState, image: CIImage, frameState: AVIRAVideoRenderMath.FrameState)] = []
        for clip in context.clips where activeClipIDs.contains(clip.clipID) {
            guard let source = request.sourceFrame(byTrackID: CMPersistentTrackID(truncatingIfNeeded: clip.trackID)) else { continue }
            var image = CIImage(cvPixelBuffer: source)
            image = fitToCanvas(image, canvasSize: canvasSize)
            let state = AVIRAVideoRenderMath.frameState(for: clip, timelineTimeUs: timeUs)
            image = AVIRAVideoEffectMapper.applyColorGrade(image, grade: state.colorGrade)
            image = AVIRAVideoEffectMapper.applyEffects(image, effects: state.effects, frameSize: canvasSize)
            image = applyAnimatedGeometry(
                image,
                state: state,
                canvasSize: canvasSize
            )
            rendered.append((clip, image, state))
        }

        func renderedState(forClipID id: String) -> (state: AVIRAClipRenderState, image: CIImage, frameState: AVIRAVideoRenderMath.FrameState)? {
            rendered.first(where: { $0.state.clipID == id })
        }

        // Transition blending.
        var output: CIImage?
        var outputOpacity: Double = 1
        if let window = context.transitions.first(where: { timeUs >= $0.startUs && timeUs < $0.endUs }) {
            let f = window.easedProgress(at: timeUs)
            let factors = AVIRAVideoRenderMath.transitionOpacityFactors(kind: window.kind, progress: f)
            let outgoing = window.outgoingClipID.flatMap { renderedState(forClipID: $0) }
            let incoming = window.incomingClipID.flatMap { renderedState(forClipID: $0) }

            switch window.kind {
            case .wipeLeft, .wipeRight, .wipeUp, .wipeDown:
                output = applyWipe(
                    outgoing: outgoing.map { faded($0.image, opacity: $0.frameState.opacity) },
                    incoming: incoming.map { faded($0.image, opacity: $0.frameState.opacity) },
                    kind: window.kind, progress: f, canvasSize: canvasSize
                )
            case .blur:
                output = applyBlurTransition(
                    outgoing: outgoing.map { faded($0.image, opacity: $0.frameState.opacity) },
                    incoming: incoming.map { faded($0.image, opacity: $0.frameState.opacity) },
                    progress: f, canvasSize: canvasSize
                )
            case .zoom:
                let scales = AVIRAVideoRenderMath.zoomScaleFactors(progress: f)
                if let out = outgoing {
                    let scaled = transform(out.image, extraScale: scales.outgoing, canvasSize: canvasSize)
                    output = faded(scaled, opacity: out.frameState.opacity * factors.outgoing)
                }
                if let inEntry = incoming {
                    let scaled = transform(inEntry.image, extraScale: scales.incoming, canvasSize: canvasSize)
                    let fadedIn = faded(scaled, opacity: inEntry.frameState.opacity * factors.incoming)
                    output = output.map { $0.composited(over: fadedIn) } ?? fadedIn
                }
            default:
                output = composeBlend(
                    outgoing: outgoing.map { entry in faded(entry.image, opacity: entry.frameState.opacity * factors.outgoing) },
                    incoming: incoming.map { entry in faded(entry.image, opacity: entry.frameState.opacity * factors.incoming) },
                    outgoingFactor: 1, incomingFactor: 1
                )
            }

            // Dip-to-white renders the white dip underneath the collapsing
            // frames. (Dip-to-black needs nothing: the compositor canvas is
            // already black.)
            if window.kind == .dipToWhite, let base = output {
                let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(origin: .zero, size: canvasSize))
                output = base.composited(over: white)
            }
        } else {
            // Outside transitions: the single active clip.
            if let entry = rendered.first {
                output = entry.image
                outputOpacity = entry.frameState.opacity
            }
        }

        var finalImage = output ?? black
        if outputOpacity < 0.999 {
            finalImage = faded(finalImage, opacity: outputOpacity)
        }

        // Compositor output always lives on an opaque black canvas.
        let composited = finalImage.composited(over: black)

        guard let destination = request.renderContext.newPixelBuffer() else {
            throw RenderContextUnavailable()
        }
        renderContext.render(
            composited,
            to: destination,
            bounds: CGRect(origin: .zero, size: canvasSize),
            colorSpace: outputColorSpace
        )
        return destination
    }

    /// Clips whose media is on screen at `timeUs`: the containing clip, plus
    /// the boundary pair during a transition window.
    func activeClipIDs(atTimeUs timeUs: Int64) -> Set<String> {
        var ids = Set<String>()
        for clip in context.clips where timeUs >= clip.startUs && timeUs < clip.endUs {
            ids.insert(clip.clipID)
        }
        if let window = context.transitions.first(where: { timeUs >= $0.startUs && timeUs < $0.endUs }) {
            if let outgoing = window.outgoingClipID { ids.insert(outgoing) }
            if let incoming = window.incomingClipID { ids.insert(incoming) }
        }
        return ids
    }

    /// Aspect-fits a source frame into the canvas, centered. Uses the frame's
    /// actual pixel size so every resolution and orientation renders correctly.
    private func fitToCanvas(_ image: CIImage, canvasSize: CGSize) -> CIImage {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0, canvasSize.width > 0, canvasSize.height > 0 else {
            return image
        }
        let scale = min(canvasSize.width / extent.width, canvasSize.height / extent.height)
        var transformed = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let fitted = transformed.extent
        transformed = transformed.transformed(by: CGAffineTransform(
            translationX: (canvasSize.width - fitted.width) / 2 - fitted.origin.x,
            y: (canvasSize.height - fitted.height) / 2 - fitted.origin.y
        ))
        return transformed
    }

    private func applyAnimatedGeometry(
        _ image: CIImage,
        state: AVIRAVideoRenderMath.FrameState,
        canvasSize: CGSize
    ) -> CIImage {
        guard state.scale != 1 || state.rotationDegrees != 0 || state.positionX != 0.5 || state.positionY != 0.5 else {
            return image
        }
        return transform(image, extraScale: state.scale, rotationDegrees: state.rotationDegrees, positionX: state.positionX, positionY: state.positionY, canvasSize: canvasSize)
    }

    private func transform(
        _ image: CIImage,
        extraScale: Double,
        rotationDegrees: Double = 0,
        positionX: Double = 0.5,
        positionY: Double = 0.5,
        canvasSize: CGSize
    ) -> CIImage {
        let extent = image.extent
        let center = CGPoint(x: extent.midX, y: extent.midY)
        var transform = CGAffineTransform.identity
        // Move to a stable anchor, scale, rotate, then offset by the
        // normalized position delta around the frame center.
        let positionOffset = CGPoint(
            x: (positionX - 0.5) * canvasSize.width,
            y: (positionY - 0.5) * canvasSize.height
        )
        transform = transform.translatedBy(x: positionOffset.x, y: positionOffset.y)
        if abs(rotationDegrees) > 0.001 {
            let radians = CGFloat(rotationDegrees) * .pi / 180
            transform = transform.rotated(by: radians)
        }
        let scale = CGFloat(max(0.05, min(8, extraScale)))
        transform = transform.scaledBy(x: scale, y: scale)
        // Scale and rotate around the frame center.
        let aroundCenter = CGAffineTransform(translationX: center.x, y: center.y)
            .concatenating(transform)
            .concatenating(CGAffineTransform(translationX: -center.x, y: -center.y))
        return image.transformed(by: aroundCenter)
    }

    /// Standard opacity blend of the two boundary frames.
    private func composeBlend(
        outgoing: CIImage?,
        incoming: CIImage?,
        outgoingFactor: Double,
        incomingFactor: Double
    ) -> CIImage? {
        var result: CIImage?
        if let outgoing, outgoingFactor > 0.001 {
            result = outgoing
        }
        if let incoming, incomingFactor > 0.001 {
            let faded = incoming.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(incomingFactor)),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            ])
            result = result.map { $0.composited(over: faded) } ?? faded
        }
        return result
    }

    /// Directional wipe: the incoming frame is revealed behind a moving linear
    /// gradient mask. wipeLeft: incoming enters from the right edge; wipeUp:
    /// from the bottom edge.
    private func applyWipe(
        outgoing: CIImage?,
        incoming: CIImage?,
        kind: AVIRATransitionKind,
        progress: Double,
        canvasSize: CGSize
    ) -> CIImage? {
        guard let outgoing, let incoming else {
            return composeBlend(outgoing: outgoing, incoming: incoming, outgoingFactor: 1, incomingFactor: 1)
        }
        let f = CGFloat(min(1, max(0, progress)))
        let size = canvasSize
        let startPoint: CGPoint
        let endPoint: CGPoint
        switch kind {
        case .wipeLeft:
            // Mask goes from x = width (nothing incoming) to x = 0 (all incoming).
            startPoint = CGPoint(x: size.width, y: 0)
            endPoint = CGPoint(x: 0, y: 0)
        case .wipeRight:
            startPoint = CGPoint(x: 0, y: 0)
            endPoint = CGPoint(x: size.width, y: 0)
        case .wipeUp:
            startPoint = CGPoint(x: 0, y: 0)
            endPoint = CGPoint(x: 0, y: size.height)
        case .wipeDown:
            startPoint = CGPoint(x: 0, y: size.height)
            endPoint = CGPoint(x: 0, y: 0)
        default:
            startPoint = CGPoint(x: size.width, y: 0)
            endPoint = CGPoint(x: 0, y: 0)
        }
        // Core Image's coordinate origin is bottom-left; gradient runs from
        // white (incoming fully visible) to black across the moving edge.
        let edgePoint = CGPoint(
            x: startPoint.x + (endPoint.x - startPoint.x) * f,
            y: startPoint.y + (endPoint.y - startPoint.y) * f
        )
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(cgPoint: edgePoint),
            "inputColor0": CIColor(red: 1, green: 1, blue: 1),
            "inputPoint1": CIVector(cgPoint: endPoint),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0),
        ])?.outputImage?
            .cropped(to: CGRect(origin: .zero, size: size))
        guard let mask = gradient else { return incoming }
        return CIFilter(name: "CIBlendWithMask", parameters: [
            kCIInputImageKey: incoming,
            kCIInputBackgroundImageKey: outgoing,
            kCIInputMaskImageKey: mask,
        ])?.outputImage
    }

    /// Blur transition: the outgoing frame blurs away while the incoming
    /// frame resolves from blur, crossfaded.
    private func applyBlurTransition(
        outgoing: CIImage?,
        incoming: CIImage?,
        progress: Double,
        canvasSize: CGSize
    ) -> CIImage? {
        let radii = AVIRAVideoRenderMath.blurTransitionRadii(progress: progress, maxRadius: canvasSize.width * 0.04)
        var result: CIImage?
        if let outgoing, radii.outgoing >= 0.25 {
            result = AVIRAVideoEffectMapper.blurred(outgoing, radius: radii.outgoing)
        } else if let outgoing {
            result = outgoing
        }
        if let incoming {
            let blurred = radii.incoming >= 0.25 ? AVIRAVideoEffectMapper.blurred(incoming, radius: radii.incoming) : incoming
            let factors = AVIRAVideoRenderMath.transitionOpacityFactors(kind: .blur, progress: progress)
            result = result.map { current in
                current.composited(over: faded(blurred, opacity: factors.incoming))
            } ?? faded(blurred, opacity: factors.incoming)
        }
        return result
    }

    private func faded(_ image: CIImage, opacity: Double) -> CIImage {
        guard opacity < 0.999 else { return image }
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(opacity)),
        ])
    }
}

private extension CIVector {
    convenience init(cgPoint: CGPoint) {
        self.init(x: cgPoint.x, y: cgPoint.y)
    }
}
