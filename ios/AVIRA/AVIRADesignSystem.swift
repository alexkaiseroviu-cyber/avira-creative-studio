import SwiftUI
import UIKit
import AVIRAStudioCore

/// Shared design tokens and reusable controls for the native SwiftUI shell.
/// Mirrors the visual language of AVIRANativeProjectsView and
/// AVIRANativeWorkspaceView so every slice of the native Apple migration
/// renders from one system.
enum AVIRADesignSystem {

  // MARK: - Palette

  static let background = Color(red: 0.035, green: 0.035, blue: 0.043)
  static let surface = Color(red: 0.071, green: 0.071, blue: 0.082)
  static let raised = Color(red: 0.102, green: 0.102, blue: 0.122)
  static let border = Color(red: 0.164, green: 0.164, blue: 0.196)
  static let primaryText = Color(red: 0.949, green: 0.957, blue: 0.968)
  static let secondaryText = Color(red: 0.612, green: 0.639, blue: 0.686)
  static let accent = Color(red: 0.220, green: 0.741, blue: 0.973)
  static let success = Color(red: 0.220, green: 0.831, blue: 0.580)
  static let danger = Color(red: 0.937, green: 0.325, blue: 0.312)

  // MARK: - Type

  static let titleFont = Font.custom("AVIRADisplayPrototype-Regular", size: 30)
  static let sectionFont = Font.custom("AVIRADisplayPrototype-Regular", size: 20)
  static let bodyFont = Font.custom("AVIRAStudioSansPrototype-Regular", size: 15)
  static let captionFont = Font.custom("AVIRAStudioSansPrototype-Regular", size: 12)

  // MARK: - Haptics

  /// Central haptic hook. Every native surface triggers feedback through this
  /// function so the feedback-settings toggle in the shell profile governs all
  /// of them.
  static func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    guard UserDefaults.standard.object(forKey: "AVIRAHapticsEnabled") as? Bool ?? true else { return }
    UIImpactFeedbackGenerator(style: style).impactOccurred()
  }
}

// MARK: - Section header

struct AVIRASectionHeader: View {
  let title: String

  var body: some View {
    Text(title.uppercased())
      .font(AVIRADesignSystem.captionFont)
      .tracking(2.5)
      .foregroundStyle(AVIRADesignSystem.secondaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
  }
}

// MARK: - Brand mark

/// Original AVIRA kinetic-prism artwork, drawn as vector paths.
///
/// This is AVIRA-owned brand artwork, NOT an SF Symbol. (Phase 11 finding:
/// AVIRAPrismMark previously rendered `square.on.rectangle.rotated` as its
/// central graphic, which made a system glyph stand in for the brand.) The
/// geometry is shared by every AVIRA brand mark so proportions stay identical
/// across appearances.
struct AVIRAKineticPrismArtwork: View {

  /// Dark faces for bright containers (the gradient rounded square), light
  /// faces for dark surfaces (the Projects toolbar and empty states).
  enum Style {
    case onLightContainer
    case onDarkSurface
  }

  var style: Style = .onLightContainer

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let height = geometry.size.height
      ZStack {
        // Top face
        Path { path in
          path.move(to: CGPoint(x: width * 0.5, y: height * 0.07))
          path.addLine(to: CGPoint(x: width * 0.88, y: height * 0.28))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.addLine(to: CGPoint(x: width * 0.12, y: height * 0.28))
          path.closeSubpath()
        }
        .fill(topFaceFill)
        // Left facet
        Path { path in
          path.move(to: CGPoint(x: width * 0.12, y: height * 0.28))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
          path.closeSubpath()
        }
        .fill(leftFaceFill)
        // Right facet
        Path { path in
          path.move(to: CGPoint(x: width * 0.88, y: height * 0.28))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
          path.closeSubpath()
        }
        .fill(rightFaceFill)
        // Facet edges
        Path { path in
          path.move(to: CGPoint(x: width * 0.5, y: height * 0.07))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.move(to: CGPoint(x: width * 0.12, y: height * 0.28))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.addLine(to: CGPoint(x: width * 0.88, y: height * 0.28))
          path.move(to: CGPoint(x: width * 0.5, y: height * 0.5))
          path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.93))
        }
        .stroke(edgeStroke, lineWidth: max(1, width * 0.025))
      }
    }
    .accessibilityHidden(true)
  }

  private var topFaceFill: AnyShapeStyle {
    switch style {
    case .onLightContainer:
      return AnyShapeStyle(Color.black.opacity(0.85))
    case .onDarkSurface:
      return AnyShapeStyle(
        LinearGradient(
          colors: [AVIRADesignSystem.primaryText, AVIRADesignSystem.accent],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      )
    }
  }

  private var leftFaceFill: Color {
    switch style {
    case .onLightContainer: return Color.black.opacity(0.62)
    case .onDarkSurface: return AVIRADesignSystem.surface
    }
  }

  private var rightFaceFill: Color {
    switch style {
    case .onLightContainer: return Color.black.opacity(0.42)
    case .onDarkSurface: return AVIRADesignSystem.raised
    }
  }

  private var edgeStroke: Color {
    switch style {
    case .onLightContainer: return Color.black.opacity(0.9)
    case .onDarkSurface: return AVIRADesignSystem.primaryText.opacity(0.8)
    }
  }
}

/// Native prism mark shared by the shell, the create flow, and the profile.
/// The central graphic is AVIRA's original kinetic-prism vector artwork; it
/// must never be replaced with an SF Symbol (see
/// docs/AVIRA_ICONOGRAPHY_STANDARD.md).
struct AVIRAPrismMark: View {
  var size: CGFloat = 48

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        .fill(
          LinearGradient(
            colors: [AVIRADesignSystem.accent, AVIRADesignSystem.success],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
        )
        .overlay {
          AVIRAKineticPrismArtwork(style: .onLightContainer)
            .padding(size * 0.16)
        }
        .overlay(
          RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
        )
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("A.V.I.R.A. kinetic prism")
  }
}

// MARK: - Cards and buttons

struct AVIRACard<Content: View>: View {
  let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    content
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .fill(AVIRADesignSystem.surface)
          .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
              .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
          )
      )
  }
}

/// Non-interactive visual label styled like `AVIRAPrimaryButton`.
/// Use this inside controls that own their own tap gesture (such as
/// `PhotosPicker`) so a nested `Button` does not swallow the tap.
struct AVIRAPrimaryButtonLabel: View {
  let title: String
  var isLoading = false

  var body: some View {
    HStack(spacing: 10) {
      if isLoading {
        ProgressView()
          .tint(.black.opacity(0.8))
      }
      Text(title)
        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
        .foregroundStyle(.black.opacity(0.85))
    }
    .frame(maxWidth: .infinity, minHeight: 50)
    .background(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(
          LinearGradient(
            colors: [AVIRADesignSystem.accent, AVIRADesignSystem.success],
            startPoint: .leading,
            endPoint: .trailing
          )
        )
    )
    .opacity(isLoading ? 0.8 : 1)
  }
}

struct AVIRAPrimaryButton: View {
  let title: String
  var isLoading = false
  let action: () -> Void

  var body: some View {
    Button {
      AVIRADesignSystem.haptic(.medium)
      action()
    } label: {
      AVIRAPrimaryButtonLabel(title: title, isLoading: isLoading)
    }
    .buttonStyle(.plain)
    .disabled(isLoading)
  }
}

/// Non-interactive visual label styled like `AVIRAGhostButton`.
/// Use inside `PhotosPicker` so a nested `Button` does not swallow taps.
struct AVIRAGhostButtonLabel: View {
  let title: String
  var symbol: AVIRASymbol? = nil

  var body: some View {
    HStack(spacing: 8) {
      if let symbol {
        AVIRASymbolView(symbol: symbol, size: 15, weight: .medium, tint: AVIRADesignSystem.primaryText)
      }
      Text(title)
        .font(AVIRADesignSystem.bodyFont.weight(.medium))
        .foregroundStyle(AVIRADesignSystem.primaryText)
    }
    .frame(maxWidth: .infinity, minHeight: 48)
    .background(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(AVIRADesignSystem.raised)
        .overlay(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
        )
    )
  }
}

struct AVIRAGhostButton: View {
  let title: String
  var symbol: AVIRASymbol? = nil
  let action: () -> Void

  var body: some View {
    Button {
      AVIRADesignSystem.haptic(.light)
      action()
    } label: {
      AVIRAGhostButtonLabel(title: title, symbol: symbol)
    }
    .buttonStyle(.plain)
  }
}

// MARK: - SF Symbol resolver

/// Resolves a semantic catalog entry to the SF Symbol name that actually
/// renders on the running OS, honoring the catalog's availability fallback.
enum AVIRASymbolResolver {

  /// The name to render for `symbol` on this OS, or nil when neither the
  /// primary name nor the fallback is available. Returning nil means the
  /// caller renders nothing — never a broken glyph — and the symbol audit
  /// reports the gap so it cannot go unnoticed before release.
  static func resolvedName(for symbol: AVIRASymbol) -> String? {
    if UIImage(systemName: symbol.symbolName) != nil {
      return symbol.symbolName
    }
    if let fallback = symbol.fallbackSymbolName,
       UIImage(systemName: fallback) != nil {
      #if DEBUG
      NSLog("AVIRASymbols: '\(symbol.symbolName)' unavailable on this OS; using fallback '\(fallback)'")
      #endif
      return fallback
    }
    #if DEBUG
    NSLog("AVIRASymbols: '\(symbol.symbolName)' unresolved and no fallback available — rendering nothing")
    assertionFailure("AVIRASymbol \(symbol) has no resolvable symbol on this OS")
    #endif
    return nil
  }

  /// True when the primary SF Symbol name renders on this OS.
  static func resolvesPrimarily(_ symbol: AVIRASymbol) -> Bool {
    UIImage(systemName: symbol.symbolName) != nil
  }
}

// MARK: - Reusable symbol component

/// The one component the native interface uses to render SF Symbols.
///
/// Renders the resolved name for its semantic `symbol`, applies the AVIRA
/// standard sizing rules, keeps decorative symbols silent for VoiceOver, and
/// degrades to the catalog's availability fallback instead of a blank frame.
struct AVIRASymbolView: View {
  let symbol: AVIRASymbol

  /// Explicit point size. Nil renders at the component's 17 pt standard,
  /// which tracks the body text style for Dynamic Type.
  var size: CGFloat? = nil
  var weight: Font.Weight = .regular
  var scale: Image.Scale = .medium
  var renderingMode: SymbolRenderingMode = .monochrome
  var tint: Color? = nil
  /// Decorative glyphs carry no VoiceOver announcement. Nil follows the
  /// catalog's default for the symbol.
  var isDecorative: Bool? = nil

  var body: some View {
    Group {
      if let name = AVIRASymbolResolver.resolvedName(for: symbol) {
        Image(systemName: name)
          .font(.system(size: size ?? 17, weight: weight))
          .imageScale(scale)
          .symbolRenderingMode(renderingMode)
          .foregroundStyle(tint ?? Color.primary)
      }
    }
    .accessibilityHidden(decorative)
    .accessibilityLabel(decorative ? "" : (symbol.accessibilityLabel ?? ""))
  }

  private var decorative: Bool { isDecorative ?? symbol.isDecorative }
}

// MARK: - Symbol audit

/// Runtime audit of the whole catalog against the OS symbol machinery.
enum AVIRASymbolAudit {

  enum Status: Equatable {
    /// The primary SF Symbol name renders.
    case resolved
    /// The availability fallback renders.
    case resolvedWithFallback(fallback: String)
    /// Nothing renders — the diagnostics screen flags this as MISSING.
    case missing
  }

  struct Report: Identifiable {
    let symbol: AVIRASymbol
    let status: Status

    var id: AVIRASymbol { symbol }
  }

  static func run() -> [Report] {
    AVIRASymbol.allCases.map { symbol in
      if AVIRASymbolResolver.resolvesPrimarily(symbol) {
        return Report(symbol: symbol, status: .resolved)
      }
      if let fallback = symbol.fallbackSymbolName,
         UIImage(systemName: fallback) != nil {
        return Report(symbol: symbol, status: .resolvedWithFallback(fallback: fallback))
      }
      return Report(symbol: symbol, status: .missing)
    }
  }

  static func missingCount(in reports: [Report]) -> Int {
    reports.filter { $0.status == .missing }.count
  }
}

// MARK: - Symbol diagnostics screen

/// Development-only screen that renders every catalog symbol live and reports
/// resolution status. Enabled by launching the app with the
/// `-AVIRASymbolDiagnostics` launch argument; the iOS Simulator UI test uses
/// it to verify every mapping on the real runtime.
struct AVIRASymbolDiagnosticsView: View {

  static let launchArgument = "-AVIRASymbolDiagnostics"
  static var isEnabled: Bool {
    ProcessInfo.processInfo.arguments.contains(launchArgument)
  }

  @State private var reports: [AVIRASymbolAudit.Report] = []

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(statusSummary)
            .font(.system(size: 13, weight: .semibold, design: .monospaced))
            .foregroundStyle(statusSummaryColor)
            .accessibilityIdentifier("symbol-diagnostics-status")
        }
        ForEach(AVIRASymbol.Category.allCases, id: \.self) { category in
          Section(category.rawValue.uppercased()) {
            ForEach(reports.filter { $0.symbol.category == category }) { report in
              symbolRow(report)
            }
          }
        }
      }
      .navigationTitle("Symbol Diagnostics")
      .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.dark)
    .onAppear {
      if reports.isEmpty { reports = AVIRASymbolAudit.run() }
    }
  }

  private var statusSummary: String {
    let missing = AVIRASymbolAudit.missingCount(in: reports)
    let fallbacks = reports.filter {
      if case .resolvedWithFallback = $0.status { return true }
      return false
    }.count
    return "MISSING \(missing) · FALLBACK \(fallbacks) · TOTAL \(reports.count)"
  }

  private var statusSummaryColor: Color {
    AVIRASymbolAudit.missingCount(in: reports) == 0 ? Color.green : Color.red
  }

  private func symbolRow(_ report: AVIRASymbolAudit.Report) -> some View {
    HStack(spacing: 14) {
      AVIRASymbolView(
        symbol: report.symbol,
        size: 20,
        weight: .medium,
        tint: report.status == .missing ? Color.red : Color.accentColor
      )
      .frame(width: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text("\(report.symbol)")
          .font(.system(size: 13, weight: .semibold, design: .monospaced))
          .foregroundStyle(.white)
        Text(resolvedNameLabel(for: report))
          .font(.system(size: 11, design: .monospaced))
          .foregroundStyle(.secondary)
      }
      Spacer()
      Text(statusLabel(for: report))
        .font(.system(size: 10, weight: .bold, design: .monospaced))
        .foregroundStyle(statusLabelColor(for: report))
    }
    .accessibilityElement(children: .combine)
  }

  private func resolvedNameLabel(for report: AVIRASymbolAudit.Report) -> String {
    switch report.status {
    case .resolved: return report.symbol.symbolName
    case .resolvedWithFallback(let fallback): return "\(report.symbol.symbolName) → \(fallback)"
    case .missing: return report.symbol.symbolName
    }
  }

  private func statusLabel(for report: AVIRASymbolAudit.Report) -> String {
    switch report.status {
    case .resolved: return "OK"
    case .resolvedWithFallback: return "FALLBACK"
    case .missing: return "MISSING"
    }
  }

  private func statusLabelColor(for report: AVIRASymbolAudit.Report) -> Color {
    switch report.status {
    case .resolved: return .green
    case .resolvedWithFallback: return .orange
    case .missing: return .red
    }
  }
}

// MARK: - Form rows

struct AVIRAPresetChip: View {
  let title: String
  let subtitle: String
  let isSelected: Bool
  let action: () -> Void

  var body: some View {
    Button {
      AVIRADesignSystem.haptic(.light)
      action()
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(AVIRADesignSystem.bodyFont.weight(.semibold))
          .foregroundStyle(isSelected ? .black.opacity(0.85) : AVIRADesignSystem.primaryText)
        Text(subtitle)
          .font(AVIRADesignSystem.captionFont)
          .foregroundStyle(isSelected ? .black.opacity(0.65) : AVIRADesignSystem.secondaryText)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(12)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(isSelected ? AVIRADesignSystem.accent : AVIRADesignSystem.raised)
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(isSelected ? AVIRADesignSystem.accent : AVIRADesignSystem.border, lineWidth: 1)
          )
      )
    }
    .buttonStyle(.plain)
  }
}

struct AVIRATextField: View {
  let title: String
  @Binding var text: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title.uppercased())
        .font(AVIRADesignSystem.captionFont)
        .tracking(1.5)
        .foregroundStyle(AVIRADesignSystem.secondaryText)
      TextField(title, text: $text)
        .font(AVIRADesignSystem.bodyFont)
        .foregroundStyle(AVIRADesignSystem.primaryText)
        .padding(12)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(AVIRADesignSystem.raised)
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AVIRADesignSystem.border, lineWidth: 1)
            )
        )
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }
  }
}

// MARK: - Status banner

struct AVIRAStatusBanner: View {
  enum Kind {
    case success(String)
    case error(String)

    var message: String {
      switch self {
      case .success(let message): return message
      case .error(let message): return message
      }
    }

    var symbol: AVIRASymbol {
      switch self {
      case .success: return .statusSuccess
      case .error: return .statusError
      }
    }

    var tint: Color {
      switch self {
      case .success: return AVIRADesignSystem.success
      case .error: return AVIRADesignSystem.danger
      }
    }
  }

  let kind: Kind

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      AVIRASymbolView(symbol: kind.symbol, size: 17, weight: .regular, tint: kind.tint)
      Text(kind.message)
        .font(AVIRADesignSystem.bodyFont)
        .foregroundStyle(AVIRADesignSystem.primaryText)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(kind.tint.opacity(0.12))
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(kind.tint.opacity(0.4), lineWidth: 1)
        )
    )
  }
}
