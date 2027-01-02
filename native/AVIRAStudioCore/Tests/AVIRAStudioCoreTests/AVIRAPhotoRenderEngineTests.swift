import XCTest
@testable import AVIRAStudioCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class AVIRAPhotoRenderEngineTests: XCTestCase {

    // MARK: - Helpers

    #if canImport(CoreImage)
    private func makeTestImage(width: Int = 200, height: Int = 120) -> PhotoImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!

        // Four distinct colored quadrants so crop, rotation, and color adjustments
        // produce unmistakable pixel-level changes.
        ctx.setFillColor(red: 0.85, green: 0.20, blue: 0.25, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))

        ctx.setFillColor(red: 0.20, green: 0.75, blue: 0.35, alpha: 1.0)
        ctx.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height / 2))

        ctx.setFillColor(red: 0.20, green: 0.40, blue: 0.85, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: height / 2, width: width / 2, height: height / 2))

        ctx.setFillColor(red: 0.90, green: 0.75, blue: 0.20, alpha: 1.0)
        ctx.fill(CGRect(x: width / 2, y: height / 2, width: width / 2, height: height / 2))

        let cgImage = ctx.makeImage()!
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        #elseif canImport(AppKit)
        return NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        #endif
    }

    private func averageRGB(of image: PhotoImage) -> (r: Double, g: Double, b: Double) {
        let cgImage: CGImage
        #if canImport(UIKit)
        cgImage = image.cgImage!
        #elseif canImport(AppKit)
        var rect = CGRect(origin: .zero, size: image.size)
        cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        #endif

        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var rSum = 0.0, gSum = 0.0, bSum = 0.0
        let pixelCount = Double(width * height)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            rSum += Double(bytes[i])
            gSum += Double(bytes[i + 1])
            bSum += Double(bytes[i + 2])
        }
        return (rSum / pixelCount, gSum / pixelCount, bSum / pixelCount)
    }

    // MARK: - Core Image rendering & pixel verification

    func testAdjustmentsActuallyModifyRenderedPixels() throws {
        let source = makeTestImage(width: 160, height: 120)
        let baseAvg = averageRGB(of: source)

        var doc = AVIRAPhotoDocument()
        doc.setAdjustment(.exposure, to: 55)
        doc.setAdjustment(.contrast, to: 30)
        doc.setAdjustment(.saturation, to: -100) // full desaturation

        let rendered = try AVIRAPhotoRenderEngine.render(document: doc, source: source)
        let editedAvg = averageRGB(of: rendered)

        // Brightened via +55 exposure
        let baseLuma = (baseAvg.r + baseAvg.g + baseAvg.b) / 3.0
        let editedLuma = (editedAvg.r + editedAvg.g + editedAvg.b) / 3.0
        XCTAssertGreaterThan(editedLuma, baseLuma + 20.0, "Positive exposure must brighten pixels")

        // Desaturated via -100 saturation -> R, G, B channels should converge
        XCTAssertLessThan(abs(editedAvg.r - editedAvg.g), 3.0, "Full desaturation should equalize R and G")
        XCTAssertLessThan(abs(editedAvg.g - editedAvg.b), 3.0, "Full desaturation should equalize G and B")
    }

    func testRotationAndCropProduceExpectedOutputDimensions() throws {
        let source = makeTestImage(width: 240, height: 160)

        var rotatedDoc = AVIRAPhotoDocument()
        rotatedDoc.rotateCrop(direction: .clockwise)
        let rotated = try AVIRAPhotoRenderEngine.render(document: rotatedDoc, source: source)
        let rotatedDims = try XCTUnwrap(AVIRAPhotoRenderEngine.pixelDimensions(of: rotated))
        XCTAssertEqual(rotatedDims.width, 160)
        XCTAssertEqual(rotatedDims.height, 240)

        var squareDoc = AVIRAPhotoDocument()
        squareDoc.setCropPreset(.square)
        let squared = try AVIRAPhotoRenderEngine.render(document: squareDoc, source: source)
        let squareDims = try XCTUnwrap(AVIRAPhotoRenderEngine.pixelDimensions(of: squared))
        XCTAssertEqual(squareDims.width, 160)
        XCTAssertEqual(squareDims.height, 160)
    }

    func testPreviewDownscalingPreservesFullResExport() throws {
        let source = makeTestImage(width: 1000, height: 600)
        let preview = AVIRAPhotoRenderEngine.makePreviewImage(from: source, maxDimension: 250)
        let previewDims = try XCTUnwrap(AVIRAPhotoRenderEngine.pixelDimensions(of: preview))
        XCTAssertEqual(previewDims.width, 250)
        XCTAssertEqual(previewDims.height, 150)

        var doc = AVIRAPhotoDocument()
        doc.setCropPreset(.square)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-test-export-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let verification = try AVIRAPhotoRenderEngine.exportImage(
            document: doc,
            source: source,
            format: .jpeg(quality: 0.9),
            to: tempURL
        )
        XCTAssertEqual(verification.pixelWidth, 600)
        XCTAssertEqual(verification.pixelHeight, 600)
        XCTAssertGreaterThan(verification.byteCount, 500)
    }

    func testPNGExportAndCorruptFileVerificationFailure() throws {
        let source = makeTestImage(width: 180, height: 120)
        var doc = AVIRAPhotoDocument()
        doc.applyPreset(.warm)
        doc.setCropPreset(.portrait)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-test-export-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let verification = try AVIRAPhotoRenderEngine.exportImage(
            document: doc,
            source: source,
            format: .png,
            to: tempURL
        )
        XCTAssertEqual(verification.pixelWidth, 96)
        XCTAssertEqual(verification.pixelHeight, 120)
        XCTAssertGreaterThan(verification.byteCount, 100)

        // Corrupt file must fail independent verification
        let corruptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-corrupt-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: corruptURL) }
        try Data("not-an-image".utf8).write(to: corruptURL)

        XCTAssertThrowsError(try AVIRAPhotoRenderEngine.verifyExportedImage(at: corruptURL))
    }
    #endif

    // MARK: - Undo / Redo history

    func testEditHistoryUndoRedoAndBranchDiscard() {
        var doc = AVIRAPhotoDocument()
        var history = AVIRAPhotoEditHistory(maxDepth: 5)

        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)

        // Edit 1: Exposure +25
        history.record(doc.editSnapshot)
        doc.setAdjustment(.exposure, to: 25)

        // Edit 2: Rotate 90°
        history.record(doc.editSnapshot)
        doc.rotateCrop(direction: .clockwise)

        XCTAssertEqual(history.undoCount, 2)
        XCTAssertFalse(history.canRedo)

        // Undo Edit 2 -> back to exposure +25, rotation 0
        if let prev = history.undo(current: doc.editSnapshot) {
            doc.applySnapshot(prev)
        }
        XCTAssertEqual(doc.crop.rotation, 0)
        XCTAssertEqual(doc.adjustments.exposure, 25)
        XCTAssertTrue(history.canRedo)

        // Redo Edit 2 -> rotation 90 again
        if let next = history.redo(current: doc.editSnapshot) {
            doc.applySnapshot(next)
        }
        XCTAssertEqual(doc.crop.rotation, 90)
        XCTAssertFalse(history.canRedo)

        // Undo twice -> back to identity
        if let prev = history.undo(current: doc.editSnapshot) { doc.applySnapshot(prev) }
        if let prev = history.undo(current: doc.editSnapshot) { doc.applySnapshot(prev) }
        XCTAssertEqual(doc.adjustments.exposure, 0)
        XCTAssertEqual(doc.crop.rotation, 0)
        XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo)

        // New edit after undo must discard redo branch
        history.record(doc.editSnapshot)
        doc.applyPreset(.mono)
        XCTAssertFalse(history.canRedo)
        XCTAssertEqual(doc.activePreset, .mono)
    }

    // MARK: - Session persistence store

    func testPhotoSessionStoreRoundTripAndClear() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-photo-session-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = AVIRAPhotoSessionStore(directoryURL: dir)
        XCTAssertNil(store.loadSession())

        var doc = AVIRAPhotoDocument(title: "Persisted")
        doc.selectSource("file:///tmp/sample.png")
        doc.applyPreset(.cinema)
        doc.setCropPreset(.square)
        doc.rotateCrop(direction: .clockwise)

        let fakeImageBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try store.saveDocument(doc)
        try store.saveSourceImageData(fakeImageBytes)

        let loaded = try XCTUnwrap(store.loadSession())
        XCTAssertEqual(loaded.document, doc)
        XCTAssertEqual(loaded.sourceImageData, fakeImageBytes)

        store.clear()
        XCTAssertNil(store.loadSession())
    }
}
