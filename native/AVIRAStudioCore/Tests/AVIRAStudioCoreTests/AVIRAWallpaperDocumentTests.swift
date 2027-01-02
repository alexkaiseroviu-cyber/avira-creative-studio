import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAWallpaperDocumentTests: XCTestCase {

    // MARK: - Device

    func testDevicePanelSizes() {
        let iphone = AVIRAWallpaperDevice.iphone
        XCTAssertEqual(iphone.label, "iPhone")
        XCTAssertEqual(iphone.ratioLabel, "9:19.5")
        XCTAssertEqual(iphone.previewSize.width, 390)
        XCTAssertEqual(iphone.previewSize.height, 844)
        XCTAssertEqual(iphone.pixelSize.width, 1320)
        XCTAssertEqual(iphone.pixelSize.height, 2868)

        let tablet = AVIRAWallpaperDevice.tablet
        XCTAssertEqual(tablet.label, "Tablet")
        XCTAssertEqual(tablet.ratioLabel, "3:4")
        XCTAssertEqual(tablet.previewSize.width, 768)
        XCTAssertEqual(tablet.previewSize.height, 1024)
        XCTAssertEqual(tablet.pixelSize.width, 2048)
        XCTAssertEqual(tablet.pixelSize.height, 2732)
    }

    // MARK: - Document creation

    func testCreateDefaultDocument() {
        let doc = AVIRAWallpaperDocument()
        XCTAssertEqual(doc.device, .iphone)
        XCTAssertTrue(doc.showSafeZones)
        XCTAssertFalse(doc.parallaxEnabled)
        XCTAssertFalse(doc.liveWallpaperEnabled)
        XCTAssertEqual(doc.layers, 1)
        XCTAssertNil(doc.sourceUri)
        XCTAssertEqual(doc.revision, 0)
    }

    // MARK: - Mutations

    func testSetDeviceBumpsRevision() {
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        XCTAssertEqual(doc.device, .tablet)
        XCTAssertEqual(doc.revision, 1)
        // Setting the same device is a no-op.
        doc.setDevice(.tablet)
        XCTAssertEqual(doc.revision, 1)
    }

    func testToggleSafeZones() {
        var doc = AVIRAWallpaperDocument()
        doc.toggleSafeZones()
        XCTAssertFalse(doc.showSafeZones)
        XCTAssertEqual(doc.revision, 1)
        doc.toggleSafeZones()
        XCTAssertTrue(doc.showSafeZones)
        XCTAssertEqual(doc.revision, 2)
    }

    func testToggleParallax() {
        var doc = AVIRAWallpaperDocument()
        doc.toggleParallax()
        XCTAssertTrue(doc.parallaxEnabled)
        XCTAssertEqual(doc.revision, 1)
    }

    func testSelectSource() {
        var doc = AVIRAWallpaperDocument()
        doc.selectSource("file:///tmp/wallpaper.jpg")
        XCTAssertEqual(doc.sourceUri, "file:///tmp/wallpaper.jpg")
        XCTAssertEqual(doc.revision, 1)
    }

    // MARK: - Export size

    func testExportSizeDefault() {
        let doc = AVIRAWallpaperDocument()
        let size = aviraWallpaperExportSize(for: doc)
        XCTAssertEqual(size.width, 1320)
        XCTAssertEqual(size.height, 2868)
        XCTAssertFalse(size.overscanned)
    }

    func testExportSizeWithParallax() {
        var doc = AVIRAWallpaperDocument()
        doc.parallaxEnabled = true
        let size = aviraWallpaperExportSize(for: doc)
        XCTAssertEqual(size.width, Int(round(1320.0 * 1.1))) // 1452
        XCTAssertEqual(size.height, 2868)
        XCTAssertTrue(size.overscanned)
    }

    func testExportSizeTablet() {
        var doc = AVIRAWallpaperDocument()
        doc.device = .tablet
        let size = aviraWallpaperExportSize(for: doc)
        XCTAssertEqual(size.width, 2048)
        XCTAssertEqual(size.height, 2732)
    }

    // MARK: - Render plan

    func testRenderPlanRequiresSource() {
        let doc = AVIRAWallpaperDocument()
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 1320, sourceHeight: 2868)
        XCTAssertNil(plan)
    }

    func testRenderPlanExactMatch() {
        var doc = AVIRAWallpaperDocument()
        doc.sourceUri = "file:///tmp/wallpaper.jpg"
        // Source is exactly the iPhone panel size → no crop, no scale.
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 1320, sourceHeight: 2868)
        XCTAssertNotNil(plan)
        XCTAssertEqual(plan!.cropWidth, 1320)
        XCTAssertEqual(plan!.cropHeight, 2868)
        XCTAssertEqual(plan!.outputWidth, 1320)
        XCTAssertEqual(plan!.outputHeight, 2868)
        XCTAssertEqual(plan!.targetWidth, 1320)
        XCTAssertEqual(plan!.targetHeight, 2868)
        XCTAssertFalse(plan!.belowPanelResolution)
    }

    func testRenderPlanCroppedToAspect() {
        var doc = AVIRAWallpaperDocument()
        doc.sourceUri = "file:///tmp/wallpaper.jpg"
        // Source is 4:3 landscape; iPhone panel is 9:19.5 portrait.
        // The crop must fit the panel aspect inside the source. The source is
        // large enough that the aspect-fitting crop covers the panel exactly
        // (1320×2868), so no upscaling — and no below-panel output — occurs.
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 3824, sourceHeight: 2868)
        XCTAssertNotNil(plan)
        let panelAspect = 1320.0 / 2868.0
        let cropAspect = Double(plan!.cropWidth) / Double(plan!.cropHeight)
        XCTAssertEqual(cropAspect, panelAspect, accuracy: 0.01)
        XCTAssertFalse(plan!.belowPanelResolution)
    }

    func testRenderPlanBelowPanelResolution() {
        var doc = AVIRAWallpaperDocument()
        doc.sourceUri = "file:///tmp/wallpaper.jpg"
        // Source is smaller than the panel → output stays at source resolution.
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 600, sourceHeight: 800)
        XCTAssertNotNil(plan)
        XCTAssertTrue(plan!.belowPanelResolution)
        XCTAssertLessThan(plan!.outputWidth, plan!.targetWidth)
    }

    func testRenderPlanParallaxOverscan() {
        var doc = AVIRAWallpaperDocument()
        doc.sourceUri = "file:///tmp/wallpaper.jpg"
        doc.parallaxEnabled = true
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 2000, sourceHeight: 3000)
        XCTAssertNotNil(plan)
        // With parallax, target width is 1452 (1320 * 1.1).
        XCTAssertEqual(plan!.targetWidth, 1452)
        XCTAssertEqual(plan!.targetHeight, 2868)
    }

    func testRenderPlanTablet() {
        var doc = AVIRAWallpaperDocument()
        doc.sourceUri = "file:///tmp/wallpaper.jpg"
        doc.device = .tablet
        let plan = aviraPlanWallpaperRender(document: doc, sourceWidth: 2048, sourceHeight: 2732)
        XCTAssertNotNil(plan)
        XCTAssertEqual(plan!.targetWidth, 2048)
        XCTAssertEqual(plan!.targetHeight, 2732)
        XCTAssertFalse(plan!.belowPanelResolution)
    }

    // MARK: - Codable

    func testDocumentCodableRoundTrip() throws {
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        doc.toggleParallax()
        doc.toggleSafeZones()
        doc.selectSource("file:///tmp/test.jpg")

        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(AVIRAWallpaperDocument.self, from: data)
        XCTAssertEqual(decoded, doc)
    }

    func testDeviceCodableRoundTrip() throws {
        for device in AVIRAWallpaperDevice.allCases {
            let data = try JSONEncoder().encode(device)
            let decoded = try JSONDecoder().decode(AVIRAWallpaperDevice.self, from: data)
            XCTAssertEqual(decoded, device)
        }
    }

    // MARK: - History (Undo/Redo)

    func testHistoryRecordAndUndo() {
        var history = AVIRAWallpaperHistory(maxDepth: 10)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet) // revision 1

        history.record(previous: doc)
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)

        doc.toggleParallax() // revision 2
        let undone = history.undo(current: doc)
        XCTAssertNotNil(undone)
        XCTAssertEqual(undone?.device, .tablet)
        XCTAssertFalse(undone?.parallaxEnabled ?? true)
        XCTAssertTrue(history.canRedo)
        XCTAssertFalse(history.canUndo)
    }

    func testHistoryRedo() {
        var history = AVIRAWallpaperHistory(maxDepth: 10)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet) // revision 1

        history.record(previous: doc)
        doc.toggleParallax() // revision 2
        let undone = history.undo(current: doc)!
        XCTAssertFalse(undone.parallaxEnabled)

        let redone = history.redo(current: undone)
        XCTAssertNotNil(redone)
        XCTAssertTrue(redone?.parallaxEnabled ?? false)
        XCTAssertFalse(history.canRedo)
    }

    func testHistoryMaxDepth() {
        var history = AVIRAWallpaperHistory(maxDepth: 3)
        var doc = AVIRAWallpaperDocument()

        for i in 0..<5 {
            let prev = doc
            doc.revision = i + 1
            history.record(previous: prev)
        }
        XCTAssertEqual(history.past.count, 3)
        XCTAssertEqual(history.past.last?.revision, 4)
    }

    func testHistoryClear() {
        var history = AVIRAWallpaperHistory()
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        history.record(previous: doc)
        XCTAssertTrue(history.canUndo)
        history.clear()
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }

    func testHistoryUndoRedoMultipleSteps() {
        var history = AVIRAWallpaperHistory(maxDepth: 10)
        var doc = AVIRAWallpaperDocument()

        // Step 1: setDevice(.tablet)
        history.record(previous: doc)
        doc.setDevice(.tablet)
        // Step 2: toggleParallax (parallax true)
        history.record(previous: doc)
        doc.toggleParallax()
        // Step 3: toggleSafeZones (safe false)
        history.record(previous: doc)
        doc.toggleSafeZones()

        // Undo 3 times
        var undone = history.undo(current: doc)!
        XCTAssertEqual(undone.device, .tablet)
        XCTAssertTrue(undone.parallaxEnabled)
        XCTAssertTrue(undone.showSafeZones)

        undone = history.undo(current: undone)!
        XCTAssertEqual(undone.device, .tablet)
        XCTAssertFalse(undone.parallaxEnabled)
        XCTAssertTrue(undone.showSafeZones)

        undone = history.undo(current: undone)!
        XCTAssertEqual(undone.device, .iphone)
        XCTAssertFalse(undone.parallaxEnabled)
        XCTAssertTrue(undone.showSafeZones)

        XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo)

        // Redo 3 times
        var redone = history.redo(current: undone)!
        XCTAssertEqual(redone.device, .tablet)
        XCTAssertFalse(redone.parallaxEnabled)
        XCTAssertTrue(redone.showSafeZones)

        redone = history.redo(current: redone)!
        XCTAssertEqual(redone.device, .tablet)
        XCTAssertTrue(redone.parallaxEnabled)
        XCTAssertTrue(redone.showSafeZones)

        redone = history.redo(current: redone)!
        XCTAssertEqual(redone.device, .tablet)
        XCTAssertTrue(redone.parallaxEnabled)
        XCTAssertFalse(redone.showSafeZones)

        XCTAssertFalse(history.canRedo)
    }

    func testNewRecordAfterUndoClearsRedo() {
        var history = AVIRAWallpaperHistory()
        var doc = AVIRAWallpaperDocument()
        history.record(previous: doc)
        doc.setDevice(.tablet)
        history.record(previous: doc)
        doc.toggleParallax()

        let _ = history.undo(current: doc)
        XCTAssertTrue(history.canRedo)

        doc = AVIRAWallpaperDocument() // new branch
        doc.toggleSafeZones()
        history.record(previous: doc)
        XCTAssertFalse(history.canRedo)
    }

    // MARK: - Session Store

    func testSessionStoreSaveAndLoadDocument() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        doc.toggleParallax()
        doc.selectSource("file:///tmp/source.jpg")

        try store.save(document: doc)
        let loaded = store.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.document, doc)
        XCTAssertNil(loaded?.sourceData)
    }

    func testSessionStoreSaveAndLoadWithSourceData() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        let sourceData = "fake image data".data(using: .utf8)!

        try store.save(document: doc, sourceData: sourceData)
        let loaded = store.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.document, doc)
        XCTAssertEqual(loaded?.sourceData, sourceData)
    }

    func testSessionStoreSaveDocumentOnly() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)

        try store.saveDocument(doc)
        let loaded = store.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.document, doc)
    }

    func testSessionStoreLoadMissingReturnsNil() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        let loaded = store.load()
        XCTAssertNil(loaded)
    }

    func testSessionStoreClear() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)
        let sourceData = "fake image data".data(using: .utf8)!

        try store.save(document: doc, sourceData: sourceData)
        XCTAssertNotNil(store.load())

        store.clear()
        XCTAssertNil(store.load())
    }

    func testSessionStoreAtomicWrites() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wallpaper-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = AVIRAWallpaperSessionStore(directoryURL: tempDir)
        var doc = AVIRAWallpaperDocument()
        doc.setDevice(.tablet)

        try store.save(document: doc)
        let docURL = tempDir.appendingPathComponent("wallpaper-document.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: docURL.path))

        let data = try Data(contentsOf: docURL)
        let decoded = try JSONDecoder().decode(AVIRAWallpaperDocument.self, from: data)
        XCTAssertEqual(decoded, doc)
    }
}