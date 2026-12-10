import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAMediaFileStoreTests: XCTestCase {
    func testImportCopiesSourceIntoDurableManagedStorage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: source)
        }
        let payload = Data([0xFF, 0xD8, 0xFF, 0xD9])
        try payload.write(to: source)
        let store = try AVIRAMediaFileStore(rootURL: root)
        let imported = try await store.importFile(
            from: source,
            kind: .photo,
            preferredName: "Camera image.jpg",
            identifier: "asset_001"
        )
        XCTAssertEqual(imported.id, "asset_001")
        XCTAssertEqual(imported.name, "Camera image.jpg")
        XCTAssertEqual(imported.kind, .photo)
        XCTAssertEqual(imported.sizeBytes, Int64(payload.count))
        XCTAssertTrue(imported.url.path.hasPrefix(root.path))
        XCTAssertEqual(try Data(contentsOf: imported.url), payload)
    }

    func testImportRejectsUnsafeIdentifiersAndEmptyFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: source)
        }
        try Data().write(to: source)
        let store = try AVIRAMediaFileStore(rootURL: root)
        do {
            _ = try await store.importFile(from: source, kind: .other, identifier: "../escape")
            XCTFail("Unsafe media identifiers must be rejected.")
        } catch {
            XCTAssertEqual(error as? AVIRAMediaFileStoreError, .invalidIdentifier)
        }
        do {
            _ = try await store.importFile(from: source, kind: .other, identifier: "empty")
            XCTFail("Empty media files must be rejected.")
        } catch {
            XCTAssertEqual(error as? AVIRAMediaFileStoreError, .emptyFile)
        }
    }

    func testInspectAndDeleteAreScopedToManagedAsset() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: source)
        }
        try Data([1, 2, 3, 4]).write(to: source)
        let store = try AVIRAMediaFileStore(rootURL: root)
        _ = try await store.importFile(from: source, kind: .video, identifier: "video_1")
        let inspected = try await store.inspect(identifier: "video_1", kind: .video, fileExtension: "mp4")
        XCTAssertEqual(inspected.sizeBytes, 4)
        try await store.delete(identifier: "video_1", kind: .video, fileExtension: "mp4")
        do {
            _ = try await store.inspect(identifier: "video_1", kind: .video, fileExtension: "mp4")
            XCTFail("Deleted media must not remain inspectable.")
        } catch {
            XCTAssertEqual(error as? AVIRAMediaFileStoreError, .fileNotFound)
        }
    }


    func testListReturnsManagedMediaAndInfersKinds() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: photo)
            try? FileManager.default.removeItem(at: audio)
        }
        try Data([1, 2, 3]).write(to: photo)
        try Data([4, 5, 6, 7]).write(to: audio)
        let store = try AVIRAMediaFileStore(rootURL: root)
        _ = try await store.importFile(from: photo, kind: .photo, identifier: "photo_asset")
        _ = try await store.importFile(from: audio, kind: .audio, identifier: "audio_asset")
        let files = try await store.list()
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(Set(files.map(\.kind)), Set([.photo, .audio]))
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
        XCTAssertTrue(files.allSatisfy {
            $0.url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(resolvedRoot + "/")
        })
    }

    func testExportWritesAtomicallyAndRejectsEmptyPayload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try AVIRAMediaFileStore(rootURL: root)
        let payload = Data("AVIRA export".utf8)
        let result = try await store.writeExport(data: payload, fileName: "render.mov", kind: .video)
        XCTAssertEqual(result.name, "render.mov")
        XCTAssertEqual(try Data(contentsOf: result.url), payload)
        do {
            _ = try await store.writeExport(data: Data(), fileName: "empty.mov")
            XCTFail("Empty export data must be rejected.")
        } catch {
            XCTAssertEqual(error as? AVIRAMediaFileStoreError, .emptyFile)
        }
    }
}
