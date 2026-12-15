import AVIRAStudioCore
import SwiftUI

// MARK: - Design system

/// Centralised design tokens for the native shell.
///
/// A single source of truth rather than per-screen literals, so the AVIRA
/// visual identity stays consistent as surfaces are ported. The palette follows
/// the OLED-neutral architecture in docs/AVIRA_OLED_NEUTRAL_COLOR_ARCHITECTURE.md:
/// black media surfaces, graphite interface surfaces, white primary typography,
/// neutral grey secondary typography and one restrained functional accent.
/// No gold, champagne, bronze, copper or rose-gold values appear here.
enum AVIRATheme {
    // Visual foundations
    static let mediaSurface = Color(red: 0.0, green: 0.0, blue: 0.0)
    static let canvasSurface = Color(red: 0.04, green: 0.04, blue: 0.05)
    static let interfaceSurface = Color(red: 0.09, green: 0.10, blue: 0.11)
    static let elevatedSurface = Color(red: 0.15, green: 0.16, blue: 0.18)

    static let primaryText = Color.white
    static let secondaryText = Color(white: 0.62)
    static let tertiaryText = Color(white: 0.42)

    /// Restrained functional accent. Used for selection and primary actions only.
    static let accent = Color(red: 0.47, green: 0.58, blue: 0.66)
    static let destructive = Color(red: 0.78, green: 0.30, blue: 0.30)
    static let separator = Color(white: 0.20)

    // Spacing scale
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    // Corner radii
    enum Radius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 10
        static let large: CGFloat = 16
        static let tile: CGFloat = 12
    }

    /// Minimum touch target. Matches the 44 pt one-handed requirement.
    static let minimumTouchTarget: CGFloat = 44
}

/// Typography roles. Uses system faces behind semantic names so layout geometry
/// stays stable while the bespoke AVIRA family is finalised.
enum AVIRAFont {
    static let displayLarge = Font.system(size: 32, weight: .semibold, design: .default)
    static let displaySmall = Font.system(size: 24, weight: .semibold)
    static let title = Font.system(size: 19, weight: .semibold)
    static let body = Font.system(size: 16, weight: .regular)
    static let callout = Font.system(size: 15, weight: .medium)
    static let caption = Font.system(size: 13, weight: .regular)
    static let mono = Font.system(size: 13, weight: .regular, design: .monospaced)
}

// MARK: - Reusable components

/// Primary action button.
struct AVIRAPrimaryButton: View {
    let title: String
    let systemImage: String?
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: AVIRATheme.Spacing.sm) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(AVIRAFont.callout)
            }
            .frame(maxWidth: .infinity, minHeight: AVIRATheme.minimumTouchTarget)
            .foregroundStyle(AVIRATheme.mediaSurface)
            .background(AVIRATheme.primaryText, in: RoundedRectangle(cornerRadius: AVIRATheme.Radius.medium))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Secondary action button for lower-emphasis actions.
struct AVIRASecondaryButton: View {
    let title: String
    let systemImage: String?
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: AVIRATheme.Spacing.sm) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 15, weight: .medium))
                }
                Text(title).font(AVIRAFont.callout)
            }
            .frame(maxWidth: .infinity, minHeight: AVIRATheme.minimumTouchTarget)
            .foregroundStyle(AVIRATheme.primaryText)
            .background(
                RoundedRectangle(cornerRadius: AVIRATheme.Radius.medium)
                    .stroke(AVIRATheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Card surface used by dashboard sections and project tiles.
struct AVIRACard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(AVIRATheme.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: AVIRATheme.Radius.large)
                    .fill(AVIRATheme.interfaceSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AVIRATheme.Radius.large)
                    .stroke(AVIRATheme.separator, lineWidth: 0.5)
            )
    }
}

/// Empty-state guidance with an optional action.
struct AVIRAEmptyState: View {
    let systemImage: String
    let title: String
    let message: String
    let actionTitle: String?
    let action: (() -> Void)?

    var body: some View {
        VStack(spacing: AVIRATheme.Spacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(AVIRATheme.tertiaryText)
            Text(title)
                .font(AVIRAFont.title)
                .foregroundStyle(AVIRATheme.primaryText)
            Text(message)
                .font(AVIRAFont.body)
                .foregroundStyle(AVIRATheme.secondaryText)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                AVIRAPrimaryButton(actionTitle, action: action)
                    .frame(maxWidth: 260)
                    .padding(.top, AVIRATheme.Spacing.xs)
            }
        }
        .padding(AVIRATheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Error state with recovery action, driven by `AVIRAAppError`.
struct AVIRAErrorState: View {
    let error: AVIRAAppError
    let retry: (() -> Void)?

    var body: some View {
        VStack(spacing: AVIRATheme.Spacing.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(AVIRATheme.destructive)
            Text(error.title)
                .font(AVIRAFont.title)
                .foregroundStyle(AVIRATheme.primaryText)
            Text(error.message)
                .font(AVIRAFont.body)
                .foregroundStyle(AVIRATheme.secondaryText)
                .multilineTextAlignment(.center)
            if error.isRetryable, let retry {
                AVIRAPrimaryButton("Try again", systemImage: "arrow.clockwise", action: retry)
                    .frame(maxWidth: 260)
                    .padding(.top, AVIRATheme.Spacing.xs)
            }
        }
        .padding(AVIRATheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Indeterminate or determinate loading state.
struct AVIRALoadingState: View {
    let message: String
    let progress: Double?

    var body: some View {
        VStack(spacing: AVIRATheme.Spacing.md) {
            if let progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .tint(AVIRATheme.accent)
                    .frame(maxWidth: 240)
            } else {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(AVIRATheme.secondaryText)
            }
            Text(message)
                .font(AVIRAFont.caption)
                .foregroundStyle(AVIRATheme.secondaryText)
        }
        .padding(AVIRATheme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Project tile for the dashboard's recent list and the projects grid.
struct AVIRAProjectTile: View {
    let summary: AVIRAProjectSummary
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: AVIRATheme.Spacing.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: AVIRATheme.Radius.tile)
                        .fill(AVIRATheme.canvasSurface)
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(AVIRATheme.tertiaryText)
                    if summary.isReadOnly {
                        VStack {
                            HStack {
                                Spacer()
                                Image(systemName: "lock")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(AVIRATheme.secondaryText)
                                    .padding(AVIRATheme.Spacing.sm)
                            }
                            Spacer()
                        }
                    }
                }
                .frame(height: 96)

                Text(summary.title)
                    .font(AVIRAFont.callout)
                    .foregroundStyle(AVIRATheme.primaryText)
                    .lineLimit(1)

                Text("\(summary.canvasDescription) · \(summary.durationDescription)")
                    .font(AVIRAFont.caption)
                    .foregroundStyle(AVIRATheme.secondaryText)
                    .lineLimit(1)

                if let savedAt = summary.savedAt {
                    Text(savedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(AVIRAFont.caption)
                        .foregroundStyle(AVIRATheme.tertiaryText)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(summary.title), \(summary.canvasDescription)")
    }
}

/// Studio shortcut row used by the dashboard's create section.
struct AVIRAStudioShortcut: View {
    let destination: AVIRADestination
    let subtitle: String
    let systemImage: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: AVIRATheme.Spacing.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AVIRATheme.accent)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: AVIRATheme.Spacing.xxs) {
                    Text(title)
                        .font(AVIRAFont.callout)
                        .foregroundStyle(AVIRATheme.primaryText)
                    Text(subtitle)
                        .font(AVIRAFont.caption)
                        .foregroundStyle(AVIRATheme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AVIRATheme.tertiaryText)
            }
            .frame(minHeight: AVIRATheme.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(subtitle)")
    }

    private var title: String {
        switch destination {
        case .wallpaperStudio: return "Wallpaper Studio"
        case .photoStudio: return "Photo Studio"
        case .videoStudio: return "Video Studio"
        case .home: return "Home"
        case .projects: return "Projects"
        case .mediaLibrary: return "Media Library"
        case .settings: return "Settings"
        }
    }
}
