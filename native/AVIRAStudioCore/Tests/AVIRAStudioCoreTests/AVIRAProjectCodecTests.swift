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
}
