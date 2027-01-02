import Foundation

/// Non-destructive photo editing model for the native SwiftUI photo editor.
/// Mirrors the React Native `features/photo/model.ts` contract so project
/// data compatibility is preserved across the migration (issue #64 rule 4).
public enum AVIRAPhotoAdjustmentKey: String, Codable, CaseIterable, Sendable {
    case exposure
    case brightness
    case contrast
    case saturation
    case warmth
    case tint
    case highlights
    case shadows
    case vibrance
    case sharpness
    case clarity
}

public enum AVIRAPhotoAdjustmentGroup: String, CaseIterable, Sendable {
    case light
    case color
    case detail

    public var keys: [AVIRAPhotoAdjustmentKey] {
        switch self {
        case .light: return [.exposure, .brightness, .contrast, .highlights, .shadows]
        case .color: return [.saturation, .vibrance, .warmth, .tint]
        case .detail: return [.sharpness, .clarity]
        }
    }
}

public enum AVIRAPhotoPreset: String, Codable, CaseIterable, Sendable {
    case original
    case cinema
    case mono
    case warm

    public var label: String {
        switch self {
        case .original: return "Original"
        case .cinema: return "Cinema"
        case .mono: return "Mono"
        case .warm: return "Warm"
        }
    }

    public var description: String {
        switch self {
        case .original: return "As captured"
        case .cinema: return "Deep contrast"
        case .mono: return "Silver tone"
        case .warm: return "Golden hour"
        }
    }

    /// Adjustment values applied when this preset is selected.
    /// Matches the RN PRESETS map in features/photo/model.ts.
    public var adjustments: AVIRAPhotoAdjustments {
        switch self {
        case .original:
            return AVIRAPhotoAdjustments()
        case .cinema:
            return AVIRAPhotoAdjustments(exposure: -4, brightness: 2, contrast: 18, saturation: -4, warmth: -3)
        case .mono:
            return AVIRAPhotoAdjustments(exposure: 0, brightness: 4, contrast: 22, saturation: -100, warmth: 0)
        case .warm:
            return AVIRAPhotoAdjustments(exposure: 3, brightness: 5, contrast: 6, saturation: 12, warmth: 28)
        }
    }
}

public enum AVIRAPhotoCropPreset: String, Codable, CaseIterable, Sendable {
    case free
    case original
    case square
    case portrait
    case landscape

    public var label: String {
        switch self {
        case .free: return "Free"
        case .original: return "Original"
        case .square: return "Square"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }

    public var ratioLabel: String {
        switch self {
        case .free: return "—"
        case .original: return "3:2"
        case .square: return "1:1"
        case .portrait: return "4:5"
        case .landscape: return "16:9"
        }
    }

    /// Target aspect ratio (width / height). `nil` means no forced aspect.
    public var aspectRatio: Double? {
        switch self {
        case .free, .original: return nil
        case .square: return 1.0
        case .portrait: return 4.0 / 5.0
        case .landscape: return 16.0 / 9.0
        }
    }
}

public struct AVIRAPhotoAdjustments: Codable, Equatable, Sendable {
    public var exposure: Int
    public var brightness: Int
    public var contrast: Int
    public var saturation: Int
    public var warmth: Int
    public var tint: Int
    public var highlights: Int
    public var shadows: Int
    public var vibrance: Int
    public var sharpness: Int
    public var clarity: Int

    public init(
        exposure: Int = 0,
        brightness: Int = 0,
        contrast: Int = 0,
        saturation: Int = 0,
        warmth: Int = 0,
        tint: Int = 0,
        highlights: Int = 0,
        shadows: Int = 0,
        vibrance: Int = 0,
        sharpness: Int = 0,
        clarity: Int = 0
    ) {
        self.exposure = exposure
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.warmth = warmth
        self.tint = tint
        self.highlights = highlights
        self.shadows = shadows
        self.vibrance = vibrance
        self.sharpness = sharpness
        self.clarity = clarity
    }

    public static let `default` = AVIRAPhotoAdjustments()

    /// Clamps a raw value to the -100...100 range used by the RN model.
    public static func clamped(_ value: Int) -> Int {
        max(-100, min(100, value))
    }

    public mutating func set(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        let clamped = Self.clamped(value)
        switch key {
        case .exposure: exposure = clamped
        case .brightness: brightness = clamped
        case .contrast: contrast = clamped
        case .saturation: saturation = clamped
        case .warmth: warmth = clamped
        case .tint: tint = clamped
        case .highlights: highlights = clamped
        case .shadows: shadows = clamped
        case .vibrance: vibrance = clamped
        case .sharpness: sharpness = clamped
        case .clarity: clarity = clamped
        }
    }

    public subscript(key: AVIRAPhotoAdjustmentKey) -> Int {
        get {
            switch key {
            case .exposure: return exposure
            case .brightness: return brightness
            case .contrast: return contrast
            case .saturation: return saturation
            case .warmth: return warmth
            case .tint: return tint
            case .highlights: return highlights
            case .shadows: return shadows
            case .vibrance: return vibrance
            case .sharpness: return sharpness
            case .clarity: return clarity
            }
        }
        set { set(key, to: newValue) }
    }

    public var isIdentity: Bool {
        self == Self.default
    }

    enum CodingKeys: String, CodingKey {
        case exposure, brightness, contrast, saturation, warmth
        case tint, highlights, shadows, vibrance, sharpness, clarity
    }

    /// Tolerant decoding: documents saved before an adjustment existed decode
    /// with that adjustment at neutral.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try c.decodeIfPresent(Int.self, forKey: .exposure) ?? 0
        brightness = try c.decodeIfPresent(Int.self, forKey: .brightness) ?? 0
        contrast = try c.decodeIfPresent(Int.self, forKey: .contrast) ?? 0
        saturation = try c.decodeIfPresent(Int.self, forKey: .saturation) ?? 0
        warmth = try c.decodeIfPresent(Int.self, forKey: .warmth) ?? 0
        tint = try c.decodeIfPresent(Int.self, forKey: .tint) ?? 0
        highlights = try c.decodeIfPresent(Int.self, forKey: .highlights) ?? 0
        shadows = try c.decodeIfPresent(Int.self, forKey: .shadows) ?? 0
        vibrance = try c.decodeIfPresent(Int.self, forKey: .vibrance) ?? 0
        sharpness = try c.decodeIfPresent(Int.self, forKey: .sharpness) ?? 0
        clarity = try c.decodeIfPresent(Int.self, forKey: .clarity) ?? 0
    }
}

// MARK: - Creative effects stack

/// One entry of the photo editor's ordered creative-effect stack. Effects are
/// non-destructive: the source image is never modified, and the stack is
/// stored on the document so it survives dismissal, app restarts, and export.
public enum AVIRAPhotoEffectKind: String, Codable, CaseIterable, Sendable {
    case vignette
    case filmGrain
    case bloom
    case glow
    case gaussianBlur
    case chromaticAberration
    case halation
    case monochrome

    /// Human-readable display name used by the editors.
    public var label: String {
        switch self {
        case .vignette: return "Vignette"
        case .filmGrain: return "Film Grain"
        case .bloom: return "Bloom"
        case .glow: return "Glow"
        case .gaussianBlur: return "Gaussian Blur"
        case .chromaticAberration: return "Chromatic Aberration"
        case .halation: return "Halation"
        case .monochrome: return "Monochrome"
        }
    }
}

public struct AVIRAPhotoEffect: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: AVIRAPhotoEffectKind
    /// 0...100. 0 renders the effect at its threshold (no visible change).
    public var intensity: Int
    /// Disabled effects are bypassed, not removed.
    public var isEnabled: Bool

    public init(
        id: String = "effect-\(UUID().uuidString.lowercased())",
        kind: AVIRAPhotoEffectKind,
        intensity: Int = 50,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.intensity = AVIRAPhotoAdjustments.clamped(max(0, intensity))
        self.isEnabled = isEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "effect-\(UUID().uuidString.lowercased())"
        kind = try c.decode(AVIRAPhotoEffectKind.self, forKey: .kind)
        intensity = AVIRAPhotoAdjustments.clamped(max(0, try c.decodeIfPresent(Int.self, forKey: .intensity) ?? 50))
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }
}

/// Distinguishable, deliberate filter looks — not a wall of near-identical
/// presets. Each entry is a full recipe (adjustments + effect stack) applied
/// non-destructively and editable afterwards.
public enum AVIRAFilterCategory: String, Codable, CaseIterable, Sendable {
    case cinematic
    case film
    case portrait
    case landscape
    case street
    case blackAndWhite = "blackAndWhite"
    case vintage
    case modern
    case editorial
    case creative

    public var label: String {
        switch self {
        case .cinematic: return "Cinematic"
        case .film: return "Film"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        case .street: return "Street"
        case .blackAndWhite: return "Black & White"
        case .vintage: return "Vintage"
        case .modern: return "Modern"
        case .editorial: return "Editorial"
        case .creative: return "Creative"
        }
    }
}

public struct AVIRAFilterPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let category: AVIRAFilterCategory
    public let adjustments: AVIRAPhotoAdjustments
    public let effects: [AVIRAPhotoEffect]
    public let intensity: Int

    public init(
        id: String,
        name: String,
        category: AVIRAFilterCategory,
        adjustments: AVIRAPhotoAdjustments,
        effects: [AVIRAPhotoEffect] = [],
        intensity: Int = 100
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.adjustments = adjustments
        self.effects = effects
        self.intensity = AVIRAPhotoAdjustments.clamped(max(0, intensity))
    }
}

/// The AVIRA filter library. Presets are versioned by the document storing
/// the resulting parameter values (not a mutable reference), so a saved
/// project always reproduces the same look even if this library changes.
public enum AVIRAFilterLibrary {

    public static func presets(in category: AVIRAFilterCategory) -> [AVIRAFilterPreset] {
        all.filter { $0.category == category }
    }

    public static func preset(id: String) -> AVIRAFilterPreset? {
        all.first { $0.id == id }
    }

    public static let all: [AVIRAFilterPreset] = [
        // Cinematic
        AVIRAFilterPreset(
            id: "cinema-teal-noir", name: "Teal Noir", category: .cinematic,
            adjustments: AVIRAPhotoAdjustments(exposure: -4, contrast: 18, saturation: -8, warmth: -14, shadows: 12),
            effects: [AVIRAPhotoEffect(kind: .vignette, intensity: 38)]
        ),
        AVIRAFilterPreset(
            id: "cinema-anamorphic", name: "Anamorphic", category: .cinematic,
            adjustments: AVIRAPhotoAdjustments(exposure: -2, contrast: 12, saturation: 6, warmth: -6, highlights: -18),
            effects: [AVIRAPhotoEffect(kind: .halation, intensity: 30)]
        ),
        AVIRAFilterPreset(
            id: "cinema-nocturne", name: "Nocturne", category: .cinematic,
            adjustments: AVIRAPhotoAdjustments(exposure: -10, brightness: 4, contrast: 16, saturation: -16, warmth: -20),
            effects: [AVIRAPhotoEffect(kind: .vignette, intensity: 55)]
        ),

        // Film
        AVIRAFilterPreset(
            id: "film-portra", name: "Portra", category: .film,
            adjustments: AVIRAPhotoAdjustments(exposure: 3, contrast: -4, saturation: 8, warmth: 14, highlights: -10, shadows: 8),
            effects: [AVIRAPhotoEffect(kind: .filmGrain, intensity: 26)]
        ),
        AVIRAFilterPreset(
            id: "film-silver-halide", name: "Silver Halide", category: .film,
            adjustments: AVIRAPhotoAdjustments(contrast: 14, saturation: -100, sharpness: 10),
            effects: [AVIRAPhotoEffect(kind: .filmGrain, intensity: 40)]
        ),
        AVIRAFilterPreset(
            id: "film-cross-process", name: "Cross Process", category: .film,
            adjustments: AVIRAPhotoAdjustments(contrast: 20, saturation: 22, warmth: 12, tint: -18),
            effects: [AVIRAPhotoEffect(kind: .chromaticAberration, intensity: 24)]
        ),

        // Portrait
        AVIRAFilterPreset(
            id: "portrait-soft-glow", name: "Soft Glow", category: .portrait,
            adjustments: AVIRAPhotoAdjustments(exposure: 5, contrast: -6, saturation: 4, warmth: 8, shadows: 12),
            effects: [AVIRAPhotoEffect(kind: .glow, intensity: 30)]
        ),
        AVIRAFilterPreset(
            id: "portrait-clarity", name: "Clarity", category: .portrait,
            adjustments: AVIRAPhotoAdjustments(contrast: 6, vibrance: 8, clarity: 24),
            effects: [AVIRAPhotoEffect(kind: .bloom, intensity: 14)]
        ),

        // Landscape
        AVIRAFilterPreset(
            id: "landscape-peak", name: "Peak Blue", category: .landscape,
            adjustments: AVIRAPhotoAdjustments(exposure: 2, contrast: 14, saturation: 16, warmth: -10, highlights: -14, clarity: 18),
            effects: []
        ),
        AVIRAFilterPreset(
            id: "landscape-fog", name: "Valley Fog", category: .landscape,
            adjustments: AVIRAPhotoAdjustments(exposure: 4, contrast: -10, saturation: -12, warmth: 4, shadows: 16),
            effects: [AVIRAPhotoEffect(kind: .gaussianBlur, intensity: 12)]
        ),

        // Street
        AVIRAFilterPreset(
            id: "street-grit", name: "Grit", category: .street,
            adjustments: AVIRAPhotoAdjustments(contrast: 22, saturation: -18, shadows: -8, sharpness: 20),
            effects: [AVIRAPhotoEffect(kind: .filmGrain, intensity: 34), AVIRAPhotoEffect(kind: .vignette, intensity: 30)]
        ),
        AVIRAFilterPreset(
            id: "street-neon", name: "Neon Night", category: .street,
            adjustments: AVIRAPhotoAdjustments(exposure: -6, contrast: 16, saturation: 24, warmth: -14, tint: 10),
            effects: [AVIRAPhotoEffect(kind: .bloom, intensity: 34)]
        ),

        // Black & White
        AVIRAFilterPreset(
            id: "bw-documentary", name: "Documentary", category: .blackAndWhite,
            adjustments: AVIRAPhotoAdjustments(contrast: 18, saturation: -100, clarity: 16),
            effects: [AVIRAPhotoEffect(kind: .monochrome, intensity: 100)]
        ),
        AVIRAFilterPreset(
            id: "bw-high-contrast", name: "High Contrast", category: .blackAndWhite,
            adjustments: AVIRAPhotoAdjustments(contrast: 34, saturation: -100, highlights: -12, shadows: -12),
            effects: [AVIRAPhotoEffect(kind: .monochrome, intensity: 100), AVIRAPhotoEffect(kind: .filmGrain, intensity: 20)]
        ),

        // Vintage
        AVIRAFilterPreset(
            id: "vintage-faded", name: "Faded", category: .vintage,
            adjustments: AVIRAPhotoAdjustments(exposure: 3, contrast: -14, saturation: -20, warmth: 16, shadows: 18),
            effects: [AVIRAPhotoEffect(kind: .filmGrain, intensity: 30), AVIRAPhotoEffect(kind: .vignette, intensity: 40)]
        ),
        AVIRAFilterPreset(
            id: "vintage-light-leak", name: "Light Leak", category: .vintage,
            adjustments: AVIRAPhotoAdjustments(exposure: 5, contrast: -6, saturation: 6, warmth: 24),
            effects: [AVIRAPhotoEffect(kind: .halation, intensity: 45), AVIRAPhotoEffect(kind: .filmGrain, intensity: 24)]
        ),

        // Modern
        AVIRAFilterPreset(
            id: "modern-clean", name: "Clean", category: .modern,
            adjustments: AVIRAPhotoAdjustments(exposure: 2, contrast: 6, saturation: 6, sharpness: 8, clarity: 12),
            effects: []
        ),
        AVIRAFilterPreset(
            id: "modern-cool-matte", name: "Cool Matte", category: .modern,
            adjustments: AVIRAPhotoAdjustments(contrast: -6, saturation: -8, warmth: -16, highlights: -8, shadows: 14),
            effects: []
        ),

        // Editorial
        AVIRAFilterPreset(
            id: "editorial-studio", name: "Studio", category: .editorial,
            adjustments: AVIRAPhotoAdjustments(contrast: 12, saturation: -6, highlights: -16, shadows: -6, clarity: 14),
            effects: [AVIRAPhotoEffect(kind: .vignette, intensity: 24)]
        ),
        AVIRAFilterPreset(
            id: "editorial-cover", name: "Cover", category: .editorial,
            adjustments: AVIRAPhotoAdjustments(exposure: 1, contrast: 10, saturation: 4, highlights: -10, sharpness: 14, clarity: 20),
            effects: []
        ),

        // Creative
        AVIRAFilterPreset(
            id: "creative-dream", name: "Dream", category: .creative,
            adjustments: AVIRAPhotoAdjustments(exposure: 4, contrast: -8, saturation: 10, warmth: 6),
            effects: [AVIRAPhotoEffect(kind: .glow, intensity: 48), AVIRAPhotoEffect(kind: .bloom, intensity: 24)]
        ),
        AVIRAFilterPreset(
            id: "creative-prism", name: "Prism", category: .creative,
            adjustments: AVIRAPhotoAdjustments(contrast: 8, saturation: 12),
            effects: [AVIRAPhotoEffect(kind: .chromaticAberration, intensity: 52)]
        ),
    ]
}

public struct AVIRAPhotoCrop: Codable, Equatable, Sendable {
    public var preset: AVIRAPhotoCropPreset
    /// Accumulated rotation in degrees, normalized to 0/90/180/270.
    public var rotation: Int
    /// Zoom factor clamped to 1...2.5 (2 = crop to half size).
    public var zoom: Double

    public init(preset: AVIRAPhotoCropPreset = .original, rotation: Int = 0, zoom: Double = 1.0) {
        self.preset = preset
        self.rotation = Self.normalizeRotation(rotation)
        self.zoom = max(1.0, min(2.5, zoom))
    }

    public static let `default` = AVIRAPhotoCrop()

    /// Normalizes any rotation to one of 0/90/180/270 (matches RN normalizeRotationDeg).
    public static func normalizeRotation(_ rotation: Int) -> Int {
        let normalized = ((rotation % 360) + 360) % 360
        return (normalized / 90) * 90 % 360
    }

    public mutating func rotateClockwise() {
        rotation = Self.normalizeRotation(rotation + 90)
    }

    public mutating func rotateCounterClockwise() {
        rotation = Self.normalizeRotation(rotation - 90)
    }

    public mutating func setZoom(_ value: Double) {
        zoom = max(1.0, min(2.5, value))
    }
}

public struct AVIRAPhotoDocument: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var sourceUri: String?
    public var adjustments: AVIRAPhotoAdjustments
    public var crop: AVIRAPhotoCrop
    public var activePreset: AVIRAPhotoPreset
    /// Ordered creative-effect stack (non-destructive).
    public var effects: [AVIRAPhotoEffect]
    /// The filter-library preset currently applied, with its intensity.
    /// nil once the user manually diverges via Reset; the parameter values
    /// above are the source of truth for rendering.
    public var activeFilterPresetID: String?
    public var filterIntensity: Int
    public var revision: Int

    enum CodingKeys: String, CodingKey {
        case id, title, sourceUri, adjustments, crop, activePreset, revision
        case effects, activeFilterPresetID, filterIntensity
    }

    public init(
        id: String = "photo-\(UUID().uuidString)",
        title: String = "Untitled photo",
        sourceUri: String? = nil,
        adjustments: AVIRAPhotoAdjustments = .default,
        crop: AVIRAPhotoCrop = .default,
        activePreset: AVIRAPhotoPreset = .original,
        effects: [AVIRAPhotoEffect] = [],
        activeFilterPresetID: String? = nil,
        filterIntensity: Int = 100,
        revision: Int = 0
    ) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled photo" : title
        self.sourceUri = sourceUri
        self.adjustments = adjustments
        self.crop = crop
        self.activePreset = activePreset
        self.effects = effects
        self.activeFilterPresetID = activeFilterPresetID
        self.filterIntensity = AVIRAPhotoAdjustments.clamped(max(0, filterIntensity))
        self.revision = revision
    }

    /// Tolerant decoding: sessions saved before effects existed restore with
    /// an empty stack.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled photo"
        sourceUri = try c.decodeIfPresent(String.self, forKey: .sourceUri)
        adjustments = try c.decodeIfPresent(AVIRAPhotoAdjustments.self, forKey: .adjustments) ?? .default
        crop = try c.decodeIfPresent(AVIRAPhotoCrop.self, forKey: .crop) ?? .default
        activePreset = try c.decodeIfPresent(AVIRAPhotoPreset.self, forKey: .activePreset) ?? .original
        effects = try c.decodeIfPresent([AVIRAPhotoEffect].self, forKey: .effects) ?? []
        activeFilterPresetID = try c.decodeIfPresent(String.self, forKey: .activeFilterPresetID)
        filterIntensity = AVIRAPhotoAdjustments.clamped(max(0, try c.decodeIfPresent(Int.self, forKey: .filterIntensity) ?? 100))
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
    }

    public mutating func selectSource(_ uri: String) {
        sourceUri = uri
        bumpRevision()
    }

    public mutating func setAdjustment(_ key: AVIRAPhotoAdjustmentKey, to value: Int) {
        adjustments.set(key, to: value)
        activePreset = .original
        bumpRevision()
    }

    public mutating func applyPreset(_ preset: AVIRAPhotoPreset) {
        adjustments = preset.adjustments
        activePreset = preset
        bumpRevision()
    }

    public mutating func setCropPreset(_ preset: AVIRAPhotoCropPreset) {
        crop.preset = preset
        bumpRevision()
    }

    public mutating func rotateCrop(direction: RotationDirection) {
        switch direction {
        case .clockwise: crop.rotateClockwise()
        case .counterClockwise: crop.rotateCounterClockwise()
        }
        bumpRevision()
    }

    public mutating func setCropZoom(_ value: Double) {
        crop.setZoom(value)
        bumpRevision()
    }

    public mutating func reset() {
        adjustments = .default
        crop = .default
        activePreset = .original
        effects = []
        activeFilterPresetID = nil
        filterIntensity = 100
        bumpRevision()
    }

    // MARK: Effects stack

    public mutating func addEffect(_ kind: AVIRAPhotoEffectKind, intensity: Int = 50) {
        effects.append(AVIRAPhotoEffect(kind: kind, intensity: intensity))
        bumpRevision()
    }

    public mutating func removeEffect(id: String) {
        effects.removeAll { $0.id == id }
        bumpRevision()
    }

    public mutating func setEffectIntensity(id: String, to value: Int) {
        effects = effects.map { effect in
            guard effect.id == id else { return effect }
            var updated = effect
            updated.intensity = AVIRAPhotoAdjustments.clamped(max(0, value))
            return updated
        }
        bumpRevision()
    }

    public mutating func setEffectEnabled(id: String, isEnabled: Bool) {
        effects = effects.map { effect in
            guard effect.id == id else { return effect }
            var updated = effect
            updated.isEnabled = isEnabled
            return updated
        }
        bumpRevision()
    }

    /// Reorders by moving the effect `deltaSteps` positions (−1 earlier, +1 later).
    public mutating func moveEffect(id: String, deltaSteps: Int) {
        guard deltaSteps != 0, let index = effects.firstIndex(where: { $0.id == id }) else { return }
        let target = min(effects.count - 1, max(0, index + deltaSteps))
        guard target != index else { return }
        effects.swapAt(index, target)
        bumpRevision()
    }

    // MARK: Filter library

    /// Applies a library preset as a recipe: the resulting adjustments and
    /// effect stack are stored on the document (not a reference), so the look
    /// stays editable and reproducible. `intensity` blends the preset toward
    /// neutral: 100 applies it fully, lower values scale every parameter.
    public mutating func applyFilterPreset(_ preset: AVIRAFilterPreset, intensity: Int = 100) {
        let clamped = AVIRAPhotoAdjustments.clamped(max(0, intensity))
        let scale = Double(clamped) / 100.0
        adjustments = preset.adjustments.scaled(by: scale)
        effects = preset.effects.map { effect in
            var scaled = effect
            scaled.intensity = AVIRAPhotoAdjustments.clamped(Int((Double(effect.intensity) * scale).rounded()))
            return scaled
        }
        activeFilterPresetID = preset.id
        filterIntensity = clamped
        activePreset = .original
        bumpRevision()
    }

    /// Re-blends the currently active filter preset to a new intensity.
    public mutating func setFilterIntensity(to value: Int) {
        guard let id = activeFilterPresetID, let preset = AVIRAFilterLibrary.preset(id: id) else { return }
        applyFilterPreset(preset, intensity: value)
    }

    public enum RotationDirection {
        case clockwise
        case counterClockwise
    }

    private mutating func bumpRevision() {
        revision += 1
    }
}

// MARK: - Render parameter mapping

/// Maps the document's adjustment model to Core Image filter parameters.
/// Mirrors `mapPhotoAdjustments` in features/photo/render.ts (original five)
/// and extends it with the Phase 12 keys.
public struct AVIRAPhotoRenderParams: Equatable, Sendable {
    /// Exposure in EV stops, -1.5...1.5.
    public var exposureEv: Double
    /// Additive brightness, -0.4...0.4 (0 = unchanged).
    public var brightness: Double
    /// Contrast multiplier, 0.5...1.5 (1 = unchanged).
    public var contrast: Double
    /// Saturation multiplier, 0...2 (1 = unchanged, 0 = monochrome).
    public var saturation: Double
    /// White-balance temperature shift relative to neutral, in Kelvin units.
    public var temperatureDelta: Double
    /// Green–magenta tint shift, in Kelvin-equivalent units.
    public var tintDelta: Double
    /// Highlight recovery/lift, -100...100 raw slider value.
    public var highlights: Int
    /// Shadow lift/crush, -100...100 raw slider value.
    public var shadows: Int
    /// Vibrance shift, -100...100 raw slider value.
    public var vibrance: Int
    /// Luminance sharpening, 0...2 (0 = unchanged; negatives soften).
    public var sharpness: Double
    /// Local-contrast (clarity) intensity, 0...2 (0 = unchanged; negatives soften).
    public var clarity: Double

    public init(
        exposureEv: Double,
        brightness: Double,
        contrast: Double,
        saturation: Double,
        temperatureDelta: Double,
        tintDelta: Double = 0,
        highlights: Int = 0,
        shadows: Int = 0,
        vibrance: Int = 0,
        sharpness: Double = 0,
        clarity: Double = 0
    ) {
        self.exposureEv = exposureEv
        self.brightness = brightness
        self.contrast = contrast
        self.saturation = saturation
        self.temperatureDelta = temperatureDelta
        self.tintDelta = tintDelta
        self.highlights = highlights
        self.shadows = shadows
        self.vibrance = vibrance
        self.sharpness = sharpness
        self.clarity = clarity
    }

    public static func from(adjustments: AVIRAPhotoAdjustments) -> AVIRAPhotoRenderParams {
        AVIRAPhotoRenderParams(
            exposureEv: (Double(adjustments.exposure) / 100.0) * 1.5,
            brightness: (Double(adjustments.brightness) / 100.0) * 0.4,
            contrast: 1.0 + (Double(adjustments.contrast) / 100.0) * 0.5,
            saturation: max(0.0, min(2.0, 1.0 + Double(adjustments.saturation) / 100.0)),
            temperatureDelta: Double(adjustments.warmth) * 20.0,
            tintDelta: Double(adjustments.tint) * 20.0,
            highlights: adjustments.highlights,
            shadows: adjustments.shadows,
            vibrance: adjustments.vibrance,
            sharpness: Double(max(0, adjustments.sharpness)) / 100.0 * 2.0,
            clarity: Double(max(0, adjustments.clarity)) / 100.0 * 2.0
        )
    }

    public var isIdentity: Bool {
        exposureEv == 0 && brightness == 0 && contrast == 1 && saturation == 1
            && temperatureDelta == 0 && tintDelta == 0
            && highlights == 0 && shadows == 0 && vibrance == 0
            && sharpness == 0 && clarity == 0
    }
}

public extension AVIRAPhotoAdjustments {
    /// Scales every adjustment toward neutral by `scale` (0 = neutral, 1 = full).
    func scaled(by scale: Double) -> AVIRAPhotoAdjustments {
        var result = AVIRAPhotoAdjustments()
        for key in AVIRAPhotoAdjustmentKey.allCases {
            result[key] = Int((Double(self[key]) * scale).rounded())
        }
        return result
    }
}

// MARK: - Crop geometry

/// Frame dimensions after applying a quarter-turn rotation.
public func aviraRotatedDimensions(width: Int, height: Int, rotationDeg: Int) -> (width: Int, height: Int) {
    let quarter = AVIRAPhotoCrop.normalizeRotation(rotationDeg)
    return quarter == 90 || quarter == 270 ? (height, width) : (width, height)
}

public struct AVIRAPhotoCropGeometry: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var outputWidth: Int
    public var outputHeight: Int
}

/// Center-crop geometry: fit the preset aspect inside the rotated frame,
/// then shrink by the zoom factor. Output is the crop size — never upscaled.
/// Mirrors `computePhotoCrop` in features/photo/render.ts.
public func aviraComputePhotoCrop(sourceWidth: Int, sourceHeight: Int, crop: AVIRAPhotoCrop) -> AVIRAPhotoCropGeometry {
    let aspect = crop.preset.aspectRatio
    return aviraComputeCropForAspect(
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        rotationDeg: crop.rotation,
        aspect: aspect,
        zoom: crop.zoom
    )
}

/// Center-crop geometry for an explicit target aspect.
public func aviraComputeCropForAspect(
    sourceWidth: Int,
    sourceHeight: Int,
    rotationDeg: Int,
    aspect: Double?,
    zoom: Double
) -> AVIRAPhotoCropGeometry {
    precondition(sourceWidth > 0 && sourceHeight > 0, "Photo render requires a positive source size.")
    let frame = aviraRotatedDimensions(width: sourceWidth, height: sourceHeight, rotationDeg: rotationDeg)
    let targetAspect = aspect ?? (Double(frame.width) / Double(frame.height))
    precondition(targetAspect > 0, "Crop requires a positive aspect ratio.")

    var width = frame.width
    var height = Int(round(Double(width) / targetAspect))
    if height > frame.height {
        height = frame.height
        width = Int(round(Double(height) * targetAspect))
    }
    let boundedZoom = max(1.0, min(2.5, zoom))
    width = max(1, Int(round(Double(width) / boundedZoom)))
    height = max(1, Int(round(Double(height) / boundedZoom)))
    let x = (frame.width - width) / 2
    let y = (frame.height - height) / 2
    return AVIRAPhotoCropGeometry(x: x, y: y, width: width, height: height, outputWidth: width, outputHeight: height)
}


// MARK: - Undo / Redo edit history

/// Captures the editable state of an `AVIRAPhotoDocument` for undo/redo.
public struct AVIRAPhotoEditSnapshot: Codable, Equatable, Sendable {
    public var adjustments: AVIRAPhotoAdjustments
    public var crop: AVIRAPhotoCrop
    public var activePreset: AVIRAPhotoPreset
    public var effects: [AVIRAPhotoEffect]
    public var activeFilterPresetID: String?
    public var filterIntensity: Int

    enum CodingKeys: String, CodingKey {
        case adjustments, crop, activePreset
        case effects, activeFilterPresetID, filterIntensity
    }

    public init(
        adjustments: AVIRAPhotoAdjustments,
        crop: AVIRAPhotoCrop,
        activePreset: AVIRAPhotoPreset,
        effects: [AVIRAPhotoEffect] = [],
        activeFilterPresetID: String? = nil,
        filterIntensity: Int = 100
    ) {
        self.adjustments = adjustments
        self.crop = crop
        self.activePreset = activePreset
        self.effects = effects
        self.activeFilterPresetID = activeFilterPresetID
        self.filterIntensity = filterIntensity
    }

    /// Tolerant decoding: snapshots saved before effects existed restore with
    /// an empty stack.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        adjustments = try c.decodeIfPresent(AVIRAPhotoAdjustments.self, forKey: .adjustments) ?? .default
        crop = try c.decodeIfPresent(AVIRAPhotoCrop.self, forKey: .crop) ?? .default
        activePreset = try c.decodeIfPresent(AVIRAPhotoPreset.self, forKey: .activePreset) ?? .original
        effects = try c.decodeIfPresent([AVIRAPhotoEffect].self, forKey: .effects) ?? []
        activeFilterPresetID = try c.decodeIfPresent(String.self, forKey: .activeFilterPresetID)
        filterIntensity = try c.decodeIfPresent(Int.self, forKey: .filterIntensity) ?? 100
    }

    public init(document: AVIRAPhotoDocument) {
        self.init(
            adjustments: document.adjustments,
            crop: document.crop,
            activePreset: document.activePreset,
            effects: document.effects,
            activeFilterPresetID: document.activeFilterPresetID,
            filterIntensity: document.filterIntensity
        )
    }
}

public extension AVIRAPhotoDocument {
    var editSnapshot: AVIRAPhotoEditSnapshot {
        AVIRAPhotoEditSnapshot(document: self)
    }

    mutating func applySnapshot(_ snapshot: AVIRAPhotoEditSnapshot) {
        adjustments = snapshot.adjustments
        crop = snapshot.crop
        activePreset = snapshot.activePreset
        effects = snapshot.effects
        activeFilterPresetID = snapshot.activeFilterPresetID
        filterIntensity = snapshot.filterIntensity
    }
}

/// Bounded undo/redo stack for non-destructive photo edits.
public struct AVIRAPhotoEditHistory: Sendable, Equatable {
    public let maxDepth: Int
    private var undoStack: [AVIRAPhotoEditSnapshot] = []
    private var redoStack: [AVIRAPhotoEditSnapshot] = []

    public init(maxDepth: Int = 50) {
        self.maxDepth = max(1, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoCount: Int { undoStack.count }
    public var redoCount: Int { redoStack.count }

    /// Records a prior snapshot before a new edit is applied.
    /// No-op if the snapshot is identical to the most recent undo entry.
    public mutating func record(_ priorSnapshot: AVIRAPhotoEditSnapshot) {
        if undoStack.last == priorSnapshot {
            return
        }
        undoStack.append(priorSnapshot)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        redoStack.removeAll()
    }

    /// Pops the previous snapshot and pushes `current` onto the redo stack.
    public mutating func undo(current: AVIRAPhotoEditSnapshot) -> AVIRAPhotoEditSnapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        if redoStack.count > maxDepth {
            redoStack.removeFirst(redoStack.count - maxDepth)
        }
        return previous
    }

    /// Pops the next redo snapshot and pushes `current` onto the undo stack.
    public mutating func redo(current: AVIRAPhotoEditSnapshot) -> AVIRAPhotoEditSnapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
        return next
    }

    public mutating func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }
}

// MARK: - Durable photo editor session persistence

/// Persists the active photo editing session (document metadata + source image bytes)
/// so editing state survives editor dismissal and app backgrounding.
public struct AVIRAPhotoSessionStore: Sendable {
    public let directoryURL: URL

    private var documentURL: URL { directoryURL.appendingPathComponent("session-document.json") }
    private var sourceImageURL: URL { directoryURL.appendingPathComponent("session-source.img") }

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> AVIRAPhotoSessionStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return AVIRAPhotoSessionStore(
            directoryURL: base
                .appendingPathComponent("AVIRA", isDirectory: true)
                .appendingPathComponent("PhotoEditorSession", isDirectory: true)
        )
    }

    public func saveDocument(_ document: AVIRAPhotoDocument) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(document)
        try data.write(to: documentURL, options: .atomic)
    }

    public func saveSourceImageData(_ imageData: Data) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try imageData.write(to: sourceImageURL, options: .atomic)
    }

    public func loadSession() -> (document: AVIRAPhotoDocument, sourceImageData: Data)? {
        guard let docData = try? Data(contentsOf: documentURL),
              let document = try? JSONDecoder().decode(AVIRAPhotoDocument.self, from: docData),
              let imageData = try? Data(contentsOf: sourceImageURL),
              !imageData.isEmpty else {
            return nil
        }
        return (document, imageData)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: documentURL)
        try? FileManager.default.removeItem(at: sourceImageURL)
    }
}
