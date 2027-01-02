import Foundation

/// Outcome of checking a project's media references against the files that are
/// actually present on this device (Phase 2, objective F: missing-media
/// detection and recovery).
public struct AVIRAProjectIntegrityReport: Equatable, Sendable {
    public struct Issue: Equatable, Sendable {
        public enum Code: String, Sendable {
            /// The clip's media could not be resolved to a local file.
            case missingSource
            /// The clip names an asset id that is not in the document's asset table.
            case danglingAssetReference
        }

        public let code: Code
        public let clipID: String
        public let assetID: String?
        public let message: String
    }

    /// Every problem found, in timeline order (track order, then clip start).
    public let issues: [Issue]
    /// Assets that are referenced by clips, none of which could be resolved.
    public let missingAssetIDs: Set<String>
    /// Assets with at least one referencing clip that resolved to a local file.
    public let availableAssetIDs: Set<String>

    public var isHealthy: Bool { issues.isEmpty }

    public var hasMissingMedia: Bool {
        issues.contains { $0.code == .missingSource }
    }

    /// Clip ids whose media is missing, in timeline order.
    public var missingClipIDs: [String] {
        issues.filter { $0.code == .missingSource }.map { $0.clipID }
    }
}

/// A reconciled document together with the report that produced it.
public struct AVIRAProjectIntegrityResult: Equatable, Sendable {
    /// The document with asset statuses corrected to match the device.
    public let document: AVIRATimelineDocument
    public let report: AVIRAProjectIntegrityReport
    /// True when `document` differs from the document that was audited.
    public let documentChanged: Bool
}

/// Detects missing media and keeps asset statuses truthful.
///
/// Resolution goes through `AVIRAMediaSourceResolving`, the same rules that
/// playback, proxy, and export use, so "missing" here means exactly "the
/// pipeline could not play it". Only the document's active tracks are audited;
/// assets referenced solely by inactive sequences are left untouched.
public enum AVIRAProjectIntegrity {

    /// Checks every non-text clip in the document. Nothing is modified.
    public static func audit(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving
    ) -> AVIRAProjectIntegrityReport {
        let knownAssetIDs = Set(document.assets.map { $0.id })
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

    /// Corrects asset statuses from a report without touching anything else.
    ///
    /// - A missing asset whose status is `ready` (or unset) becomes `missing`.
    /// - An asset marked `missing` that resolves again becomes `ready`.
    /// - `proxying` and `failed` are in-flight or terminal states owned by the
    ///   proxy pipeline and are never overwritten here.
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

    /// Audits the document and returns it with corrected asset statuses.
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

    /// Loads a project, audits its media references, and persists corrected
    /// asset statuses (with a revision bump, like any other edit) when anything
    /// changed. Returns nil when the project does not exist.
    ///
    /// Future-schema (read-only) projects are audited but never rewritten; the
    /// returned result carries the report and the unmodified document.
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
