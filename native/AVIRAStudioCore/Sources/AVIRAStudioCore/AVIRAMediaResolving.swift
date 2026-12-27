import Foundation

/// Concrete `AVIRAMediaSourceResolving` implementations for tests, tooling,
/// and on-disk project reconciliation. The protocol itself is declared in
/// `AVIRATimelineComposer.swift` so playback, proxy, export, and integrity all
/// share one resolution contract.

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