import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAProjectCodecTests: XCTestCase {
    func testLegacyProjectDefaultsAndSequenceMigration() throws {
        let json = """
        {
          "schemaVersion": 2,
          "savedAt": "2026-01-01T00:00:00Z",
          "document": {
            "id": "project-legacy_01",
            "title": "Legacy edit",
            "durationUs": 12000000,
            "playheadUs": 1000000,
            "revision": 3,
            "tracks": [{
              "id": "video-1",
              "name": "Video 1",
              "kind": "video",
              "clips": [{
                "id": "clip-1",
                "kind": "video",
                "name": "Source",
                "startUs": 0,
                "durationUs": 4000000,
                "color": "#ffffff"
              }]
            }]
          }
        }
        """
        let decoded = try AVIRAProjectCodec.decode(Data(json.utf8))
        XCTAssertTrue(decoded.needsMigration)
        XCTAssertFalse(decoded.isReadOnly)
        XCTAssertEqual(decoded.stored.document.tracks.count, 1)
        XCTAssertEqual(decoded.stored.document.tracks[0].clips[0].positionX, 0.5)
        XCTAssertEqual(decoded.stored.document.tracks[0].clips[0].opacity, 1)
        XCTAssertEqual(decoded.stored.document.tracks[0].muted, false)
        XCTAssertEqual(decoded.stored.document.sequences.first?.id, "seq-main")
        XCTAssertEqual(decoded.stored.document.selection.clipIds, [])
    }

    func testVersionFourSequenceOnlyShapeRestoresTrackMirror() throws {
        let json = """
        {
          "schemaVersion": 4,
          "savedAt": "2026-01-01T00:00:00Z",
          "document": {
            "id": "project-v4",
            "sequences": [{
              "id": "seq-main",
              "name": "Main",
              "tracks": [{
                "id": "audio-1",
                "name": "Music",
                "kind": "audio",
                "clips": []
              }]
            }],
            "activeSequenceId": "seq-main"
          }
        }
        """
        let decoded = try AVIRAProjectCodec.decode(Data(json.utf8))
        XCTAssertFalse(decoded.needsMigration)
        XCTAssertEqual(decoded.stored.document.tracks.first?.id, "audio-1")
    }

    func testFutureSchemaIsReadOnlyAndOriginalBytesRemainAvailable() throws {
        let json = """
        {"schemaVersion":5,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"future","futureField":{"x":1}}}
        """
        let data = Data(json.utf8)
        let decoded = try AVIRAProjectCodec.decode(data)
        XCTAssertTrue(decoded.isReadOnly)
        XCTAssertEqual(decoded.originalData, data)
        XCTAssertEqual(decoded.stored.document.id, "future")
    }

    func testFutureSchemaWithUnknownEnumsRemainsReadableAndPreservesOriginalBytes() throws {
        let json = """
        {"schemaVersion":5,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"future-enums","tracks":[{"id":"track-1","kind":"particle","clips":[{"id":"clip-1","kind":"image","name":"Future clip","durationUs":1000000,"keyframes":[{"id":"key-1","parameter":"depth","timeUs":0,"value":1,"interpolation":"spline"}]}]}],"assets":[{"id":"asset-1","kind":"model","uri":"file:///model","name":"Model","status":"rendering"}]}}
        """
        let original = Data(json.utf8)

        let decoded = try AVIRAProjectCodec.decode(original)

        XCTAssertTrue(decoded.isReadOnly)
        XCTAssertEqual(decoded.stored.document.tracks.first?.kind, .video)
        XCTAssertEqual(decoded.stored.document.tracks.first?.clips.first?.kind, .video)
        XCTAssertEqual(decoded.stored.document.tracks.first?.clips.first?.keyframes.first?.parameter, .opacity)
        XCTAssertEqual(decoded.originalData, original)
        XCTAssertThrowsError(try AVIRAProjectCodec.encode(decoded.stored.document))
    }


    func testLegacyImportChoosesNewestRecoveryAndPreservesOutbox() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let primary = """
        {"schemaVersion":3,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"project-import","title":"Primary","durationUs":1000000,"playheadUs":0,"revision":1,"tracks":[]}}
        """
        let recovery = """
        {"schemaVersion":3,"savedAt":"2026-01-02T00:00:00Z","document":{"id":"project-import","title":"Recovered","durationUs":2000000,"playheadUs":0,"revision":2,"tracks":[]}}
        """
        let outbox = """
        [{"id":"project-import:2","projectId":"project-import","revision":2,"queuedAt":"2026-01-02T00:00:00Z"}]
        """
        let report = try await store.importLegacyRecords([
            "avira.project.project-import": primary,
            "avira.project.project-import.recovery": recovery,
            "avira.project.sync-outbox": outbox
        ])
        XCTAssertEqual(report.importedProjects, 1)
        XCTAssertEqual(report.importedOutboxEntries, 1)
        XCTAssertTrue(report.preservedOutbox)
        let loaded = try await store.load(projectID: "project-import")
        XCTAssertEqual(loaded?.stored.document.title, "Recovered")
        let outboxEntries = try await store.loadSyncOutbox()
        XCTAssertEqual(outboxEntries.first?.id, "project-import:2")
    }

    func testLegacyImportPreservesFutureSchemaBytesWithoutDowngrade() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let future = """
        {"schemaVersion":8,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"project-future","futureField":{"opaque":true}}}
        """
        let report = try await store.importLegacyRecords([
            "avira.project.project-future": future
        ])
        XCTAssertEqual(report.importedProjects, 1)
        XCTAssertEqual(report.preservedFutureProjects, 1)
        let loaded = try await store.load(projectID: "project-future")
        XCTAssertTrue(loaded?.isReadOnly == true)
        XCTAssertEqual(loaded?.originalData, Data(future.utf8))
        do {
            try await store.save(loaded!.stored.document)
            XCTFail("A future-schema project must remain read-only.")
        } catch {
            XCTAssertEqual(error as? AVIRAProjectError, .futureSchemaIsReadOnly(5))
        }
    }


    func testLegacyImportDoesNotOverwriteNewerNativeProjectAndIsIdempotent() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let native = AVIRATimelineDocument(
            id: "project-existing",
            title: "Native newer copy",
            durationUs: 4_000_000,
            playheadUs: 0,
            tracks: [],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 9
        )
        try await store.save(native)
        let legacy = """
        {"schemaVersion":3,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"project-existing","title":"Legacy older copy","durationUs":1000000,"playheadUs":0,"revision":2,"tracks":[]}}
        """
        let records = ["avira.project.project-existing": legacy]
        let first = try await store.importLegacyRecords(records)
        XCTAssertEqual(first.importedProjects, 0)
        XCTAssertEqual(first.preservedExistingProjects, 1)
        XCTAssertFalse(first.alreadyCompleted)
        let loaded = try await store.load(projectID: "project-existing")
        XCTAssertEqual(loaded?.stored.document.title, "Native newer copy")

        let second = try await store.importLegacyRecords(records)
        XCTAssertTrue(second.alreadyCompleted)
        XCTAssertEqual(second.importedProjects, 0)
    }


    func testLegacyOutboxSnapshotReplacesDrainedEntriesOnRepeatedImport() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let firstSnapshot = """
        [
          {"id":"project-a:1","projectId":"project-a","revision":1,"queuedAt":"2026-01-01T00:00:00Z"},
          {"id":"project-b:1","projectId":"project-b","revision":1,"queuedAt":"2026-01-01T00:01:00Z"}
        ]
        """
        let secondSnapshot = "[]"
        _ = try await store.importLegacyRecords(["avira.project.sync-outbox": firstSnapshot])
        let report = try await store.importLegacyRecords(["avira.project.sync-outbox": secondSnapshot])
        XCTAssertTrue(report.alreadyCompleted)
        let outbox = try await store.loadSyncOutbox()
        XCTAssertEqual(outbox.count, 0)
    }


    func testDeletingProjectAlsoRemovesItsPendingSyncEntries() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let document = AVIRATimelineDocument(
            id: "project-delete",
            title: "Delete me",
            durationUs: 1_000_000,
            playheadUs: 0,
            tracks: [],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 1
        )
        try await store.save(document)
        let outbox = """
        [{"id":"project-delete:1","projectId":"project-delete","revision":1,"queuedAt":"2026-01-01T00:00:00Z"},{"id":"other:1","projectId":"other","revision":1,"queuedAt":"2026-01-01T00:01:00Z"}]
        """
        _ = try await store.importLegacyRecords(["avira.project.sync-outbox": outbox])
        try await store.delete(projectID: "project-delete")
        let deleted = try await store.load(projectID: "project-delete")
        XCTAssertNil(deleted)
        let remaining = try await store.loadSyncOutbox()
        XCTAssertEqual(remaining.map(\.projectId), ["other"])
    }

    func testRationalTimebaseRoundTripsFrameBoundaries() throws {
        let timebase = try AVIRATimebase(num: 30_000, den: 1_001)
        XCTAssertEqual(timebase.num, 30_000)
        XCTAssertEqual(timebase.den, 1_001)
        for frame in [Int64(0), 1, 2, 100, 10_000, 100_000] {
            let start = timebase.frameStartMicroseconds(frame)
            XCTAssertEqual(timebase.frameIndex(containing: start), frame)
        }
    }

    func testFileStorePersistsAndRejectsUnsafeIdentifiers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        var document = AVIRATimelineDocument(
            id: "project-safe_1",
            title: "Test",
            durationUs: 5_000_000,
            playheadUs: 0,
            tracks: [],
            assets: [],
            markers: [],
            selection: AVIRATimelineSelection(),
            revision: 0,
            settings: nil,
            sequences: [],
            activeSequenceId: nil,
            readOnly: false
        )
        try await store.save(document, savedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let loaded = try await store.load(projectID: document.id)
        XCTAssertEqual(loaded?.stored.document.title, "Test")
        XCTAssertEqual(loaded?.stored.schemaVersion, 4)
        document.id = "../escape"
        do {
            try await store.save(document)
            XCTFail("Unsafe project identifier was accepted.")
        } catch {
            XCTAssertEqual(error as? AVIRAProjectError, .invalidProjectID)
        }
    }

    func testLegacyImportPrefersFutureSchemaOverNewerLowerSchemaRevision() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAProjectFileStore(directoryURL: root)
        let future = """
        {"schemaVersion":8,"savedAt":"2026-01-01T00:00:00Z","document":{"id":"project-schema-priority","title":"Future project","revision":1,"futureField":{"opaque":true}}}
        """
        let current = """
        {"schemaVersion":4,"savedAt":"2027-01-01T00:00:00Z","document":{"id":"project-schema-priority","title":"Newer legacy copy","revision":999,"tracks":[]}}
        """

        let report = try await store.importLegacyRecords([
            "avira.project.project-schema-priority": current,
            "avira.project.project-schema-priority.recovery": future,
        ])

        XCTAssertEqual(report.importedProjects, 1)
        XCTAssertEqual(report.preservedFutureProjects, 1)
        let loaded = try await store.load(projectID: "project-schema-priority")
        XCTAssertTrue(loaded?.isReadOnly == true)
        XCTAssertEqual(loaded?.stored.document.title, "Future project")
        XCTAssertEqual(loaded?.originalData, Data(future.utf8))
    }

    func testTimebaseDecoderRejectsNonpositiveAndMissingComponents() throws {
        for json in [
            #"{"num":0,"den":1}"#,
            #"{"num":30,"den":-1}"#,
            #"{"num":30}"#,
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(AVIRATimebase.self, from: Data(json.utf8)))
        }
    }

    func testTimebaseFrameArithmeticHandlesOverflowAndSaturates() throws {
        let veryHighFrameRate = try AVIRATimebase(num: Int.max, den: 1)
        XCTAssertEqual(veryHighFrameRate.frameStartMicroseconds(Int64.max), 1_000_000)

        let oneFramePerSecond = try AVIRATimebase(num: 1, den: 1)
        XCTAssertEqual(oneFramePerSecond.frameStartMicroseconds(Int64.max), Int64.max)
    }
}
