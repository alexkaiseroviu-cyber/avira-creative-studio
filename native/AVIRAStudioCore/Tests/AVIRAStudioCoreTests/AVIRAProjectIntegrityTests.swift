import XCTest
@testable import AVIRAStudioCore

final class AVIRAProjectIntegrityTests: XCTestCase {

    /// Resolves only the clips whose ids it was given.
    private struct StubResolver: AVIRAMediaSourceResolving {
        let resolvableClipIDs: Set<String>

        func resolvePlayableURL(for clip: AVIRATimelineClip, in document: AVIRATimelineDocument) -> URL? {
            resolvableClipIDs.contains(clip.id) ? URL(fileURLWithPath: "/tmp/\(clip.id).mov") : nil
        }
    }

    private func makeAsset(_ id: String, status: AVIRAMediaAssetStatus? = nil) -> AVIRATimelineAsset {
        AVIRATimelineAsset(
            id: id,
            kind: .video,
            uri: "file:///\(id).mov",
            name: "\(id).mov",
            status: status
        )
    }

    private func makeClip(
        _ id: String,
        assetId: String?,
        startUs: Int64 = 0,
        kind: AVIRAClipKind = .video
    ) -> AVIRATimelineClip {
        AVIRATimelineClip(
            id: id,
            kind: kind,
            name: id,
            assetId: assetId,
            startUs: startUs,
            durationUs: 1_000_000
        )
    }

    private func makeDocument(
        assets: [AVIRATimelineAsset],
        clips: [AVIRATimelineClip]
    ) -> AVIRATimelineDocument {
        AVIRATimelineDocument(
            id: "project-integrity",
            title: "Integrity",
            durationUs: 4_000_000,
            playheadUs: 0,
            tracks: [AVIRATimelineTrack(id: "video-1", name: "Video 1", kind: .video, clips: clips)],
            assets: assets,
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 3
        )
    }

    private func status(of assetID: String, in document: AVIRATimelineDocument) -> AVIRAMediaAssetStatus? {
        document.assets.first(where: { $0.id == assetID })?.status
    }

    // MARK: - Audit

    func testHealthyProjectHasNoIssues() {
        let document = makeDocument(
            assets: [makeAsset("a1"), makeAsset("a2")],
            clips: [makeClip("c1", assetId: "a1"), makeClip("c2", assetId: "a2", startUs: 1_000_000)]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: ["c1", "c2"])
        )
        XCTAssertTrue(report.isHealthy)
        XCTAssertFalse(report.hasMissingMedia)
        XCTAssertEqual(report.availableAssetIDs, Set(["a1", "a2"]))
        XCTAssertTrue(report.missingAssetIDs.isEmpty)
    }

    func testMissingClipIsReportedWithItsAsset() {
        let document = makeDocument(
            assets: [makeAsset("a1"), makeAsset("a2")],
            clips: [makeClip("c1", assetId: "a1"), makeClip("c2", assetId: "a2", startUs: 1_000_000)]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertTrue(report.hasMissingMedia)
        XCTAssertFalse(report.isHealthy)
        XCTAssertEqual(report.missingClipIDs, ["c2"])
        XCTAssertEqual(report.missingAssetIDs, Set(["a2"]))
        XCTAssertEqual(report.availableAssetIDs, Set(["a1"]))
        XCTAssertEqual(report.issues.first?.code, .missingSource)
        XCTAssertEqual(report.issues.first?.assetID, "a2")
    }

    func testAssetStaysAvailableWhenAnyReferencingClipResolves() {
        let document = makeDocument(
            assets: [makeAsset("a1")],
            clips: [makeClip("c1", assetId: "a1"), makeClip("c2", assetId: "a1", startUs: 1_000_000)]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertTrue(report.missingAssetIDs.isEmpty)
        XCTAssertEqual(report.availableAssetIDs, Set(["a1"]))
        XCTAssertEqual(report.missingClipIDs, ["c2"])
    }

    func testDanglingAssetReferenceIsReportedEvenWhenClipResolves() {
        let document = makeDocument(
            assets: [makeAsset("a1")],
            clips: [makeClip("c1", assetId: "ghost")]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertEqual(report.issues.count, 1)
        XCTAssertEqual(report.issues.first?.code, .danglingAssetReference)
        XCTAssertEqual(report.issues.first?.assetID, "ghost")
        XCTAssertFalse(report.hasMissingMedia)
        XCTAssertFalse(report.isHealthy)
        XCTAssertTrue(report.missingAssetIDs.isEmpty)
    }

    func testDanglingAndUnresolvedClipReportsBothIssues() {
        let document = makeDocument(
            assets: [],
            clips: [makeClip("c1", assetId: "ghost")]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertEqual(report.issues.map { $0.code }, [.danglingAssetReference, .missingSource])
        XCTAssertTrue(report.missingAssetIDs.isEmpty)
    }

    func testClipWithoutAssetIDIsCheckedByResolverOnly() {
        let document = makeDocument(
            assets: [makeAsset("a1")],
            clips: [makeClip("c1", assetId: nil)]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertEqual(report.missingClipIDs, ["c1"])
        XCTAssertNil(report.issues.first?.assetID)
        XCTAssertTrue(report.missingAssetIDs.isEmpty)
    }

    func testTextClipsAreNotAudited() {
        let document = makeDocument(
            assets: [],
            clips: [makeClip("title-1", assetId: nil, kind: .text)]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertTrue(report.isHealthy)
    }

    func testIssuesFollowTimelineOrder() {
        let document = makeDocument(
            assets: [makeAsset("a1")],
            clips: [
                makeClip("late", assetId: "a1", startUs: 2_000_000),
                makeClip("early", assetId: "a1", startUs: 0)
            ]
        )
        let report = AVIRAProjectIntegrity.audit(
            document: document,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertEqual(report.missingClipIDs, ["early", "late"])
    }

    // MARK: - Reconcile

    func testReconcileMarksMissingAssetsAndRecoversThemWhenMediaReturns() {
        let document = makeDocument(
            assets: [
                makeAsset("a1", status: .ready),
                makeAsset("a2", status: .ready),
                makeAsset("a3", status: .proxying),
                makeAsset("a4")
            ],
            clips: [
                makeClip("c1", assetId: "a1"),
                makeClip("c2", assetId: "a2", startUs: 1_000_000),
                makeClip("c3", assetId: "a3", startUs: 2_000_000)
            ]
        )

        let missing = AVIRAProjectIntegrity.reconcile(
            document: document,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertTrue(missing.documentChanged)
        XCTAssertEqual(missing.report.missingAssetIDs, Set(["a2", "a3"]))
        XCTAssertEqual(status(of: "a1", in: missing.document), .ready)
        XCTAssertEqual(status(of: "a2", in: missing.document), .missing)
        // In-flight proxy work is owned by the proxy pipeline and is never overwritten.
        XCTAssertEqual(status(of: "a3", in: missing.document), .proxying)
        // Unreferenced assets are not audited.
        XCTAssertNil(status(of: "a4", in: missing.document))

        let recovered = AVIRAProjectIntegrity.reconcile(
            document: missing.document,
            resolver: StubResolver(resolvableClipIDs: ["c1", "c2", "c3"])
        )
        XCTAssertTrue(recovered.documentChanged)
        XCTAssertEqual(status(of: "a2", in: recovered.document), .ready)
        XCTAssertEqual(status(of: "a3", in: recovered.document), .proxying)

        let settled = AVIRAProjectIntegrity.reconcile(
            document: recovered.document,
            resolver: StubResolver(resolvableClipIDs: ["c1", "c2", "c3"])
        )
        XCTAssertFalse(settled.documentChanged)
        XCTAssertEqual(settled.document, recovered.document)
    }

    func testReconcileOnlyChangesAssetStatuses() {
        let document = makeDocument(
            assets: [makeAsset("a1", status: .ready)],
            clips: [makeClip("c1", assetId: "a1")]
        )
        let result = AVIRAProjectIntegrity.reconcile(
            document: document,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        var expected = document
        expected.assets[0].status = .missing
        XCTAssertEqual(result.document, expected)
        XCTAssertEqual(result.document.revision, document.revision)
    }

    // MARK: - Store integration

    func testStoreReconcilePersistsStatusChangesAndBumpsRevision() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let document = makeDocument(
            assets: [makeAsset("a1", status: .ready)],
            clips: [makeClip("c1", assetId: "a1")]
        )
        try await store.save(document)

        let missing = try await store.reconcileMedia(
            projectID: document.id,
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertEqual(missing?.report.missingAssetIDs, Set(["a1"]))
        XCTAssertEqual(missing?.documentChanged, true)
        XCTAssertEqual(missing?.document.revision, 4)
        let afterMissing = try await store.load(projectID: document.id)
        XCTAssertEqual(afterMissing?.stored.document.assets.first?.status, .missing)
        XCTAssertEqual(afterMissing?.stored.document.revision, 4)

        let recovered = try await store.reconcileMedia(
            projectID: document.id,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertEqual(recovered?.documentChanged, true)
        XCTAssertEqual(recovered?.document.revision, 5)
        let afterRecovery = try await store.load(projectID: document.id)
        XCTAssertEqual(afterRecovery?.stored.document.assets.first?.status, .ready)

        let settled = try await store.reconcileMedia(
            projectID: document.id,
            resolver: StubResolver(resolvableClipIDs: ["c1"])
        )
        XCTAssertEqual(settled?.documentChanged, false)
        let afterSettled = try await store.load(projectID: document.id)
        XCTAssertEqual(afterSettled?.stored.document.revision, 5)
    }

    func testStoreReconcileReturnsNilForUnknownProject() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let result = try await store.reconcileMedia(
            projectID: "project-unknown",
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertNil(result)
    }

    func testStoreReconcileNeverRewritesFutureSchemaProjects() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let future = """
        {"schemaVersion":5,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"project-future-ro","title":"Future","revision":1,"tracks":[{"id":"t1","kind":"video","clips":[{"id":"c1","kind":"video","assetId":"a1","startUs":0,"durationUs":1000000}]}],"assets":[{"id":"a1","kind":"video","uri":"file:///a1.mov","name":"a1","status":"ready"}]}}
        """
        _ = try await store.importLegacyRecords(["avira.project.project-future-ro": future])

        let result = try await store.reconcileMedia(
            projectID: "project-future-ro",
            resolver: StubResolver(resolvableClipIDs: [])
        )
        XCTAssertEqual(result?.report.missingAssetIDs, Set(["a1"]))
        XCTAssertEqual(result?.documentChanged, false)
        let loaded = try await store.load(projectID: "project-future-ro")
        XCTAssertEqual(loaded?.originalData, Data(future.utf8))
    }
}
