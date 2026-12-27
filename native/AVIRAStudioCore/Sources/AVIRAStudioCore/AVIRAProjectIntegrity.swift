import Foundation

/// Outcome of checking a project's media references against files present on
/// this device.
public struct AVIRAProjectIntegrityReport: Equatable, Sendable {
    public struct Issue: Equatable, Sendable {
        public enum Code: String, Sendable {
            case missingSource
            case danglingAssetReference
        }

        public let code: Code
        public let clipID: String
        public let assetID: String?
        public let message: String

        public init(code: Code, clipID: String, assetID: String?, message: String) {
            self.code = code
            self.clipID = clipID
            self.assetID = assetID
            self.message = message
        }
    }

    public let issues: [Issue]
    public let missingAssetIDs: Set<String>
    public let availableAssetIDs: Set<String>

    public var isHealthy: Bool { issues.isEmpty }

    public var hasMissingMedia: Bool {
        issues.contains { $0.code == .missingSource }
    }

    public var missingClipIDs: [String] {
        issues.filter { $0.code == .missingSource }.map(\.clipID)
    }

    public init(issues: [Issue], missingAssetIDs: Set<String>, availableAssetIDs: Set<String>) {
        self.issues = issues
        self.missingAssetIDs = missingAssetIDs
        self.availableAssetIDs = availableAssetIDs
    }
}

public struct AVIRAProjectIntegrityResult: Equatable, Sendable {
    public let document: AVIRATimelineDocument
    public let report: AVIRAProjectIntegrityReport
    public let documentChanged: Bool
}

/// Detects missing media and keeps asset statuses truthful. Resolution uses
/// the same `AVIRAMediaSourceResolving` rules as playback and export.
public enum AVIRAProjectIntegrity {
    public static func audit(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving
    ) -> AVIRAProjectIntegrityReport {
        let knownAssetIDs = Set(document.assets.map(\.id))
        var issues: [AVIRAProjectIntegrityReport.Issue] = []
        var resolvedAssetIDs = Set<String>()
        var unresolvedAssetIDs = Set<String>()

        for track in document.tracks {
            let orderedClips = track.clips.sorted { lhs, rhs in
                lhs.startUs == rhs.startUs ? lhs.id < rhs.id : lhs.startUs < rhs.startUs
            }
            for clip in orderedClips where clip.kind != .text {
                var knownAssetID: String?
                if let assetID = clip.assetId {
                    if knownAssetIDs.contains(assetID) {
                        knownAssetID = assetID
                    } else {
                        issues.append(AVIRAProjectIntegrityReport.Issue(
                            code: .danglingAssetReference,
                            clipID: clip.id,
                            assetID: assetID,
                            message: "Clip '\(clip.name)' refers to asset '\(assetID)', which is not in this project's media list."
                        ))
                    }
                }

                if resolver.resolvePlayableURL(for: clip, in: document) != nil {
                    if let knownAssetID {
                        resolvedAssetIDs.insert(knownAssetID)
                    }
                } else {
                    issues.append(AVIRAProjectIntegrityReport.Issue(
                        code: .missingSource,
                        clipID: clip.id,
                        assetID: clip.assetId,
                        message: "Media for '\(clip.name)' is missing from this device."
                    ))
                    if let knownAssetID {
                        unresolvedAssetIDs.insert(knownAssetID)
                    }
                }
            }
        }

        return AVIRAProjectIntegrityReport(
            issues: issues,
            missingAssetIDs: unresolvedAssetIDs.subtracting(resolvedAssetIDs),
            availableAssetIDs: resolvedAssetIDs
        )
    }

    public static func applyingStatuses(
        from report: AVIRAProjectIntegrityReport,
        to document: AVIRATimelineDocument
    ) -> AVIRATimelineDocument {
        var updated = document
        for index in updated.assets.indices {
            let assetID = updated.assets[index].id
            let current = updated.assets[index].status
            if report.missingAssetIDs.contains(assetID) {
                if current == nil || current == .ready {
                    updated.assets[index].status = .missing
                }
            } else if report.availableAssetIDs.contains(assetID), current == .missing {
                updated.assets[index].status = .ready
            }
        }
        return updated
    }

    public static func reconcile(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving
    ) -> AVIRAProjectIntegrityResult {
        let report = audit(document: document, resolver: resolver)
        let updated = applyingStatuses(from: report, to: document)
        return AVIRAProjectIntegrityResult(
            document: updated,
            report: report,
            documentChanged: updated != document
        )
    }
}

extension AVIRAProjectFileStore {
    public func reconcileMedia(
        projectID: String,
        resolver: any AVIRAMediaSourceResolving
    ) throws -> AVIRAProjectIntegrityResult? {
        guard let decoded = try load(projectID: projectID) else { return nil }
        let result = AVIRAProjectIntegrity.reconcile(
            document: decoded.stored.document,
            resolver: resolver
        )
        if decoded.isReadOnly {
            return AVIRAProjectIntegrityResult(
                document: decoded.stored.document,
                report: result.report,
                documentChanged: false
            )
        }
        guard result.documentChanged else { return result }
        var persisted = result.document
        persisted.revision += 1
        try save(persisted)
        return AVIRAProjectIntegrityResult(
            document: persisted,
            report: result.report,
            documentChanged: true
        )
    }
}