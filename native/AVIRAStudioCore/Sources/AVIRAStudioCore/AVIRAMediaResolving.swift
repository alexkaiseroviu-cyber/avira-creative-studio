import Foundation

/// Resolves a timeline clip to a local playable media URL. Playback, proxy,
/// export, and project integrity share these rules.
public protocol AVIRAMediaSourceResolving: Sendable {
    /// Returns a playable local file URL for the clip, or nil when the source
    /// is missing. Implementations must not perform I/O on the main actor.
    func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL?
}

/// Test and tooling resolver that maps clip identifiers to URLs.
public struct AVIRAStaticMediaResolver: AVIRAMediaSourceResolving {
    public var urlsByClipID: [String: URL]

    public init(urlsByClipID: [String: URL] = [:]) {
        self.urlsByClipID = urlsByClipID
    }

    public func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL? {
        urlsByClipID[clip.id]
    }
}

/// Resolves `file://` URIs and document asset paths that exist on disk.
public struct AVIRAFileExistenceResolver: AVIRAMediaSourceResolving, @unchecked Sendable {
    public var fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL? {
        let asset = clip.assetId.flatMap { assetId in document.assets.first { $0.id == assetId } }
        let candidates = [clip.sourceUri, asset?.durableUri, asset?.uri, asset?.originalUri]
        for candidate in candidates {
            guard let candidate, let url = Self.fileURL(from: candidate) else { continue }
            if fileManager.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private static func fileURL(from value: String) -> URL? {
        if value.hasPrefix("file:"), let url = URL(string: value), url.isFileURL {
            return url
        }
        if value.hasPrefix("/") {
            return URL(fileURLWithPath: value)
        }
        return nil
    }
}