import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAPhotoDocumentTests: XCTestCase {

    // MARK: - Document creation

    func testCreateDefaultDocument() {
        let doc = AVIRAPhotoDocument()
        XCTAssertEqual(doc.title, "Untitled photo")
        XCTAssertNil(doc.sourceUri)
        XCTAssertEqual(doc.adjustments, .default)
        XCTAssertEqual(doc.crop, .default)
        XCTAssertEqual(doc.activePreset, .original)
        XCTAssertEqual(doc.revision, 0)
    }

    func testCreateDocumentTrimsEmptyTitle() {
        let doc = AVIRAPhotoDocument(title: "   ")
        XCTAssertEqual(doc.title, "Untitled photo")
    }

    // MARK: - Adjustments

    func testAdjustmentClamping() {
        var adjustments = AVIRAPhotoAdjustments()
        adjustments.set(.exposure, to: 250)
        XCTAssertEqual(adjustments.exposure, 100)
        adjustments.set(.exposure, to: -250)
        XCTAssertEqual(adjustments.exposure, -100)
        adjustments.set(.exposure, to: 42)
        XCTAssertEqual(adjustments.exposure, 42)
    }

    func testAdjustmentSubscript() {
        var adjustments = AVIRAPhotoAdjustments()
        adjustments[.saturation] = 50
        XCTAssertEqual(adjustments.saturation, 50)
        XCTAssertEqual(adjustments[.saturation], 50)
    }

    func testIdentityAdjustment() {
        XCTAssertTrue(AVIRAPhotoAdjustments().isIdentity)
        XCTAssertFalse(AVIRAPhotoAdjustments(exposure: 1).isIdentity)
    }

    // MARK: - Presets

    func testPresetAdjustments() {
        XCTAssertEqual(AVIRAPhotoPreset.original.adjustments, .default)
        XCTAssertEqual(AVIRAPhotoPreset.cinema.adjustments.exposure, -4)
        XCTAssertEqual(AVIRAPhotoPreset.cinema.adjustments.contrast, 18)
        XCTAssertEqual(AVIRAPhotoPreset.mono.adjustments.saturation, -100)
        XCTAssertEqual(AVIRAPhotoPreset.warm.adjustments.warmth, 28)
    }

    func testApplyPresetChangesDocument() {
        var doc = AVIRAPhotoDocument()
        doc.applyPreset(.cinema)
        XCTAssertEqual(doc.activePreset, .cinema)
        XCTAssertEqual(doc.adjustments.exposure, -4)
        XCTAssertEqual(doc.revision, 1)
    }

    func testManualAdjustmentResetsPresetToOriginal() {
        var doc = AVIRAPhotoDocument()
        doc.applyPreset(.warm)
        doc.setAdjustment(.exposure, to: 10)
        XCTAssertEqual(doc.activePreset, .original)
    }

    // MARK: - Crop

    func testRotationNormalization() {
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(0), 0)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(90), 90)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(180), 180)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(270), 270)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(360), 0)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(450), 90)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(-90), 270)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(-450), 270)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(45), 0)
        XCTAssertEqual(AVIRAPhotoCrop.normalizeRotation(135), 90)
    }

    func testRotateClockwise() {
        var crop = AVIRAPhotoCrop()
        crop.rotateClockwise()
        XCTAssertEqual(crop.rotation, 90)
        crop.rotateClockwise()
        XCTAssertEqual(crop.rotation, 180)
        crop.rotateClockwise()
        crop.rotateClockwise()
        XCTAssertEqual(crop.rotation, 0)
    }

    func testRotateCounterClockwise() {
        var crop = AVIRAPhotoCrop()
        crop.rotateCounterClockwise()
        XCTAssertEqual(crop.rotation, 270)
    }

    func testZoomClamping() {
        var crop = AVIRAPhotoCrop()
        crop.setZoom(5.0)
        XCTAssertEqual(crop.zoom, 2.5)
        crop.setZoom(0.1)
        XCTAssertEqual(crop.zoom, 1.0)
        crop.setZoom(1.8)
        XCTAssertEqual(crop.zoom, 1.8)
    }

    func testCropPresetAspectRatios() {
        XCTAssertNil(AVIRAPhotoCropPreset.free.aspectRatio)
        XCTAssertNil(AVIRAPhotoCropPreset.original.aspectRatio)
        XCTAssertEqual(AVIRAPhotoCropPreset.square.aspectRatio, 1.0)
        XCTAssertEqual(AVIRAPhotoCropPreset.portrait.aspectRatio, 4.0 / 5.0)
        XCTAssertEqual(AVIRAPhotoCropPreset.landscape.aspectRatio, 16.0 / 9.0)
    }

    // MARK: - Document mutations

    func testSelectSourceBumpsRevision() {
        var doc = AVIRAPhotoDocument()
        doc.selectSource("file:///tmp/photo.jpg")
        XCTAssertEqual(doc.sourceUri, "file:///tmp/photo.jpg")
        XCTAssertEqual(doc.revision, 1)
    }

    func testResetRestoresDefaults() {
        var doc = AVIRAPhotoDocument()
        doc.applyPreset(.cinema)
        doc.setCropPreset(.square)
        doc.rotateCrop(direction: .clockwise)
        doc.reset()
        XCTAssertEqual(doc.adjustments, .default)
        XCTAssertEqual(doc.crop, .default)
        XCTAssertEqual(doc.activePreset, .original)
    }

    // MARK: - Render parameter mapping

    func testRenderParamsFromIdentity() {
        let params = AVIRAPhotoRenderParams.from(adjustments: .default)
        XCTAssertTrue(params.isIdentity)
        XCTAssertEqual(params.exposureEv, 0)
        XCTAssertEqual(params.brightness, 0)
        XCTAssertEqual(params.contrast, 1)
        XCTAssertEqual(params.saturation, 1)
        XCTAssertEqual(params.temperatureDelta, 0)
    }

    func testRenderParamsMapping() {
        let adjustments = AVIRAPhotoAdjustments(exposure: 100, brightness: 50, contrast: 100, saturation: -100, warmth: 50)
        let params = AVIRAPhotoRenderParams.from(adjustments: adjustments)
        XCTAssertEqual(params.exposureEv, 1.5)       // (100/100)*1.5
        XCTAssertEqual(params.brightness, 0.2)       // (50/100)*0.4
        XCTAssertEqual(params.contrast, 1.5)         // 1 + (100/100)*0.5
        XCTAssertEqual(params.saturation, 0.0)       // max(0, 1 + (-100/100))
        XCTAssertEqual(params.temperatureDelta, 1000) // 50 * 20
        XCTAssertFalse(params.isIdentity)
    }

    func testRenderParamsSaturationClamped() {
        let adjustments = AVIRAPhotoAdjustments(saturation: 200)
        let params = AVIRAPhotoRenderParams.from(adjustments: adjustments)
        XCTAssertEqual(params.saturation, 2.0) // clamped to max 2
    }

    // MARK: - Crop geometry

    func testRotatedDimensions() {
        let d0 = aviraRotatedDimensions(width: 100, height: 200, rotationDeg: 0)
        XCTAssertEqual(d0.width, 100)
        XCTAssertEqual(d0.height, 200)
        let d90 = aviraRotatedDimensions(width: 100, height: 200, rotationDeg: 90)
        XCTAssertEqual(d90.width, 200)
        XCTAssertEqual(d90.height, 100)
        let d180 = aviraRotatedDimensions(width: 100, height: 200, rotationDeg: 180)
        XCTAssertEqual(d180.width, 100)
        XCTAssertEqual(d180.height, 200)
        let d270 = aviraRotatedDimensions(width: 100, height: 200, rotationDeg: 270)
        XCTAssertEqual(d270.width, 200)
        XCTAssertEqual(d270.height, 100)
    }

    func testSquareCropGeometry() {
        // 400x300 source, square preset → 300x300 centered crop
        let crop = AVIRAPhotoCrop(preset: .square)
        let geometry = aviraComputePhotoCrop(sourceWidth: 400, sourceHeight: 300, crop: crop)
        XCTAssertEqual(geometry.width, 300)
        XCTAssertEqual(geometry.height, 300)
        XCTAssertEqual(geometry.x, 50)
        XCTAssertEqual(geometry.y, 0)
    }

    func testPortraitCropGeometry() {
        // 400x300 source, portrait 4:5 → fit height: 300 * 4/5 = 240 wide
        let crop = AVIRAPhotoCrop(preset: .portrait)
        let geometry = aviraComputePhotoCrop(sourceWidth: 400, sourceHeight: 300, crop: crop)
        XCTAssertEqual(geometry.height, 300)
        XCTAssertEqual(geometry.width, 240)
        XCTAssertEqual(geometry.x, 80)
        XCTAssertEqual(geometry.y, 0)
    }

    func testLandscapeCropGeometry() {
        // 400x300 source, landscape 16:9 → fit width: 400 * 9/16 = 225 high
        let crop = AVIRAPhotoCrop(preset: .landscape)
        let geometry = aviraComputePhotoCrop(sourceWidth: 400, sourceHeight: 300, crop: crop)
        XCTAssertEqual(geometry.width, 400)
        XCTAssertEqual(geometry.height, 225)
        XCTAssertEqual(geometry.x, 0)
        XCTAssertEqual(geometry.y, 37) // (300-225)/2 = 37 (integer division)
    }

    func testZoomShrinksCrop() {
        let crop = AVIRAPhotoCrop(preset: .square, zoom: 2.0)
        let geometry = aviraComputePhotoCrop(sourceWidth: 400, sourceHeight: 300, crop: crop)
        // Square fit = 300x300, zoom 2 → 150x150
        XCTAssertEqual(geometry.width, 150)
        XCTAssertEqual(geometry.height, 150)
    }

    func testRotatedCropGeometry() {
        // 400x300 source rotated 90° → frame is 300x400
        // Square preset on rotated frame → 300x300
        let crop = AVIRAPhotoCrop(preset: .square, rotation: 90)
        let geometry = aviraComputePhotoCrop(sourceWidth: 400, sourceHeight: 300, crop: crop)
        XCTAssertEqual(geometry.width, 300)
        XCTAssertEqual(geometry.height, 300)
    }

    // MARK: - Codable

    func testDocumentCodableRoundTrip() throws {
        var doc = AVIRAPhotoDocument(title: "Test photo")
        doc.selectSource("file:///tmp/test.jpg")
        doc.applyPreset(.warm)
        doc.setCropPreset(.portrait)
        doc.rotateCrop(direction: .clockwise)

        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(AVIRAPhotoDocument.self, from: data)
        XCTAssertEqual(decoded, doc)
    }

    func testAdjustmentsCodableRoundTrip() throws {
        let adjustments = AVIRAPhotoAdjustments(exposure: 10, brightness: -20, contrast: 30, saturation: -40, warmth: 50)
        let data = try JSONEncoder().encode(adjustments)
        let decoded = try JSONDecoder().decode(AVIRAPhotoAdjustments.self, from: data)
        XCTAssertEqual(decoded, adjustments)
    }

    func testCropCodableRoundTrip() throws {
        let crop = AVIRAPhotoCrop(preset: .landscape, rotation: 270, zoom: 1.5)
        let data = try JSONEncoder().encode(crop)
        let decoded = try JSONDecoder().decode(AVIRAPhotoCrop.self, from: data)
        XCTAssertEqual(decoded, crop)
    }
}
