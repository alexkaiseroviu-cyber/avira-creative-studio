import Foundation

public enum AVIRAProjectSchema {
    public static let currentVersion = 4
}

public enum AVIRAProjectError: Error, Equatable {
    case invalidProjectID
    case unsupportedSchema(Int)
    case futureSchemaIsReadOnly(Int)
    case invalidDocument
}

public enum AVIRAJSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([AVIRAJSONValue])
    case object([String: AVIRAJSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int64.self) { self = .integer(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([AVIRAJSONValue].self) { self = .array(value) }
        else if let value = try? container.decode([String: AVIRAJSONValue].self) { self = .object(value) }
        else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value.") }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

public struct AVIRATimebase: Codable, Equatable, Sendable {
    public var num: Int
    public var den: Int

    public init(num: Int, den: Int) throws {
        guard num > 0, den > 0 else { throw AVIRAProjectError.invalidDocument }
        let divisor = Self.gcd(num, den)
        self.num = num / divisor
        self.den = den / divisor
    }

    private enum CodingKeys: String, CodingKey {
        case num
        case den
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            num: container.decode(Int.self, forKey: .num),
            den: container.decode(Int.self, forKey: .den)
        )
    }

    public static let fps24 = try! AVIRATimebase(num: 24, den: 1)
    public static let fps30 = try! AVIRATimebase(num: 30, den: 1)
    public static let fps60 = try! AVIRATimebase(num: 60, den: 1)
    public static let fps23976 = try! AVIRATimebase(num: 24_000, den: 1_001)
    public static let fps2997 = try! AVIRATimebase(num: 30_000, den: 1_001)
    public static let fps5994 = try! AVIRATimebase(num: 60_000, den: 1_001)

    /// Exact frame duration in microseconds. May be fractional (e.g. 30000/1001).
    public var frameDurationUs: Double {
        Double(den) * 1_000_000 / Double(num)
    }

    /// Microseconds at the start of `frameIndex`: the first whole microsecond
    /// belonging to that frame (ceiling of the exact rational instant). Twin of
    /// TypeScript `frameIndexToUs` and C++ `frame_time_us_rational`.
    public func frameStartMicroseconds(_ frameIndex: Int64) -> Int64 {
        guard frameIndex > 0 else { return 0 }
        let numeratorRate = Int64(num)
        let (scaledDenominator, denominatorOverflow) = Int64(den).multipliedReportingOverflow(by: 1_000_000)
        if !denominatorOverflow {
            let (product, productOverflow) = frameIndex.multipliedReportingOverflow(by: scaledDenominator)
            if !productOverflow {
                let (ceilingNumerator, ceilingOverflow) = product.addingReportingOverflow(numeratorRate - 1)
                if !ceilingOverflow {
                    return ceilingNumerator / numeratorRate
                }
            }
        }

        let value = Double(frameIndex) * Double(den) * 1_000_000 / Double(num)
        guard value.isFinite, value < Double(Int64.max) else { return Int64.max }
        return max(0, Int64(ceil(value)))
    }

    /// Index of the frame containing `microseconds` (floor). Integer arithmetic
    /// matches TypeScript `usToFrameIndex`.
    public func frameIndex(containing microseconds: Int64) -> Int64 {
        guard microseconds > 0 else { return 0 }
        let numeratorRate = Int64(num)
        let (scaledDenominator, denominatorOverflow) = Int64(den).multipliedReportingOverflow(by: 1_000_000)
        if !denominatorOverflow, scaledDenominator != 0 {
            let (product, productOverflow) = microseconds.multipliedReportingOverflow(by: numeratorRate)
            if !productOverflow {
                return product / scaledDenominator
            }
        }
        let value = Double(microseconds) * Double(num) / (Double(den) * 1_000_000)
        guard value.isFinite else { return Int64.max }
        return value >= Double(Int64.max) ? Int64.max : Int64(floor(value))
    }

    /// Snap a microsecond time to the nearest frame boundary of this timebase.
    public func snapToFrameUs(_ microseconds: Int64) -> Int64 {
        guard microseconds > 0 else { return 0 }
        let index = (Double(microseconds) * Double(num) / (Double(den) * 1_000_000)).rounded()
        guard index.isFinite, index < Double(Int64.max) else { return Int64.max }
        return frameStartMicroseconds(Int64(index))
    }

    private static func gcd(_ lhs: Int, _ rhs: Int) -> Int {
        var a = lhs
        var b = rhs
        while b != 0 {
            let remainder = a % b
            a = b
            b = remainder
        }
        return max(1, a)
    }
}

public enum AVIRAClipKind: String, Codable, Sendable { case video, audio, text }
public enum AVIRASourceKind: String, Codable, Sendable { case photo, video, audio }
public enum AVIRAKeyframeParameter: String, Codable, Sendable { case positionX, positionY, opacity, scale, rotation, volume }
public enum AVIRAKeyframeInterpolation: String, Codable, Sendable { case linear, hold, bezier }

public struct AVIRAKeyframe: Codable, Equatable, Sendable {
    public var id: String
    public var parameter: AVIRAKeyframeParameter
    public var timeUs: Int64
    public var value: Double
    public var interpolation: AVIRAKeyframeInterpolation?
    public var controlPoints: [Double]?

    public init(
        id: String,
        parameter: AVIRAKeyframeParameter,
        timeUs: Int64,
        value: Double,
        interpolation: AVIRAKeyframeInterpolation? = nil,
        controlPoints: [Double]? = nil
    ) {
        self.id = id
        self.parameter = parameter
        self.timeUs = timeUs
        self.value = value
        self.interpolation = interpolation
        self.controlPoints = controlPoints
    }
}

public struct AVIRAClipColorGrade: Codable, Equatable, Sendable {
    public var exposure: Double
    public var contrast: Double
    public var saturation: Double
    public var temperature: Double

    public static let identity = AVIRAClipColorGrade(exposure: 0, contrast: 0, saturation: 0, temperature: 0)

    public init(exposure: Double = 0, contrast: Double = 0, saturation: Double = 0, temperature: Double = 0) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
    }
}

public struct AVIRAClipTransition: Codable, Equatable, Sendable {
    public var type: String
    public var durationUs: Int64
    /// Optional easing for the transition progress. nil = linear.
    public var easing: String?

    public init(type: String = "crossDissolve", durationUs: Int64, easing: String? = nil) {
        self.type = type
        self.durationUs = durationUs
        self.easing = easing
    }
}

/// Per-clip effect applied by the native compositor while the clip is on
/// screen. Order in the array is application order. Optional in the schema:
/// documents written before effects existed decode with `nil` and stay valid.
public enum AVIRAClipEffectKind: String, Codable, CaseIterable, Sendable {
    case vignette
    case filmGrain
    case gaussianBlur
    case sharpen
    case bloom

    /// Human-readable display name used by the editors.
    public var label: String {
        switch self {
        case .vignette: return "Vignette"
        case .filmGrain: return "Film Grain"
        case .gaussianBlur: return "Gaussian Blur"
        case .sharpen: return "Sharpen"
        case .bloom: return "Bloom"
        }
    }
}

public struct AVIRAClipEffect: Codable, Equatable, Sendable {
    public var id: String
    public var kind: AVIRAClipEffectKind
    /// 0...1. 0 renders the effect at its threshold (no visible change).
    public var intensity: Double
    public var isEnabled: Bool

    public init(
        id: String = "effect-\(UUID().uuidString.lowercased())",
        kind: AVIRAClipEffectKind,
        intensity: Double,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.intensity = max(0, min(1, intensity))
        self.isEnabled = isEnabled
    }
}

public struct AVIRATimelineClip: Codable, Equatable, Sendable {
    public var id: String
    public var kind: AVIRAClipKind
    public var name: String
    public var assetId: String?
    public var sourceUri: String?
    public var sourceKind: AVIRASourceKind?
    public var sourceStartUs: Int64?
    public var startUs: Int64
    public var durationUs: Int64
    public var color: String
    public var text: String?
    public var positionX: Double
    public var positionY: Double
    public var opacity: Double
    public var scale: Double?
    public var rotation: Double?
    public var volume: Double?
    public var colorGrade: AVIRAClipColorGrade?
    public var transitionIn: AVIRAClipTransition?
    public var transitionOut: AVIRAClipTransition?
    public var keyframes: [AVIRAKeyframe]
    /// Ordered per-clip effect stack rendered by the native compositor.
    /// nil (absent in the stored document) means the clip predates effects.
    public var effects: [AVIRAClipEffect]?

    public init(
        id: String,
        kind: AVIRAClipKind,
        name: String = "Untitled clip",
        assetId: String? = nil,
        sourceUri: String? = nil,
        sourceKind: AVIRASourceKind? = nil,
        sourceStartUs: Int64? = 0,
        startUs: Int64,
        durationUs: Int64,
        color: String = "#808080",
        text: String? = nil,
        positionX: Double = 0.5,
        positionY: Double = 0.5,
        opacity: Double = 1,
        scale: Double? = nil,
        rotation: Double? = nil,
        volume: Double? = nil,
        colorGrade: AVIRAClipColorGrade? = nil,
        transitionIn: AVIRAClipTransition? = nil,
        transitionOut: AVIRAClipTransition? = nil,
        keyframes: [AVIRAKeyframe] = [],
        effects: [AVIRAClipEffect]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.assetId = assetId
        self.sourceUri = sourceUri
        self.sourceKind = sourceKind
        self.sourceStartUs = sourceStartUs
        self.startUs = startUs
        self.durationUs = durationUs
        self.color = color
        self.text = text
        self.positionX = positionX
        self.positionY = positionY
        self.opacity = opacity
        self.scale = scale
        self.rotation = rotation
        self.volume = volume
        self.colorGrade = colorGrade
        self.transitionIn = transitionIn
        self.transitionOut = transitionOut
        self.keyframes = keyframes
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, name, assetId, sourceUri, sourceKind, sourceStartUs, startUs, durationUs
        case color, text, positionX, positionY, opacity, scale, rotation, volume, colorGrade
        case transitionIn, transitionOut, keyframes, effects
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(AVIRAClipKind.self, forKey: .kind)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled clip"
        assetId = try c.decodeIfPresent(String.self, forKey: .assetId)
        sourceUri = try c.decodeIfPresent(String.self, forKey: .sourceUri)
        sourceKind = try c.decodeIfPresent(AVIRASourceKind.self, forKey: .sourceKind)
        sourceStartUs = try c.decodeIfPresent(Int64.self, forKey: .sourceStartUs)
        startUs = try c.decodeIfPresent(Int64.self, forKey: .startUs) ?? 0
        durationUs = try c.decodeIfPresent(Int64.self, forKey: .durationUs) ?? 0
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#808080"
        text = try c.decodeIfPresent(String.self, forKey: .text)
        positionX = try c.decodeIfPresent(Double.self, forKey: .positionX) ?? 0.5
        positionY = try c.decodeIfPresent(Double.self, forKey: .positionY) ?? 0.5
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        scale = try c.decodeIfPresent(Double.self, forKey: .scale)
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation)
        volume = try c.decodeIfPresent(Double.self, forKey: .volume)
        colorGrade = try c.decodeIfPresent(AVIRAClipColorGrade.self, forKey: .colorGrade)
        transitionIn = try c.decodeIfPresent(AVIRAClipTransition.self, forKey: .transitionIn)
        transitionOut = try c.decodeIfPresent(AVIRAClipTransition.self, forKey: .transitionOut)
        keyframes = try c.decodeIfPresent([AVIRAKeyframe].self, forKey: .keyframes) ?? []
        effects = try c.decodeIfPresent([AVIRAClipEffect].self, forKey: .effects)
    }
}

public struct AVIRATimelineTrack: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var kind: AVIRAClipKind
    public var clips: [AVIRATimelineClip]
    public var muted: Bool
    public var solo: Bool
    public var locked: Bool
    public var hidden: Bool

    enum CodingKeys: String, CodingKey { case id, name, kind, clips, muted, solo, locked, hidden }

    public init(
        id: String,
        name: String,
        kind: AVIRAClipKind,
        clips: [AVIRATimelineClip] = [],
        muted: Bool = false,
        solo: Bool = false,
        locked: Bool = false,
        hidden: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.clips = clips
        self.muted = muted
        self.solo = solo
        self.locked = locked
        self.hidden = hidden
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Track"
        kind = try c.decode(AVIRAClipKind.self, forKey: .kind)
        clips = try c.decodeIfPresent([AVIRATimelineClip].self, forKey: .clips) ?? []
        muted = try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        solo = try c.decodeIfPresent(Bool.self, forKey: .solo) ?? false
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
    }
}

public enum AVIRAMediaAssetKind: String, Codable, Sendable { case video, audio, image, font }
public enum AVIRAMediaAssetStatus: String, Codable, Sendable { case ready, missing, proxying, failed }

public struct AVIRATimelineAsset: Codable, Equatable, Sendable {
    public var id: String
    public var kind: AVIRAMediaAssetKind
    public var uri: String
    public var name: String
    public var durationUs: Int64?
    public var metadata: [String: AVIRAJSONValue]?
    public var originalUri: String?
    public var durableUri: String?
    public var proxyUri: String?
    public var waveformUri: String?
    public var status: AVIRAMediaAssetStatus?
    public var sizeBytes: Int64?
    public var hash: String?
    public var probe: AVIRAJSONValue?
    public var lastSeenAt: String?

    public init(
        id: String,
        kind: AVIRAMediaAssetKind,
        uri: String,
        name: String,
        durationUs: Int64? = nil,
        metadata: [String: AVIRAJSONValue]? = nil,
        originalUri: String? = nil,
        durableUri: String? = nil,
        proxyUri: String? = nil,
        waveformUri: String? = nil,
        status: AVIRAMediaAssetStatus? = nil,
        sizeBytes: Int64? = nil,
        hash: String? = nil,
        probe: AVIRAJSONValue? = nil,
        lastSeenAt: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.uri = uri
        self.name = name
        self.durationUs = durationUs
        self.metadata = metadata
        self.originalUri = originalUri
        self.durableUri = durableUri
        self.proxyUri = proxyUri
        self.waveformUri = waveformUri
        self.status = status
        self.sizeBytes = sizeBytes
        self.hash = hash
        self.probe = probe
        self.lastSeenAt = lastSeenAt
    }
}

public struct AVIRATimelineMarker: Codable, Equatable, Sendable {
    public var id: String
    public var timeUs: Int64
    public var label: String
    public var color: String
}

public struct AVIRATimelineSelection: Codable, Equatable, Sendable {
    public var clipIds: [String]
    public var trackIds: [String]
    public var range: AVIRATimeRange?

    enum CodingKeys: String, CodingKey { case clipIds, trackIds, range }

    public init(clipIds: [String] = [], trackIds: [String] = [], range: AVIRATimeRange? = nil) {
        self.clipIds = clipIds
        self.trackIds = trackIds
        self.range = range
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        clipIds = try container.decodeIfPresent([String].self, forKey: .clipIds) ?? []
        trackIds = try container.decodeIfPresent([String].self, forKey: .trackIds) ?? []
        range = try container.decodeIfPresent(AVIRATimeRange.self, forKey: .range)
    }
}

public struct AVIRATimeRange: Codable, Equatable, Sendable {
    public var startUs: Int64
    public var endUs: Int64
}

public struct AVIRACanvas: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct AVIRAProjectSettings: Codable, Equatable, Sendable {
    public var canvas: AVIRACanvas
    public var frameRate: Int
    public var timebase: AVIRATimebase?
    public var workingColorSpace: String?
    public var audioSampleRate: Int?
    public var audioChannels: Int?

    enum CodingKeys: String, CodingKey { case canvas, frameRate, timebase, workingColorSpace, audioSampleRate, audioChannels }

    public init(
        canvas: AVIRACanvas,
        frameRate: Int,
        timebase: AVIRATimebase? = nil,
        workingColorSpace: String = "rec709",
        audioSampleRate: Int = 48_000,
        audioChannels: Int = 2
    ) {
        self.canvas = canvas
        self.frameRate = frameRate
        self.timebase = timebase
        self.workingColorSpace = workingColorSpace
        self.audioSampleRate = audioSampleRate
        self.audioChannels = audioChannels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        canvas = try c.decodeIfPresent(AVIRACanvas.self, forKey: .canvas) ?? AVIRACanvas(width: 1080, height: 1920)
        frameRate = try c.decodeIfPresent(Int.self, forKey: .frameRate) ?? 30
        timebase = try c.decodeIfPresent(AVIRATimebase.self, forKey: .timebase)
        workingColorSpace = try c.decodeIfPresent(String.self, forKey: .workingColorSpace) ?? "rec709"
        audioSampleRate = try c.decodeIfPresent(Int.self, forKey: .audioSampleRate) ?? 48_000
        audioChannels = try c.decodeIfPresent(Int.self, forKey: .audioChannels) ?? 2
    }
}

public struct AVIRATimelineSequence: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var tracks: [AVIRATimelineTrack]

    public init(id: String, name: String, tracks: [AVIRATimelineTrack]) {
        self.id = id
        self.name = name
        self.tracks = tracks
    }
}

public struct AVIRATimelineDocument: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var durationUs: Int64
    public var playheadUs: Int64
    public var tracks: [AVIRATimelineTrack]
    public var assets: [AVIRATimelineAsset]
    public var markers: [AVIRATimelineMarker]
    public var selection: AVIRATimelineSelection
    public var revision: Int
    public var settings: AVIRAProjectSettings?
    public var sequences: [AVIRATimelineSequence]
    public var activeSequenceId: String?
    public var readOnly: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, durationUs, playheadUs, tracks, assets, markers, selection, revision
        case settings, sequences, activeSequenceId, readOnly
    }

    public init(
        id: String,
        title: String,
        durationUs: Int64,
        playheadUs: Int64,
        tracks: [AVIRATimelineTrack],
        assets: [AVIRATimelineAsset],
        markers: [AVIRATimelineMarker],
        selection: AVIRATimelineSelection,
        revision: Int,
        settings: AVIRAProjectSettings? = nil,
        sequences: [AVIRATimelineSequence] = [],
        activeSequenceId: String? = nil,
        readOnly: Bool = false
    ) {
        self.id = id
        self.title = title
        self.durationUs = durationUs
        self.playheadUs = playheadUs
        self.tracks = tracks
        self.assets = assets
        self.markers = markers
        self.selection = selection
        self.revision = revision
        self.settings = settings
        self.sequences = sequences.isEmpty && !tracks.isEmpty
            ? [AVIRATimelineSequence(id: activeSequenceId ?? "seq-main", name: "Main", tracks: tracks)]
            : sequences
        self.activeSequenceId = activeSequenceId ?? (self.sequences.first?.id)
        self.readOnly = readOnly
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled project"
        durationUs = try c.decodeIfPresent(Int64.self, forKey: .durationUs) ?? 0
        playheadUs = try c.decodeIfPresent(Int64.self, forKey: .playheadUs) ?? 0
        assets = try c.decodeIfPresent([AVIRATimelineAsset].self, forKey: .assets) ?? []
        markers = try c.decodeIfPresent([AVIRATimelineMarker].self, forKey: .markers) ?? []
        selection = try c.decodeIfPresent(AVIRATimelineSelection.self, forKey: .selection) ?? AVIRATimelineSelection()
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        settings = try c.decodeIfPresent(AVIRAProjectSettings.self, forKey: .settings)
        sequences = try c.decodeIfPresent([AVIRATimelineSequence].self, forKey: .sequences) ?? []
        activeSequenceId = try c.decodeIfPresent(String.self, forKey: .activeSequenceId)
        readOnly = try c.decodeIfPresent(Bool.self, forKey: .readOnly) ?? false
        if let legacyTracks = try c.decodeIfPresent([AVIRATimelineTrack].self, forKey: .tracks) {
            tracks = legacyTracks
        } else {
            tracks = sequences.first?.tracks ?? []
        }
        if sequences.isEmpty, !tracks.isEmpty {
            sequences = [AVIRATimelineSequence(id: activeSequenceId ?? "seq-main", name: "Main", tracks: tracks)]
            activeSequenceId = activeSequenceId ?? "seq-main"
        }
    }

    /// Explicit timebase wins, then integer frame rate, then 30 fps.
    public var projectTimebase: AVIRATimebase {
        if let timebase = settings?.timebase { return timebase }
        if let frameRate = settings?.frameRate, let timebase = try? AVIRATimebase(num: frameRate, den: 1) {
            return timebase
        }
        return .fps30
    }
}

public struct AVIRAStoredProject: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var savedAt: String
    public var document: AVIRATimelineDocument

    public init(document: AVIRATimelineDocument, savedAt: Date = Date()) {
        schemaVersion = AVIRAProjectSchema.currentVersion
        self.savedAt = ISO8601DateFormatter().string(from: savedAt)
        self.document = document
    }
}

public struct AVIRADecodedProject: Sendable {
    public let stored: AVIRAStoredProject
    public let originalData: Data
    public let isReadOnly: Bool
    public let needsMigration: Bool
}

public enum AVIRAProjectCodec {
    public static func decode(_ data: Data) throws -> AVIRADecodedProject {
        guard let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let schemaVersion = envelope["schemaVersion"] as? Int else {
            throw AVIRAProjectError.invalidDocument
        }
        guard schemaVersion >= 1 else { throw AVIRAProjectError.unsupportedSchema(schemaVersion) }

        var stored: AVIRAStoredProject
        do {
            stored = try JSONDecoder().decode(AVIRAStoredProject.self, from: data)
        } catch {
            guard schemaVersion > AVIRAProjectSchema.currentVersion else { throw error }
            let compatibleEnvelope = replacingUnknownFutureEnumValues(in: envelope)
            let compatibleData = try JSONSerialization.data(withJSONObject: compatibleEnvelope)
            stored = try JSONDecoder().decode(AVIRAStoredProject.self, from: compatibleData)
        }
        let isReadOnly = stored.schemaVersion > AVIRAProjectSchema.currentVersion || stored.document.readOnly
        if isReadOnly {
            stored.document.readOnly = true
        }
        return AVIRADecodedProject(
            stored: stored,
            originalData: data,
            isReadOnly: isReadOnly,
            needsMigration: stored.schemaVersion < AVIRAProjectSchema.currentVersion
        )
    }

    private enum FutureEnumContext {
        case timelineElement
        case asset
    }

    private static func replacingUnknownFutureEnumValues(
        in value: Any,
        forKey key: String? = nil,
        context: FutureEnumContext? = nil
    ) -> Any {
        let valueContext: FutureEnumContext?
        switch key {
        case "tracks", "clips": valueContext = .timelineElement
        case "assets": valueContext = .asset
        default: valueContext = context
        }
        if let object = value as? [String: Any] {
            var normalized: [String: Any] = [:]
            for (childKey, childValue) in object {
                normalized[childKey] = replacingUnknownFutureEnumValues(
                    in: childValue,
                    forKey: childKey,
                    context: valueContext
                )
            }
            return normalized
        }
        if let array = value as? [Any] {
            return array.map {
                replacingUnknownFutureEnumValues(in: $0, forKey: key, context: valueContext)
            }
        }
        guard let key, let string = value as? String else { return value }

        let knownValues: Set<String>
        let fallback: String
        switch key {
        case "kind":
            switch valueContext {
            case .some(.asset): knownValues = ["video", "audio", "image", "font"]
            case .some(.timelineElement): knownValues = ["video", "audio", "text"]
            case .none: knownValues = ["video", "audio", "text", "image", "font"]
            }
            fallback = "video"
        case "sourceKind":
            knownValues = ["photo", "video", "audio"]
            fallback = "video"
        case "parameter":
            knownValues = ["positionX", "positionY", "opacity", "scale", "rotation", "volume"]
            fallback = "opacity"
        case "interpolation":
            knownValues = ["linear", "hold", "bezier"]
            fallback = "linear"
        case "status":
            knownValues = ["ready", "missing", "proxying", "failed"]
            fallback = "ready"
        default:
            return value
        }
        return knownValues.contains(string) ? string : fallback
    }

    public static func encode(_ document: AVIRATimelineDocument, savedAt: Date = Date()) throws -> Data {
        guard !document.id.isEmpty else { throw AVIRAProjectError.invalidDocument }
        guard !document.readOnly else { throw AVIRAProjectError.futureSchemaIsReadOnly(AVIRAProjectSchema.currentVersion + 1) }
        var canonical = document
        if canonical.sequences.isEmpty {
            canonical.sequences = [AVIRATimelineSequence(id: canonical.activeSequenceId ?? "seq-main", name: "Main", tracks: canonical.tracks)]
        } else if let index = canonical.sequences.firstIndex(where: { $0.id == canonical.activeSequenceId }) {
            canonical.sequences[index].tracks = canonical.tracks
        } else if canonical.sequences.count == 1 {
            canonical.sequences[0].tracks = canonical.tracks
            canonical.activeSequenceId = canonical.sequences[0].id
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(AVIRAStoredProject(document: canonical, savedAt: savedAt))
    }
}
