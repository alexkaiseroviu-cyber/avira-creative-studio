import XCTest
import UIKit

/// Runtime iOS Simulator UI verification for AVIRA's native SwiftUI app.
///
/// Launches AVIRA.app with NO special shell launch argument to prove that the
/// native SwiftUI shell is the real default entry point (not React Native)
/// and verifies the full Photo Editor import -> edit -> undo/redo -> export -> state persistence loop.
final class AVIRAUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func dismissLaunchIntroIfNeeded(_ app: XCUIApplication) {
        let continueById = app.buttons["launch-intro-continue"]
        if continueById.waitForExistence(timeout: 3) {
            continueById.tap()
            return
        }
        let continueByLabel = app.buttons["Continue"]
        if continueByLabel.waitForExistence(timeout: 1) {
            continueByLabel.tap()
        }
    }

    @MainActor
    private func saveScreenshot(named name: String, to directory: String?) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        if let directory, !directory.isEmpty {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent("\(name).png")
            try? screenshot.pngRepresentation.write(to: url, options: .atomic)
        }
    }

    @MainActor
    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 6) {
        var swipes = 0
        while (!element.exists || !element.isHittable) && swipes < maxSwipes {
            app.swipeUp()
            swipes += 1
        }
    }

    @MainActor
    func testNativeSwiftUIShellLaunchesByDefault() throws {
        let app = XCUIApplication()
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15), "Native Home tab did not appear on default launch")
        XCTAssertTrue(app.tabBars.buttons["Projects"].exists, "Native Projects tab missing")
        XCTAssertTrue(app.tabBars.buttons["Create"].exists, "Native Create tab missing")
        XCTAssertTrue(app.tabBars.buttons["Assets"].exists, "Native Assets tab missing")
        XCTAssertTrue(app.tabBars.buttons["Profile"].exists, "Native Profile tab missing")
    }

    @MainActor
    func testNavigateAllTabsAndOpenPhotoAndWallpaperEditors() throws {
        let app = XCUIApplication()
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))

        // Open Photo Editor from Home and verify its picker controls are present
        let openEditor = app.buttons["Open Editor"].firstMatch
        XCTAssertTrue(openEditor.waitForExistence(timeout: 8), "Open Editor button not found on Home")
        openEditor.tap()

        // If a prior session was persisted, clear it to verify empty state controls
        let clearBtn = app.buttons["photo-editor-clear-source"]
        if clearBtn.waitForExistence(timeout: 2) {
            clearBtn.tap()
        }

        let choosePhoto = app.buttons["photo-editor-choose-photo"]
        let choosePhotoAlt = app.staticTexts["Choose Photo"]
        XCTAssertTrue(
            choosePhoto.waitForExistence(timeout: 8) || choosePhotoAlt.waitForExistence(timeout: 2),
            "Photo editor Choose Photo control did not appear"
        )
        XCTAssertTrue(app.buttons["photo-editor-import-files"].exists, "Photo editor Import from Files control missing")
        app.buttons["photo-editor-close"].tap()

        // Open Wallpaper Studio from Home and verify its controls
        let openStudio = app.buttons["Open Studio"].firstMatch
        XCTAssertTrue(openStudio.waitForExistence(timeout: 8), "Open Studio button not found on Home")
        openStudio.tap()

        let wallImportFiles = app.buttons["wallpaper-editor-import-files"]
        XCTAssertTrue(wallImportFiles.waitForExistence(timeout: 8), "Wallpaper studio did not present")
        app.buttons["wallpaper-editor-close"].tap()

        // Walk remaining tabs to prove none crash on render
        app.tabBars.buttons["Create"].tap()
        XCTAssertTrue(app.navigationBars["Create"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Assets"].tap()
        XCTAssertTrue(app.navigationBars["Assets"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Profile"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCreateNativeVideoProjectAndOpenTimelineEditor() throws {
        let app = XCUIApplication()
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Projects"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Projects"].tap()

        let createButton = app.buttons["Create project"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 8), "Create project button not found")
        createButton.tap()

        let nameField = app.textFields["Project name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "Project name text field not found")
        nameField.tap()
        nameField.typeText("CI Runtime Test")

        let confirmCreate = app.navigationBars.buttons["Create"]
        XCTAssertTrue(confirmCreate.waitForExistence(timeout: 5), "Create confirmation button not found")
        confirmCreate.tap()

        let projectCell = app.staticTexts["CI Runtime Test"].firstMatch
        XCTAssertTrue(projectCell.waitForExistence(timeout: 8), "Created project did not appear in list")
        projectCell.tap()

        let openTimeline = app.buttons["project-overview-open-editor"]
        XCTAssertTrue(openTimeline.waitForExistence(timeout: 8), "Open in editor button not found")
        openTimeline.tap()

        XCTAssertTrue(app.buttons["timeline-editor-import"].waitForExistence(timeout: 10), "Timeline editor Import button not found")
        XCTAssertTrue(app.buttons["timeline-editor-export"].exists, "Timeline editor Export button not found")
        app.buttons["timeline-editor-close"].tap()
    }

    @MainActor
    func testPhotoEditorEndToEndImportEditUndoExportAndStatePersistence() throws {
        let env = ProcessInfo.processInfo.environment
        let fixturePath = env["AVIRA_PHOTO_FIXTURE_PATH"] ?? "/tmp/avira-e2e-artifacts/source-fixture.png"
        let exportDir = env["AVIRA_EXPORT_OUTPUT_DIR"] ?? "/tmp/avira-e2e-artifacts"

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: fixturePath),
            "Seeded photo fixture not present at \(fixturePath)"
        )
        guard FileManager.default.fileExists(atPath: fixturePath) else { return }

        let app = XCUIApplication()
        app.launchArguments += [
            "-AVIRAPhotoFixturePath", fixturePath,
            "-AVIRAExportOutputDir", exportDir
        ]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
        saveScreenshot(named: "01-home", to: exportDir)

        // 1. Open Photo Editor from Home
        let openEditor = app.buttons["Open Editor"].firstMatch
        XCTAssertTrue(openEditor.waitForExistence(timeout: 8))
        openEditor.tap()

        // Ensure clean start if any prior session existed
        let clearBtn = app.buttons["photo-editor-clear-source"]
        if clearBtn.waitForExistence(timeout: 2) {
            clearBtn.tap()
        }

        // 2. Import real fixture asset through the app's import pipeline
        let importFixture = app.buttons["photo-editor-import-fixture"]
        XCTAssertTrue(importFixture.waitForExistence(timeout: 8), "Fixture import button not found")
        importFixture.tap()

        // 3. Verify live preview & initial dimensions (800 × 600)
        let dimsLabel = app.staticTexts["photo-editor-dimensions-label"]
        XCTAssertTrue(dimsLabel.waitForExistence(timeout: 10), "Preview dimensions label did not appear after import")
        XCTAssertTrue(dimsLabel.label.contains("800 × 600"), "Expected 800 × 600 dimensions, got: \(dimsLabel.label)")
        saveScreenshot(named: "02-photo-imported", to: exportDir)

        // 4. Perform real editing operations: Cinema preset + Square crop + Rotate Right
        let cinemaPreset = app.buttons["photo-preset-cinema"]
        scrollUntilHittable(cinemaPreset, in: app)
        XCTAssertTrue(cinemaPreset.waitForExistence(timeout: 5), "Cinema preset not found")
        cinemaPreset.tap()

        let squareCrop = app.buttons["photo-crop-square"]
        scrollUntilHittable(squareCrop, in: app)
        XCTAssertTrue(squareCrop.waitForExistence(timeout: 5), "Square crop button not found")
        squareCrop.tap()

        let rotateRight = app.buttons["photo-rotate-right"]
        scrollUntilHittable(rotateRight, in: app)
        XCTAssertTrue(rotateRight.waitForExistence(timeout: 5), "Rotate Right button not found")
        rotateRight.tap()

        // Scroll back to top to inspect updated preview and dimensions badge
        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(dimsLabel.waitForExistence(timeout: 5))
        XCTAssertTrue(dimsLabel.label.contains("600 × 600"), "Expected 600 × 600 after square crop, got: \(dimsLabel.label)")
        XCTAssertTrue(dimsLabel.label.contains("90°"), "Expected 90° after rotate right, got: \(dimsLabel.label)")
        saveScreenshot(named: "03-photo-edited", to: exportDir)

        // 5. Verify Undo & Redo reverse and reapply the rotation
        let undoBtn = app.buttons["photo-editor-undo"]
        let redoBtn = app.buttons["photo-editor-redo"]
        XCTAssertTrue(undoBtn.exists && undoBtn.isEnabled, "Undo button must be enabled after edits")
        XCTAssertTrue(undoBtn.waitForExistence(timeout: 5), "Undo button disappeared before tap")
        for _ in 0..<10 where !undoBtn.isHittable { app.swipeDown() }
        XCTAssertTrue(undoBtn.isHittable, "Undo button is not hittable after scrolling to top")
        undoBtn.tap()
        XCTAssertFalse(dimsLabel.label.contains("90°"), "Undo should have reverted 90° rotation; label: \(dimsLabel.label)")

        XCTAssertTrue(redoBtn.exists && redoBtn.isEnabled, "Redo button must be enabled after undo")
        XCTAssertTrue(redoBtn.waitForExistence(timeout: 5), "Redo button disappeared before tap")
        for _ in 0..<10 where !redoBtn.isHittable { app.swipeDown() }
        XCTAssertTrue(redoBtn.isHittable, "Redo button is not hittable after scrolling to top")
        redoBtn.tap()
        XCTAssertTrue(dimsLabel.label.contains("90°"), "Redo should have restored 90° rotation; label: \(dimsLabel.label)")

        // 6. Export full-resolution verified JPEG to disk
        let exportBtn = app.buttons["photo-editor-export-file"]
        scrollUntilHittable(exportBtn, in: app, maxSwipes: 8)
        XCTAssertTrue(exportBtn.waitForExistence(timeout: 5), "Export Image button not found")
        exportBtn.tap()

        // Scroll up to check confirmation banner & capture screenshot
        app.swipeDown()
        app.swipeDown()
        let noticeBanner = app.otherElements["photo-editor-notice-banner"]
        let exportedText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Exported 600×600")).firstMatch
        XCTAssertTrue(
            exportedText.waitForExistence(timeout: 15) || noticeBanner.waitForExistence(timeout: 2),
            "Export confirmation banner did not appear"
        )
        saveScreenshot(named: "04-photo-exported", to: exportDir)

        // Independently verify exported JPEG exists on disk and decodes at 600x600
        let exportedFiles = (try? FileManager.default.contentsOfDirectory(atPath: exportDir)) ?? []
        let jpgName = try XCTUnwrap(
            exportedFiles.first(where: { $0.hasPrefix("AVIRA-Photo-") && $0.hasSuffix(".jpg") }),
            "No exported AVIRA-Photo-*.jpg found in \(exportDir)"
        )
        let exportedURL = URL(fileURLWithPath: exportDir, isDirectory: true).appendingPathComponent(jpgName)
        let exportedData = try Data(contentsOf: exportedURL)
        XCTAssertGreaterThan(exportedData.count, 1000, "Exported JPEG unexpectedly small")
        let decodedExport = try XCTUnwrap(UIImage(data: exportedData), "Exported JPEG failed to decode")
        XCTAssertEqual(decodedExport.cgImage?.width, 600)
        XCTAssertEqual(decodedExport.cgImage?.height, 600)

        // 7. Close Photo Editor and reopen to verify editing state persists across dismissal
        app.buttons["photo-editor-close"].tap()
        XCTAssertTrue(openEditor.waitForExistence(timeout: 8))
        openEditor.tap()

        XCTAssertTrue(dimsLabel.waitForExistence(timeout: 8), "Persisted photo session did not restore on reopen")
        XCTAssertTrue(dimsLabel.label.contains("600 × 600"), "Persisted crop lost on reopen: \(dimsLabel.label)")
        XCTAssertTrue(dimsLabel.label.contains("90°"), "Persisted rotation lost on reopen: \(dimsLabel.label)")
        saveScreenshot(named: "05-photo-restored", to: exportDir)

        app.buttons["photo-editor-close"].tap()
    }

    @MainActor
    func testPhase10AssetsMediaJobsVideoTimelineExportAndWallpaper() throws {
        let env = ProcessInfo.processInfo.environment
        let videoFixturePath = env["AVIRA_VIDEO_FIXTURE_PATH"] ?? "/tmp/avira-e2e-artifacts/source-fixture.mov"
        let exportDir = env["AVIRA_EXPORT_OUTPUT_DIR"] ?? "/tmp/avira-e2e-artifacts"

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: videoFixturePath),
            "Seeded video fixture not present at \(videoFixturePath)"
        )
        guard FileManager.default.fileExists(atPath: videoFixturePath) else { return }

        let app = XCUIApplication()
        app.launchArguments += [
            "-avira-seed-video", videoFixturePath,
            "-avira-seed-wallpaper", env["AVIRA_PHOTO_FIXTURE_PATH"] ?? "/tmp/avira-e2e-artifacts/source-fixture.png",
            "-AVIRAExportOutputDir", exportDir
        ]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
        // 1. Navigate to Assets tab and verify Media Jobs section
        app.tabBars.buttons["Assets"].tap()
        let assetsNavBar = app.navigationBars["Assets"]
        XCTAssertTrue(assetsNavBar.waitForExistence(timeout: 8), "Assets navigation bar did not appear")
        let mediaJobsSection = app.otherElements["assets-media-jobs-section"]
        let mediaJobsHeading = app.staticTexts["MEDIA JOBS"]
        XCTAssertTrue(
            mediaJobsSection.waitForExistence(timeout: 8) || mediaJobsHeading.waitForExistence(timeout: 3),
            "Assets Media Jobs section/heading not found"
        )
        saveScreenshot(named: "06-assets-media-jobs", to: exportDir)

        // 2. Navigate to Projects tab, create a new project, open in timeline editor
        app.tabBars.buttons["Projects"].tap()
        XCTAssertTrue(app.navigationBars["Projects"].waitForExistence(timeout: 8))

        let createButton = app.buttons["Create project"].firstMatch
        XCTAssertTrue(createButton.waitForExistence(timeout: 8), "Create project button not found")
        createButton.tap()

        let nameField = app.textFields["Project name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "Project name text field not found")
        nameField.tap()
        nameField.typeText("Phase10 Video Test")

        let confirmCreate = app.navigationBars.buttons["Create"]
        XCTAssertTrue(confirmCreate.waitForExistence(timeout: 5), "Create confirmation button not found")
        confirmCreate.tap()

        let projectCell = app.staticTexts["Phase10 Video Test"].firstMatch
        XCTAssertTrue(projectCell.waitForExistence(timeout: 8), "Created project did not appear in list")
        projectCell.tap()

        let openTimeline = app.buttons["project-overview-open-editor"]
        XCTAssertTrue(openTimeline.waitForExistence(timeout: 8), "Open in editor button not found")
        openTimeline.tap()

        // 3. Verify timeline editor controls exist
        XCTAssertTrue(app.buttons["timeline-editor-undo"].waitForExistence(timeout: 10), "Timeline editor Undo button not found")
        XCTAssertTrue(app.buttons["timeline-editor-redo"].exists, "Timeline editor Redo button not found")
        // Snap is a Toggle with the button toggle style, which is exposed as a switch, not a button.
        XCTAssertTrue(app.descendants(matching: .any)["timeline-editor-snap"].exists, "Timeline editor Snap control not found")
        XCTAssertTrue(app.buttons["timeline-editor-import"].exists, "Timeline editor Import button not found")
        XCTAssertTrue(app.buttons["timeline-editor-export"].exists, "Timeline editor Export button not found")

        // 4. Wait briefly for seeded video clip to appear on timeline, tap if present
        let timelineClip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "timeline-clip-")).firstMatch
        XCTAssertTrue(timelineClip.waitForExistence(timeout: 15), "Seeded timeline clip did not appear")
        timelineClip.tap()
        // Selected clip bar should appear
        let selectedClipBar = app.otherElements["selected-clip-bar"]
        XCTAssertTrue(selectedClipBar.waitForExistence(timeout: 3), "Selected clip bar did not appear after tapping clip")
        saveScreenshot(named: "07-video-timeline-edited", to: exportDir)

        // 5. Exercise split if enabled, then undo
        let splitButton = app.buttons["timeline-editor-split"]
        if splitButton.waitForExistence(timeout: 3), splitButton.isEnabled {
            splitButton.tap()
            let undoButton = app.buttons["timeline-editor-undo"]
            XCTAssertTrue(undoButton.waitForExistence(timeout: 3), "Undo button not found after split")
            XCTAssertTrue(undoButton.isEnabled, "Undo button should be enabled after split")
            undoButton.tap()
        }
        saveScreenshot(named: "07-video-timeline-after-split-undo", to: exportDir)

        // 6. Tap Export, wait for Export sheet, screenshot, tap Done, then Close
        let exportBtn = app.buttons["timeline-editor-export"]
        XCTAssertTrue(exportBtn.waitForExistence(timeout: 5), "Timeline editor Export button not found")
        exportBtn.tap()

        let exportNavBar = app.navigationBars["Export"]
        let exportVideoButton = app.buttons["Export video"]
        XCTAssertTrue(
            exportNavBar.waitForExistence(timeout: 8) || exportVideoButton.waitForExistence(timeout: 5),
            "Export sheet did not appear"
        )
        saveScreenshot(named: "08-video-export-sheet", to: exportDir)

        let doneButton = app.navigationBars["Export"].buttons["Done"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5), "Export sheet Done button not found")
        doneButton.tap()
        XCTAssertTrue(app.buttons["timeline-editor-close"].waitForExistence(timeout: 5), "Timeline editor Close button not found")
        app.buttons["timeline-editor-close"].tap()

        // Closing the editor returns to the Project Overview sheet, which covers the tab bar.
        let overview = app.navigationBars["Project Overview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 8), "Project Overview did not appear after closing the editor")
        overview.buttons["Done"].tap()
        let createTab = app.tabBars.buttons["Create"]
        let hittable = NSPredicate(format: "hittable == true")
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hittable, object: createTab)], timeout: 8)
        XCTAssertEqual(result, .completed, "Create tab was not accessible after dismissing Project Overview")

        // 7. Navigate to Create tab (or Home), open Wallpaper Studio
        if app.tabBars.buttons["Create"].exists {
            app.tabBars.buttons["Create"].tap()
        } else {
            app.tabBars.buttons["Home"].tap()
        }
        let openStudio = app.buttons["Open Studio"].firstMatch
        XCTAssertTrue(openStudio.waitForExistence(timeout: 8), "Open Studio button not found")
        openStudio.tap()

        let wallpaperNavBar = app.navigationBars["Wallpaper Studio"]
        let wallpaperImport = app.buttons["wallpaper-editor-import-files"]
        XCTAssertTrue(
            wallpaperNavBar.waitForExistence(timeout: 8) || wallpaperImport.waitForExistence(timeout: 5),
            "Wallpaper Studio did not present"
        )

        XCTAssertTrue(app.buttons["wallpaper-editor-undo"].waitForExistence(timeout: 5), "Wallpaper editor Undo button not found")
        XCTAssertTrue(app.buttons["wallpaper-editor-redo"].exists, "Wallpaper editor Redo button not found")
        saveScreenshot(named: "09-wallpaper-studio", to: exportDir)

        app.buttons["wallpaper-editor-close"].tap()
    }

    /// Phase 11: the centralized SF Symbol catalog must resolve every
    /// semantic mapping on the real simulator runtime. The diagnostics
    /// screen renders each catalog symbol live and reports MISSING counts,
    /// so a renamed or unavailable symbol fails CI instead of silently
    /// rendering a blank glyph in the interface.
    @MainActor
    func testPhase11SymbolCatalogResolvesOnSimulatorRuntime() throws {
        let app = XCUIApplication()
        app.launchArguments += [AVIRASymbolDiagnosticsLaunchArgument]
        app.launch()

        let status = app.staticTexts["symbol-diagnostics-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15), "Symbol diagnostics screen did not appear")
        XCTAssertTrue(status.exists, "Symbol diagnostics status row is missing")

        let summary = status.label
        XCTAssertTrue(
            summary.contains("MISSING 0"),
            "Symbol catalog has unresolved entries on this runtime: \(summary)"
        )
        XCTAssertTrue(
            summary.contains("TOTAL "),
            "Symbol diagnostics did not report the catalog total: \(summary)"
        )
        saveScreenshot(named: "10-symbol-diagnostics", to: nil)
    }
}

/// The diagnostics launch argument lives in the app target, which the UI
/// test bundle cannot import; the string is duplicated here on purpose and
/// checked against the app's public constant name in review.
private let AVIRASymbolDiagnosticsLaunchArgument = "-AVIRASymbolDiagnostics"
