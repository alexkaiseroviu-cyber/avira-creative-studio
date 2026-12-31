import SwiftUI
import AVIRAStudioCore

/// Non-destructive interactive brush overlay aligned to normalized image coordinates [0, 1].
/// Keeps strokes locked to the underlying image during zoom and pan, and owns drag input
/// when brush mode is active so edge-navigation gestures never conflict.
struct AVIRABrushOverlayView: View {
    @Binding var mask: AVIRABrushMaskState
    let settings: AVIRABrushSettings
    let zoomScale: Double
    let panOffset: CGSize
    let isInteractive: Bool

    @State private var activePoints: [AVIRABrushPoint] = []

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(origin: .zero, size: geo.size)
            Canvas { context, size in
                for stroke in mask.strokes {
                    draw(stroke: stroke, in: &context, rect: CGRect(origin: .zero, size: size))
                }
                if !activePoints.isEmpty {
                    let liveStroke = AVIRABrushStroke(points: activePoints, settings: settings)
                    draw(stroke: liveStroke, in: &context, rect: CGRect(origin: .zero, size: size))
                }
            }
            .allowsHitTesting(isInteractive)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isInteractive else { return }
                        if let pt = AVIRABrushCoordinateMapper.viewToNormalizedImage(
                            viewX: value.location.x,
                            viewY: value.location.y,
                            imageOriginX: rect.minX,
                            imageOriginY: rect.minY,
                            imageWidth: rect.width,
                            imageHeight: rect.height,
                            zoomScale: max(1.0, zoomScale),
                            panOffsetX: panOffset.width,
                            panOffsetY: panOffset.height
                        ) {
                            activePoints.append(pt)
                        }
                    }
                    .onEnded { _ in
                        guard isInteractive, !activePoints.isEmpty else { return }
                        let stroke = AVIRABrushStroke(points: activePoints, settings: settings)
                        mask.addStroke(stroke)
                        activePoints.removeAll()
                    }
            )
        }
        .accessibilityLabel((isInteractive ? "Brush retouch canvas active" : "Brush retouch overlay").aviraLocalized)
    }

    private func draw(stroke: AVIRABrushStroke, in context: inout GraphicsContext, rect: CGRect) {
        guard !stroke.points.isEmpty else { return }
        var path = Path()
        for (index, norm) in stroke.points.enumerated() {
            let pt = AVIRABrushCoordinateMapper.normalizedImageToView(
                point: norm,
                imageOriginX: rect.minX,
                imageOriginY: rect.minY,
                imageWidth: rect.width,
                imageHeight: rect.height,
                zoomScale: max(1.0, zoomScale),
                panOffsetX: panOffset.width,
                panOffsetY: panOffset.height
            )
            let cgPoint = CGPoint(x: pt.x, y: pt.y)
            if index == 0 {
                path.move(to: cgPoint)
            } else {
                path.addLine(to: cgPoint)
            }
        }

        let effectiveOpacity = stroke.settings.opacity * stroke.settings.flow
        let strokeColor: Color = stroke.settings.isEraser
            ? AVIRADesignSystem.canvas.opacity(effectiveOpacity)
            : Color(aviraHex: stroke.settings.colorHex).opacity(effectiveOpacity)

        let width = CGFloat(stroke.settings.size * max(1.0, zoomScale))
        if stroke.settings.feathering > 0.05 {
            context.addFilter(.blur(radius: CGFloat(stroke.settings.feathering * 6.0)))
        }
        context.stroke(
            path,
            with: .color(strokeColor),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        )
    }
}

extension Color {
    init(aviraHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
