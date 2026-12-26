import Foundation
import XCTest
@testable import AVIRAStudioCore
#if canImport(CoreImage)
import CoreImage
#endif
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class AVIRALocalizationAndPreferencesTests: XCTestCase {

    private var tempRoot: URL!
    private var defaultsSuiteName: String!
    private var testDefaults: UserDefaults!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-loc-prefs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defaultsSuiteName = "com.avira.tests.prefs.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: defaultsSuiteName)!
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
    }

    override func tearDownWithError() throws {
        testDefaults.removePersistentDomain(forName: defaultsSuiteName)
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func repoRootURL() -> URL {
        // Tests live at <repo>/native/AVIRAStudioCore/Tests/AVIRAStudioCoreTests/<file>.swift
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    // MARK: - Localization Consistency & Completeness

    func testSupportedLanguagesMatchInfoPlistAndProjectKnownRegions() throws {
        let root = repoRootURL()
        let plistURL = root.appendingPathComponent("ios/AVIRA/Info.plist")
        let plistData = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        let plistLangs = try XCTUnwrap(plist["CFBundleLocalizations"] as? [String])
        XCTAssertEqual(Set(plistLangs), Set(AVIRASupportedLocalization.allLanguageCodes))

        let pbxURL = root.appendingPathComponent("ios/AVIRA.xcodeproj/project.pbxproj")
        let pbxText = try String(contentsOf: pbxURL, encoding: .utf8)
        for code in AVIRASupportedLocalization.allLanguageCodes {
            XCTAssertTrue(
                pbxText.contains(code),
                "project.pbxproj should declare localization region \(code)"
            )
        }
    }

    func testStringCatalogCompletenessForEveryLanguage() throws {
        let root = repoRootURL()
        let catalogURL = root.appendingPathComponent("ios/AVIRA/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["sourceLanguage"] as? String, AVIRASupportedLocalization.baseLocalization.rawValue)

        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        XCTAssertGreaterThanOrEqual(strings.count, 100, "String catalog should contain all user-facing strings")

        let expectedLangs = AVIRASupportedLocalization.allLanguageCodes
        for (key, entry) in strings {
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]], "Missing localizations for \(key)")
            for lang in expectedLangs {
                let loc = try XCTUnwrap(locs[lang], "Key '\(key)' missing translation for '\(lang)'")
                if let unit = loc["stringUnit"] as? [String: Any] {
                    let val = (unit["value"] as? String) ?? ""
                    XCTAssertFalse(val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty translation for '\(key)' in '\(lang)'")
                } else if let variations = loc["variations"] as? [String: Any],
                          let plural = variations["plural"] as? [String: [String: Any]],
                          let other = plural["other"]?["stringUnit"] as? [String: Any] {
                    let val = (other["value"] as? String) ?? ""
                    XCTAssertFalse(val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty plural 'other' for '\(key)' in '\(lang)'")
                } else {
                    XCTFail("Key '\(key)' in '\(lang)' has neither stringUnit nor plural variations")
                }
            }
        }

        // Verify pluralized keys specifically exist
        XCTAssertNotNil(strings["%lld layers"])
        XCTAssertNotNil(strings["%lld projects"])
        XCTAssertNotNil(strings["%lld clips"])
        XCTAssertNotNil(strings["%lld strokes"])
    }

    // MARK: - User Preferences Persistence & Reset

    func testPreferencesPersistAndResetWithoutTouchingProjects() throws {
        let store = AVIRAUserPreferencesStore(defaults: testDefaults)
        XCTAssertEqual(store.appearance, .system)
        XCTAssertTrue(store.hapticsEnabled)
        XCTAssertEqual(store.exportFormat, .jpeg)
        XCTAssertEqual(store.exportQuality, 0.92, accuracy: 0.001)
        XCTAssertFalse(store.autoSaveToPhotos)
        XCTAssertTrue(store.reopenLastProjectOnLaunch)

        // Create a real project file on disk to prove resetSettings never touches user projects
        let projectFile = tempRoot.appendingPathComponent("user-project.json")
        try Data("{\"id\":\"keep-me\"}".utf8).write(to: projectFile)

        store.appearance = .dark
        store.hapticsEnabled = false
        store.exportFormat = .png
        store.exportQuality = 0.75
        store.autoSaveToPhotos = true
        store.reopenLastProjectOnLaunch = false
        store.lastOpenedSession = AVIRALastOpenedSession(projectID: "p1", projectTitle: "My Photo", mode: .photo)

        // Re-read via a fresh store instance backed by the same defaults
        let reloaded = AVIRAUserPreferencesStore(defaults: testDefaults)
        XCTAssertEqual(reloaded.appearance, .dark)
        XCTAssertFalse(reloaded.hapticsEnabled)
        XCTAssertEqual(reloaded.exportFormat, .png)
        XCTAssertEqual(reloaded.exportQuality, 0.75, accuracy: 0.001)
        XCTAssertTrue(reloaded.autoSaveToPhotos)
        XCTAssertFalse(reloaded.reopenLastProjectOnLaunch)
        XCTAssertEqual(reloaded.lastOpenedSession?.projectID, "p1")
        XCTAssertEqual(reloaded.resolvedPhotoExportFormat, .png)

        reloaded.resetSettings()
        XCTAssertEqual(reloaded.appearance, .system)
        XCTAssertTrue(reloaded.hapticsEnabled)
        XCTAssertEqual(reloaded.exportFormat, .jpeg)
        XCTAssertEqual(reloaded.exportQuality, 0.92, accuracy: 0.001)
        XCTAssertFalse(reloaded.autoSaveToPhotos)
        XCTAssertTrue(reloaded.reopenLastProjectOnLaunch)

        // User project file must remain untouched
        XCTAssertTrue(FileManager.default.fileExists(atPath: projectFile.path))
    }

    // MARK: - Recent Projects Ordering & Limit

    func testRecentProjectsNewestFirstAndCappedAtTen() {
        var list = AVIRARecentProjectsList()
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        for i in 1...14 {
            list.record(
                id: "proj-\(i)",
                title: "Project \(i)",
                mode: i % 2 == 0 ? .photo : .video,
                openedAt: baseDate.addingTimeInterval(Double(i) * 60)
            )
        }

        XCTAssertEqual(list.items.count, 10)
        XCTAssertEqual(list.items.first?.id, "proj-14")
        XCTAssertEqual(list.items.last?.id, "proj-5")

        // Re-opening an existing project moves it to the top without duplicating
        list.record(
            id: "proj-6",
            title: "Project 6 Updated",
            mode: .photo,
            openedAt: baseDate.addingTimeInterval(2000)
        )
        XCTAssertEqual(list.items.count, 10)
        XCTAssertEqual(list.items.first?.id, "proj-6")
        XCTAssertEqual(list.items.first?.title, "Project 6 Updated")
    }

    // MARK: - Wallpaper & Photo Project Copy Persistence

    func testWallpaperAndPhotoSessionCopyPersistence() throws {
        let wallStore = AVIRAWallpaperSessionStore(directoryURL: tempRoot.appendingPathComponent("wall"))
        let wallDoc = AVIRAWallpaperDocument(id: "wall-copy-1", device: .iPhone15Pro)
        let dummyBytes = Data([0xFF, 0xD8, 0xFF, 0xE0])
        try wallStore.saveProjectCopy(wallDoc, sourceImageData: dummyBytes)
        let loadedWall = try XCTUnwrap(wallStore.loadProjectCopy(id: "wall-copy-1"))
        XCTAssertEqual(loadedWall.document.id, "wall-copy-1")
        XCTAssertEqual(loadedWall.sourceImageData, dummyBytes)

        let photoStore = AVIRAPhotoSessionStore(directoryURL: tempRoot.appendingPathComponent("photo"))
        let photoDoc = AVIRAPhotoDocument(id: "photo-copy-1")
        try photoStore.saveProjectCopy(photoDoc, sourceImageData: dummyBytes)
        let loadedPhoto = try XCTUnwrap(photoStore.loadProjectCopy(id: "photo-copy-1"))
        XCTAssertEqual(loadedPhoto.document.id, "photo-copy-1")
        XCTAssertEqual(loadedPhoto.sourceImageData, dummyBytes)
    }

    // MARK: - Locale-Aware Formatters

    func testLocaleAwareFormatters() {
        let pctUS = AVIRAFormatters.percentage(0.85, locale: Locale(identifier: "en_US"))
        let pctDE = AVIRAFormatters.percentage(0.85, locale: Locale(identifier: "de_DE"))
        XCTAssertTrue(pctUS.contains("85"))
        XCTAssertTrue(pctDE.contains("85"))

        let size = AVIRAFormatters.fileSize(bytes: 2_048_000, locale: Locale(identifier: "en_US"))
        XCTAssertFalse(size.isEmpty)

        let dur = AVIRAFormatters.duration(seconds: 75, locale: Locale(identifier: "en_US"))
        XCTAssertTrue(dur.contains("1:15") || dur.contains("01:15"))
    }

    // MARK: - Brush Strokes Baked Into Exported Image

    #if canImport(CoreImage) && canImport(CoreGraphics)
    func testBrushStrokesAreBakedIntoExportedImagePixels() throws {
        // Create a solid dark-blue 200x200 source image
        let width = 200
        let height = 200
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.1, blue: 0.2, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgSource = try XCTUnwrap(ctx.makeImage())

        #if canImport(UIKit)
        let sourceImage = PhotoImage(cgImage: cgSource, scale: 1.0, orientation: .up)
        #elseif canImport(AppKit)
        let sourceImage = PhotoImage(cgImage: cgSource, size: NSSize(width: width, height: height))
        #endif

        // Draw a bright red horizontal stroke right across the center (y = 0.5)
        var mask = AVIRABrushMaskState()
        let stroke = AVIRABrushStroke(
            points: [
                AVIRABrushPoint(x: 0.2, y: 0.5),
                AVIRABrushPoint(x: 0.5, y: 0.5),
                AVIRABrushPoint(x: 0.8, y: 0.5)
            ],
            settings: AVIRABrushSettings(
                colorHex: "#FF0000",
                size: 36,
                hardness: 1.0,
                opacity: 1.0,
                flow: 1.0,
                feathering: 0.0,
                isEraser: false
            )
        )
        mask.addStroke(stroke)

        let doc = AVIRAPhotoDocument()
        let plainURL = tempRoot.appendingPathComponent("plain.png")
        let brushedURL = tempRoot.appendingPathComponent("brushed.png")

        try AVIRAPhotoRenderEngine.exportImage(document: doc, source: sourceImage, format: .png, brushMask: nil, to: plainURL)
        try AVIRAPhotoRenderEngine.exportImage(document: doc, source: sourceImage, format: .png, brushMask: mask, to: brushedURL)

        let plainCenter = try sampleCenterRGB(at: plainURL)
        let brushedCenter = try sampleCenterRGB(at: brushedURL)

        // Plain image center is dark blue (R < 40), brushed image center must be bright red (R > 200)!
        XCTAssertLessThan(plainCenter.r, 40)
        XCTAssertGreaterThan(brushedCenter.r, 200)
        XCTAssertLessThan(brushedCenter.b, 60)
    }

    func testExportDefaultsRespectFormatAndQuality() throws {
        let store = AVIRAUserPreferencesStore(defaults: testDefaults)
        store.exportFormat = .png
        XCTAssertEqual(store.resolvedPhotoExportFormat, .png)

        store.exportFormat = .jpeg
        store.exportQuality = 0.65
        XCTAssertEqual(store.resolvedPhotoExportFormat, .jpeg(quality: 0.65))
    }

    private func sampleCenterRGB(at url: URL) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let cg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        let w = cg.width
        let h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try XCTUnwrap(CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let idx = ((h / 2) * w + (w / 2)) * 4
        return (pixels[idx], pixels[idx + 1], pixels[idx + 2])
    }
    #endif
}
