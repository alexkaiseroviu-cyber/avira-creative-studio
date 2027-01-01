import SwiftUI
import UIKit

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

  // OLED-black neutral tokens for Edge & Notch Navigation chrome
  static let canvas = Color.black
  static let oledSurface = Color(red: 0.035, green: 0.035, blue: 0.043)       // #09090B
  static let elevatedSurface = Color(red: 0.078, green: 0.078, blue: 0.094)   // #141418
  static let divider = Color(red: 0.153, green: 0.153, blue: 0.165)           // #27272A
  static let positive = Color(red: 0.204, green: 0.827, blue: 0.600)          // #34D399
  static let warning = Color(red: 0.961, green: 0.620, blue: 0.043)           // #F59E0B
  static let error = Color(red: 0.937, green: 0.267, blue: 0.267)             // #EF4444

  static let minTouchTarget: CGFloat = 44

  static func edgeAnimation(reduceMotion: Bool) -> Animation {
    reduceMotion
      ? .linear(duration: 0.15)
      : .spring(response: 0.32, dampingFraction: 0.86, blendDuration: 0.1)
  }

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

  var body: some View {
    Text(title)
      .font(AVIRADesignSystem.bodyFont.weight(.medium))
      .foregroundStyle(AVIRADesignSystem.primaryText)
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

    var symbolName: String {
      switch self {
      case .success: return "checkmark.circle.fill"
      case .error: return "exclamationmark.triangle.fill"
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
      Image(systemName: kind.symbolName)
        .foregroundStyle(kind.tint)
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
