import SwiftUI
import UIKit

/// Shared design tokens and reusable controls for the native SwiftUI shell.
/// Adapts seamlessly to System, Light, and Dark appearance preferences and
/// scales typography with iOS Dynamic Type.
enum AVIRADesignSystem {

  private static func adaptive(dark: UIColor, light: UIColor) -> Color {
    Color(uiColor: UIColor { trait in
      trait.userInterfaceStyle == .dark ? dark : light
    })
  }

  // MARK: - Adaptive Palette

  static let background = adaptive(
    dark: UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1),
    light: UIColor(red: 0.965, green: 0.973, blue: 0.984, alpha: 1)
  )
  static let surface = adaptive(
    dark: UIColor(red: 0.071, green: 0.071, blue: 0.082, alpha: 1),
    light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1)
  )
  static let raised = adaptive(
    dark: UIColor(red: 0.102, green: 0.102, blue: 0.122, alpha: 1),
    light: UIColor(red: 0.933, green: 0.949, blue: 0.969, alpha: 1)
  )
  static let border = adaptive(
    dark: UIColor(red: 0.164, green: 0.164, blue: 0.196, alpha: 1),
    light: UIColor(red: 0.800, green: 0.835, blue: 0.882, alpha: 1)
  )
  static let primaryText = adaptive(
    dark: UIColor(red: 0.949, green: 0.957, blue: 0.968, alpha: 1),
    light: UIColor(red: 0.059, green: 0.090, blue: 0.165, alpha: 1)
  )
  static let secondaryText = adaptive(
    dark: UIColor(red: 0.612, green: 0.639, blue: 0.686, alpha: 1),
    light: UIColor(red: 0.278, green: 0.333, blue: 0.412, alpha: 1)
  )
  static let accent = adaptive(
    dark: UIColor(red: 0.220, green: 0.741, blue: 0.973, alpha: 1),
    light: UIColor(red: 0.008, green: 0.518, blue: 0.780, alpha: 1)
  )
  static let success = adaptive(
    dark: UIColor(red: 0.220, green: 0.831, blue: 0.580, alpha: 1),
    light: UIColor(red: 0.020, green: 0.588, blue: 0.412, alpha: 1)
  )
  static let danger = adaptive(
    dark: UIColor(red: 0.937, green: 0.325, blue: 0.312, alpha: 1),
    light: UIColor(red: 0.863, green: 0.149, blue: 0.149, alpha: 1)
  )

  // Adaptive chrome tokens for Edge & Notch Navigation
  static let canvas = adaptive(
    dark: .black,
    light: UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)
  )
  static let oledSurface = adaptive(
    dark: UIColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1),
    light: UIColor(red: 0.992, green: 0.996, blue: 1.0, alpha: 0.96)
  )
  static let elevatedSurface = adaptive(
    dark: UIColor(red: 0.078, green: 0.078, blue: 0.094, alpha: 1),
    light: UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1)
  )
  static let divider = adaptive(
    dark: UIColor(red: 0.153, green: 0.153, blue: 0.165, alpha: 1),
    light: UIColor(red: 0.824, green: 0.855, blue: 0.898, alpha: 1)
  )
  static let positive = success
  static let warning = adaptive(
    dark: UIColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 1),
    light: UIColor(red: 0.851, green: 0.467, blue: 0.024, alpha: 1)
  )
  static let error = danger

  static let minTouchTarget: CGFloat = 44

  /// Gap between the collapsed dock and the screen edge.
  static let collapsedEdgeDockEdgePadding: CGFloat = 6
  /// Trailing layout space reserved for the collapsed dock and its handle, so content is never covered.
  static let collapsedEdgeDockReservedWidth: CGFloat = minTouchTarget + 8 + collapsedEdgeDockEdgePadding

  static func edgeAnimation(reduceMotion: Bool) -> Animation {
    reduceMotion
      ? .linear(duration: 0.12)
      : .spring(response: 0.32, dampingFraction: 0.86, blendDuration: 0.1)
  }

  // MARK: - Dynamic Type Scaling Fonts

  static let titleFont = Font.custom("AVIRADisplayPrototype-Regular", size: 30, relativeTo: .title)
  static let sectionFont = Font.custom("AVIRADisplayPrototype-Regular", size: 20, relativeTo: .title3)
  static let bodyFont = Font.custom("AVIRAStudioSansPrototype-Regular", size: 15, relativeTo: .body)
  static let captionFont = Font.custom("AVIRAStudioSansPrototype-Regular", size: 12, relativeTo: .caption)

  // MARK: - Haptics

  /// Central haptic hook. Every native surface triggers feedback through this
  /// function so the feedback-settings toggle in Settings governs all of them.
  static func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    guard UserDefaults.standard.object(forKey: "AVIRAHapticsEnabled") as? Bool ?? true else { return }
    UIImpactFeedbackGenerator(style: style).impactOccurred()
  }
}

// MARK: - Section header

struct AVIRASectionHeader: View {
  let title: String

  var body: some View {
    Text(title.aviraLocalized.uppercased())
      .font(AVIRADesignSystem.captionFont)
      .tracking(2.0)
      .foregroundStyle(AVIRADesignSystem.secondaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .accessibilityAddTraits(.isHeader)
  }
}

// MARK: - Brand mark

/// Native prism mark shared by the shell, the create flow, and the profile.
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
      Image(systemName: "square.on.rectangle.rotated")
        .font(.system(size: size * 0.45, weight: .semibold))
        .foregroundStyle(.black.opacity(0.82))
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// MARK: - Reusable surfaces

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

struct AVIRAPrimaryButtonLabel: View {
  let title: String
  var isLoading = false

  var body: some View {
    HStack(spacing: 10) {
      if isLoading {
        ProgressView()
          .tint(.black.opacity(0.8))
      }
      Text(title.aviraLocalized)
        .font(AVIRADesignSystem.bodyFont.weight(.semibold))
        .foregroundStyle(.black.opacity(0.88))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 12)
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

struct AVIRAGhostButtonLabel: View {
  let title: String

  var body: some View {
    Text(title.aviraLocalized)
      .font(AVIRADesignSystem.bodyFont.weight(.medium))
      .foregroundStyle(AVIRADesignSystem.primaryText)
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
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
  let action: () -> Void

  var body: some View {
    Button {
      AVIRADesignSystem.haptic(.light)
      action()
    } label: {
      AVIRAGhostButtonLabel(title: title)
    }
    .buttonStyle(.plain)
  }
}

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
        Text(title.aviraLocalized)
          .font(AVIRADesignSystem.bodyFont.weight(.semibold))
          .foregroundStyle(isSelected ? .black.opacity(0.85) : AVIRADesignSystem.primaryText)
        Text(subtitle.aviraLocalized)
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
      Text(title.aviraLocalized.uppercased())
        .font(AVIRADesignSystem.captionFont)
        .tracking(1.5)
        .foregroundStyle(AVIRADesignSystem.secondaryText)
      TextField(title.aviraLocalized, text: $text)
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


struct AVIRAStatusBanner: View {
  enum Kind {
    case success(String)
    case error(String)
  }

  let kind: Kind

  var body: some View {
    let isError: Bool
    let message: String
    switch kind {
    case .success(let text):
      isError = false
      message = text
    case .error(let text):
      isError = true
      message = text
    }

    return HStack(alignment: .top, spacing: 10) {
      Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        .foregroundStyle(isError ? AVIRADesignSystem.danger : AVIRADesignSystem.success)
        .font(.system(size: 16, weight: .semibold))
        .padding(.top, 1)
      Text(message.aviraLocalized)
        .font(AVIRADesignSystem.captionFont)
        .foregroundStyle(AVIRADesignSystem.primaryText)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(12)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(isError ? AVIRADesignSystem.danger.opacity(0.14) : AVIRADesignSystem.success.opacity(0.14))
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(isError ? AVIRADesignSystem.danger.opacity(0.4) : AVIRADesignSystem.success.opacity(0.4), lineWidth: 1)
        )
    )
  }
}

struct AVIRAEmptyStateView: View {
  let symbol: String
  let title: String
  let message: String

  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.system(size: 36, weight: .regular))
        .foregroundStyle(AVIRADesignSystem.accent)
      Text(title.aviraLocalized)
        .font(AVIRADesignSystem.sectionFont)
        .foregroundStyle(AVIRADesignSystem.primaryText)
        .multilineTextAlignment(.center)
      Text(message.aviraLocalized)
        .font(AVIRADesignSystem.bodyFont)
        .foregroundStyle(AVIRADesignSystem.secondaryText)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(24)
    .frame(maxWidth: .infinity)
  }
}

// MARK: - Dynamic localization

extension String {
  /// Looks up a runtime string (enum labels, component titles) in Localizable.xcstrings.
  /// Returns the string itself when it is not a catalog key, so already-localized
  /// values and user content pass through unchanged.
  var aviraLocalized: String {
    Bundle.main.localizedString(forKey: self, value: self, table: nil)
  }
}
