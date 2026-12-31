import Foundation
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

// MARK: - Supported Localizations (Single Source of Truth)

/// Single source of truth for A.V.I.R.A. Creative Studio's supported app localizations.
/// Must stay in sync with Info.plist CFBundleLocalizations, project.pbxproj knownRegions,
/// and ios/AVIRA/Localizable.xcstrings.
public enum AVIRASupportedLocalization: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case spanish = "es"
    case french = "fr"
    case german = "de"
    case japanese = "ja"
    case simplifiedChinese = "zh-Hans"

    public var id: String { rawValue }

    public static let baseLocalization: AVIRASupportedLocalization = .english

    public static var allLanguageCodes: [String] {
        allCases.map(\.rawValue)
    }

    public var nativeDisplayName: String {
        switch self {
        case .english: return "English"
        case .spanish: return "Español"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .japanese: return "日本語"
        case .simplifiedChinese: return "简体中文"
        }
    }

    /// Resolves the active app language display name from the running Bundle and Locale,
    /// always following the iOS system or per-app Settings language.
    public static func currentLanguageDisplayName(
        bundle: Bundle = .main,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let code = bundle.preferredLocalizations.first ?? baseLocalization.rawValue
        if let localized = locale.localizedString(forIdentifier: code), !localized.isEmpty {
            return localized.prefix(1).uppercased(with: locale) + localized.dropFirst()
        }
        if let match = AVIRASupportedLocalization(rawValue: code) {
            return match.nativeDisplayName
        }
        return baseLocalization.nativeDisplayName
    }
}

// MARK: - Appearance Preference

public enum AVIRAAppearancePreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

// MARK: - Export Format Preference

public enum AVIRAExportFormatPreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case jpeg
    case png
    case heic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        }
    }

    /// Whether HEIC encoding is supported by ImageIO on the current runtime.
    public static var isHEICSupported: Bool {
        #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
        guard let types = CGImageDestinationCopyTypeIdentifiers() as? [String] else {
            return false
        }
        return types.contains(UTType.heic.identifier)
        #else
        return false
        #endif
    }

    public var isSupported: Bool {
        switch self {
        case .jpeg, .png: return true
        case .heic: return Self.isHEICSupported
        }
    }

    public static var supportedFormats: [AVIRAExportFormatPreference] {
        allCases.filter(\.isSupported)
    }

    public func engineFormat(quality: Double) -> AVIRAPhotoExportFormat {
        let clamped = max(0.1, min(1.0, quality))
        switch self {
        case .jpeg:
            return .jpeg(quality: clamped)
        case .png:
            return .png
        case .heic:
            return Self.isHEICSupported ? .heic(quality: clamped) : .jpeg(quality: clamped)
        }
    }
}

// MARK: - Recent Projects (Newest First, Max 10)

public struct AVIRARecentProject: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var title: String
    public var mode: AVIRAStudioMode
    public var lastOpenedAt: Date

    public init(id: String, title: String, mode: AVIRAStudioMode, lastOpenedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.mode = mode
        self.lastOpenedAt = lastOpenedAt
    }
}

public struct AVIRARecentProjectsList: Codable, Equatable, Sendable {
    public static let maxCount = 10

    public private(set) var items: [AVIRARecentProject]

    public init(items: [AVIRARecentProject] = []) {
        self.items = Self.normalized(items)
    }

    public mutating func record(
        id: String,
        title: String,
        mode: AVIRAStudioMode,
        openedAt: Date = Date()
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !trimmed.isEmpty else { return }
        items.removeAll { $0.id == id && $0.mode == mode }
        items.insert(AVIRARecentProject(id: id, title: trimmed, mode: mode, lastOpenedAt: openedAt), at: 0)
        items = Self.normalized(items)
    }

    public mutating func remove(id: String, mode: AVIRAStudioMode) {
        items.removeAll { $0.id == id && $0.mode == mode }
    }

    public mutating func clear() {
        items.removeAll()
    }

    private static func normalized(_ raw: [AVIRARecentProject]) -> [AVIRARecentProject] {
        var seen = Set<String>()
        let sorted = raw.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
        var result: [AVIRARecentProject] = []
        result.reserveCapacity(min(sorted.count, maxCount))
        for item in sorted {
            let key = "\(item.mode.rawValue)::\(item.id)"
            if seen.insert(key).inserted {
                result.append(item)
                if result.count == maxCount { break }
            }
        }
        return result
    }
}

// MARK: - Last Opened Session

public struct AVIRALastOpenedSession: Codable, Equatable, Sendable {
    public var projectID: String?
    public var projectTitle: String
    public var mode: AVIRAStudioMode
    public var updatedAt: Date

    public init(
        projectID: String?,
        projectTitle: String,
        mode: AVIRAStudioMode,
        updatedAt: Date = Date()
    ) {
        self.projectID = projectID
        self.projectTitle = projectTitle
        self.mode = mode
        self.updatedAt = updatedAt
    }
}

// MARK: - User Preferences Store

/// Persists all user perks and defaults in UserDefaults without touching user project files.
public final class AVIRAUserPreferencesStore {
    public enum Keys {
        public static let appearance = "AVIRAAppearancePreference"
        public static let hapticsEnabled = "AVIRAHapticsEnabled"
        public static let exportFormat = "AVIRAExportDefaultFormat"
        public static let exportQuality = "AVIRAExportDefaultQuality"
        public static let autoSaveToPhotos = "AVIRAExportAutoSaveToPhotos"
        public static let reopenLastProject = "AVIRAReopenLastProjectOnLaunch"
        public static let recentProjects = "AVIRARecentProjects"
        public static let lastOpenedSession = "AVIRALastOpenedSession"
        public static let launchIntroShown = "AVIRAShellLaunchIntroShown"
    }

    public static let defaultExportQuality: Double = 0.92

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var appearance: AVIRAAppearancePreference {
        get {
            guard let raw = defaults.string(forKey: Keys.appearance),
                  let pref = AVIRAAppearancePreference(rawValue: raw) else {
                return .system
            }
            return pref
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.appearance)
        }
    }

    public var hapticsEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.hapticsEnabled) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.hapticsEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.hapticsEnabled)
        }
    }

    public var exportFormat: AVIRAExportFormatPreference {
        get {
            guard let raw = defaults.string(forKey: Keys.exportFormat),
                  let pref = AVIRAExportFormatPreference(rawValue: raw),
                  pref.isSupported else {
                return .jpeg
            }
            return pref
        }
        set {
            let resolved = newValue.isSupported ? newValue : .jpeg
            defaults.set(resolved.rawValue, forKey: Keys.exportFormat)
        }
    }

    public var exportQuality: Double {
        get {
            guard defaults.object(forKey: Keys.exportQuality) != nil else {
                return Self.defaultExportQuality
            }
            return max(0.1, min(1.0, defaults.double(forKey: Keys.exportQuality)))
        }
        set {
            defaults.set(max(0.1, min(1.0, newValue)), forKey: Keys.exportQuality)
        }
    }

    public var autoSaveToPhotos: Bool {
        get { defaults.bool(forKey: Keys.autoSaveToPhotos) }
        set { defaults.set(newValue, forKey: Keys.autoSaveToPhotos) }
    }

    public var reopenLastProjectOnLaunch: Bool {
        get {
            if defaults.object(forKey: Keys.reopenLastProject) == nil {
                return true
            }
            return defaults.bool(forKey: Keys.reopenLastProject)
        }
        set {
            defaults.set(newValue, forKey: Keys.reopenLastProject)
        }
    }

    public var recentProjects: AVIRARecentProjectsList {
        get {
            guard let data = defaults.data(forKey: Keys.recentProjects),
                  let decoded = try? JSONDecoder().decode(AVIRARecentProjectsList.self, from: data) else {
                return AVIRARecentProjectsList()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.recentProjects)
            }
        }
    }

    public func recordRecentProject(id: String, title: String, mode: AVIRAStudioMode, openedAt: Date = Date()) {
        var list = recentProjects
        list.record(id: id, title: title, mode: mode, openedAt: openedAt)
        recentProjects = list
    }

    public var lastOpenedSession: AVIRALastOpenedSession? {
        get {
            guard let data = defaults.data(forKey: Keys.lastOpenedSession),
                  let decoded = try? JSONDecoder().decode(AVIRALastOpenedSession.self, from: data) else {
                return nil
            }
            return decoded
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.lastOpenedSession)
            } else {
                defaults.removeObject(forKey: Keys.lastOpenedSession)
            }
        }
    }

    public var resolvedPhotoExportFormat: AVIRAPhotoExportFormat {
        exportFormat.engineFormat(quality: exportQuality)
    }

    /// Resets onboarding/tip flags without changing user settings or user projects.
    public func resetTips() {
        defaults.removeObject(forKey: Keys.launchIntroShown)
    }

    /// Restores all user settings and tips to their defaults without touching user projects on disk.
    public func resetSettings() {
        defaults.removeObject(forKey: Keys.appearance)
        defaults.removeObject(forKey: Keys.hapticsEnabled)
        defaults.removeObject(forKey: Keys.exportFormat)
        defaults.removeObject(forKey: Keys.exportQuality)
        defaults.removeObject(forKey: Keys.autoSaveToPhotos)
        defaults.removeObject(forKey: Keys.reopenLastProject)
        defaults.removeObject(forKey: Keys.launchIntroShown)
    }
}

// MARK: - Locale-Aware Formatters

public enum AVIRAFormatters {
    public static func fileSize(bytes: Int, locale: Locale = .autoupdatingCurrent) -> String {
        Int64(max(0, bytes)).formatted(.byteCount(style: .file).locale(locale))
    }

    public static func percentage(_ fraction: Double, locale: Locale = .autoupdatingCurrent) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    public static func integer(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        value.formatted(.number.locale(locale))
    }

    public static func decimal(_ value: Double, fractionDigits: Int = 2, locale: Locale = .autoupdatingCurrent) -> String {
        value.formatted(.number.precision(.fractionLength(fractionDigits)).locale(locale))
    }

    public static func dimensions(width: Int, height: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let w = width.formatted(.number.grouping(.never).locale(locale))
        let h = height.formatted(.number.grouping(.never).locale(locale))
        return "\(w) × \(h)"
    }

    public static func shortDate(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
        )
    }

    public static func duration(seconds: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = max(0, seconds)
        if #available(iOS 16.0, macOS 13.0, *) {
            let dur = Duration.seconds(clamped)
            return dur.formatted(.time(pattern: clamped >= 3600 ? .hourMinuteSecond : .minuteSecond).locale(locale))
        } else {
            let total = Int(clamped.rounded())
            return String(format: "%d:%02d", total / 60, total % 60)
        }
    }
}
