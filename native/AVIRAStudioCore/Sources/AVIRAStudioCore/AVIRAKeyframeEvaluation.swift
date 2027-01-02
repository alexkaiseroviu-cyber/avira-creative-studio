import Foundation

/// Keyframe evaluation twin of `features/timeline/model.ts`. Cubic Bézier
/// easing matches the C++ core (`cubic_bezier_easing`) against the same
/// conformance vectors.
public enum AVIRAKeyframeEvaluation {
    public static func baseValue(for clip: AVIRATimelineClip, parameter: AVIRAKeyframeParameter) -> Double {
        switch parameter {
        case .positionX: return clip.positionX
        case .positionY: return clip.positionY
        case .opacity: return clip.opacity
        case .scale: return clip.scale ?? 1
        case .rotation: return clip.rotation ?? 0
        case .volume: return clip.volume ?? 1
        }
    }

    /// Cubic Bézier easing over a segment: endpoints are fixed at (0,0) and
    /// (1,1). Solves the curve parameter for x with Newton iterations and a
    /// bisection fallback, then returns y.
    public static func cubicBezierEasing(x: Double, controlPoints: [Double]) -> Double {
        let x1 = controlPoints.count > 0 ? controlPoints[0] : 0
        let y1 = controlPoints.count > 1 ? controlPoints[1] : 0
        let x2 = controlPoints.count > 2 ? controlPoints[2] : 1
        let y2 = controlPoints.count > 3 ? controlPoints[3] : 1
        let clampedX = min(1, max(0, x))
        if clampedX == 0 || clampedX == 1 { return clampedX }

        func sampleX(_ t: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t
        }
        func sampleY(_ t: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t
        }
        func sampleDerivativeX(_ t: Double) -> Double {
            3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2)
        }

        var t = clampedX
        for _ in 0..<8 {
            let error = sampleX(t) - clampedX
            if abs(error) < 1e-6 { return sampleY(t) }
            let derivative = sampleDerivativeX(t)
            if abs(derivative) < 1e-6 { break }
            t -= error / derivative
            if t < 0 || t > 1 { break }
        }

        var low = 0.0
        var high = 1.0
        t = clampedX
        for _ in 0..<24 {
            let value = sampleX(t)
            if abs(value - clampedX) < 1e-6 { break }
            if value < clampedX { low = t } else { high = t }
            t = (low + high) / 2
        }
        return sampleY(t)
    }

    public static func evaluate(_ clip: AVIRATimelineClip, parameter: AVIRAKeyframeParameter, localTimeUs: Int64) -> Double {
        let frames = clip.keyframes
            .filter { $0.parameter == parameter }
            .sorted { $0.timeUs < $1.timeUs }
        guard let first = frames.first, let last = frames.last else {
            return baseValue(for: clip, parameter: parameter)
        }
        if localTimeUs <= first.timeUs { return first.value }
        if localTimeUs >= last.timeUs { return last.value }
        guard let rightIndex = frames.firstIndex(where: { $0.timeUs >= localTimeUs }), rightIndex > 0 else {
            return last.value
        }
        let left = frames[rightIndex - 1]
        let right = frames[rightIndex]
        let span = Double(right.timeUs - left.timeUs)
        let t = span == 0 ? 0 : Double(localTimeUs - left.timeUs) / span
        if left.interpolation == .hold { return left.value }
        let eased: Double
        if left.interpolation == .bezier, let controlPoints = left.controlPoints {
            eased = cubicBezierEasing(x: t, controlPoints: controlPoints)
        } else {
            eased = t
        }
        return left.value + (right.value - left.value) * eased
    }
}