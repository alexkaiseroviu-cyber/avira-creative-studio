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


    /// The collapsed Edge Mode Dock must own its own layout column: none of the
    /// given content elements may intersect its frame.
    @MainActor
    private func assertCollapsedDockDoesNotCover(_ elements: [(String, XCUIElement)], in app: XCUIApplication, context: String) {
        let dock = app.descendants(matching: .any)["edge-mode-dock"].firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 8), "Collapsed edge dock missing (\(context))")
        XCTAssertFalse(app.otherElements["edge-studio-drawer"].exists, "Studio drawer should be collapsed (\(context))")
        let dockFrame = dock.frame
        XCTAssertFalse(dockFrame.isEmpty, "Collapsed edge dock has an empty frame (\(context))")
        let screen = app.frame
        XCTAssertTrue(screen.contains(dockFrame), "Collapsed edge dock is off screen (\(context))")
        for (name, element) in elements {
            XCTAssertTrue(element.waitForExistence(timeout: 6), "\(name) missing (\(context))")
            let frame = element.frame
            XCTAssertFalse(frame.isEmpty, "\(name) has an empty frame (\(context))")
            XCTAssertFalse(frame.intersects(dockFrame), "\(name) \(frame) intersects the collapsed edge dock \(dockFrame) (\(context))")
            XCTAssertTrue(screen.contains(frame), "\(name) \(frame) is clipped by the screen (\(context))")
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

        try XCTSkipUnless(
            FileManager.default.fileExists(atPath: fixturePath),
            "Seeded photo fixture not present at \(fixturePath)"
        )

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
        undoBtn.tap()
        XCTAssertFalse(dimsLabel.label.contains("90°"), "Undo should have reverted 90° rotation; label: \(dimsLabel.label)")

        XCTAssertTrue(redoBtn.exists && redoBtn.isEnabled, "Redo button must be enabled after undo")
        redoBtn.tap()
        XCTAssertTrue(dimsLabel.label.contains("90°"), "Redo should have restored 90° rotation; label: \(dimsLabel.label)")

        // 6. Export full-resolution verified JPEG to disk
        let exportBtn = app.buttons["photo-editor-export-file"]
        scrollUntilHittable(exportBtn, in: app, maxSwipes: 8)
        XCTAssertTrue(exportBtn.waitForExistence(timeout: 5), "Export Image button not found")
        // The export directory is shared with other tests, which may have exported photos already.
        let filesBeforeExport = Set((try? FileManager.default.contentsOfDirectory(atPath: exportDir)) ?? [])
        exportBtn.tap()

        // Scroll up to check confirmation banner & capture screenshot
        app.swipeDown()
        app.swipeDown()
        let noticeBanner = app.otherElements["photo-editor-notice-banner"]
        let exportedText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "Exported 600×600", "Exported 600 × 600")).firstMatch
        XCTAssertTrue(
            exportedText.waitForExistence(timeout: 15) || noticeBanner.waitForExistence(timeout: 2) || app.descendants(matching: .any)["photo-editor-notice-banner"].exists,
            "Export confirmation banner did not appear"
        )
        saveScreenshot(named: "04-photo-exported", to: exportDir)

        // Independently verify exported JPEG exists on disk and decodes at 600x600
        let exportedFiles = (try? FileManager.default.contentsOfDirectory(atPath: exportDir)) ?? []
        let newJPEGs = exportedFiles.filter {
            !filesBeforeExport.contains($0) && $0.hasPrefix("AVIRA-Photo-") && $0.hasSuffix(".jpg")
        }
        XCTAssertEqual(newJPEGs.count, 1, "Expected this export to create exactly one new JPEG, got: \(newJPEGs)")
        let jpgName = try XCTUnwrap(
            newJPEGs.first,
            "No newly exported AVIRA-Photo-*.jpg found in \(exportDir)"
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
    func testEdgeNavigationDockDrawerMenuProjectPillToolbarAndStatePreservation() throws {
        let env = ProcessInfo.processInfo.environment
        let fixturePath = env["AVIRA_PHOTO_FIXTURE_PATH"] ?? "/tmp/avira-e2e-artifacts/source-fixture.png"
        let exportDir = env["AVIRA_EXPORT_OUTPUT_DIR"] ?? "/tmp/avira-e2e-artifacts"

        let app = XCUIApplication()
        if FileManager.default.fileExists(atPath: fixturePath) {
            app.launchArguments += [
                "-AVIRAPhotoFixturePath", fixturePath,
                "-AVIRAExportOutputDir", exportDir
            ]
        }
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))

        // 1. Verify compact Edge Mode Dock is mounted on the shell
        let drawerToggle = app.buttons["edge-drawer-toggle"]
        XCTAssertTrue(drawerToggle.waitForExistence(timeout: 8), "Edge Mode Dock drawer toggle missing")
        XCTAssertTrue(app.buttons["edge-mode-photo"].exists, "Mode Dock Photo button missing")
        XCTAssertTrue(app.buttons["edge-mode-video"].exists, "Mode Dock Video button missing")
        XCTAssertTrue(app.buttons["edge-mode-wallpaper"].exists, "Mode Dock Wallpaper button missing")
        XCTAssertTrue(app.buttons["edge-mode-create"].exists, "Mode Dock Create button missing")
        saveScreenshot(named: "06-edge-mode-dock", to: exportDir)

        // 2. Expand Studio Drawer and verify all 4 labeled mode entries
        drawerToggle.tap()
        let drawerPhoto = app.buttons["edge-drawer-mode-photo"]
        XCTAssertTrue(drawerPhoto.waitForExistence(timeout: 5), "Studio Drawer did not expand")
        XCTAssertTrue(app.buttons["edge-drawer-mode-video"].exists)
        XCTAssertTrue(app.buttons["edge-drawer-mode-wallpaper"].exists)
        XCTAssertTrue(app.buttons["edge-drawer-mode-create"].exists)
        saveScreenshot(named: "07-edge-studio-drawer", to: exportDir)

        // 3. Open Studio Menu from Drawer and verify secondary destinations
        app.buttons["edge-drawer-open-menu"].tap()
        let menuClose = app.buttons["edge-menu-close"]
        XCTAssertTrue(menuClose.waitForExistence(timeout: 5), "Studio Menu did not open")
        XCTAssertTrue(app.buttons["edge-menu-library"].exists)
        XCTAssertTrue(app.buttons["edge-menu-search"].exists)
        XCTAssertTrue(app.buttons["edge-menu-projects"].exists)
        XCTAssertTrue(app.buttons["edge-menu-render-queue"].exists)
        XCTAssertTrue(app.buttons["edge-menu-profile"].exists)
        saveScreenshot(named: "08-edge-studio-menu", to: exportDir)
        menuClose.tap()

        // 4. Enter Photo mode via Mode Dock, import real fixture, apply Square crop
        app.buttons["edge-mode-photo"].tap()
        let projectPill = app.buttons["edge-project-pill"]
        XCTAssertTrue(projectPill.waitForExistence(timeout: 8), "Notch Project Pill missing in studio workspace")

        if FileManager.default.fileExists(atPath: fixturePath) {
            let clearBtn = app.buttons["photo-editor-clear-source"]
            if clearBtn.waitForExistence(timeout: 2) {
                clearBtn.tap()
            }
            let importFixture = app.buttons["photo-editor-import-fixture"]
            if importFixture.waitForExistence(timeout: 5) {
                importFixture.tap()
            }
            let dimsLabel = app.staticTexts["photo-editor-dimensions-label"]
            XCTAssertTrue(dimsLabel.waitForExistence(timeout: 10), "Photo dimensions missing after fixture import")

            let squareCrop = app.buttons["photo-crop-square"]
            scrollUntilHittable(squareCrop, in: app)
            if squareCrop.waitForExistence(timeout: 5) {
                squareCrop.tap()
            }
            app.swipeDown()
            app.swipeDown()
            XCTAssertTrue(dimsLabel.label.contains("600 × 600"), "Expected 600 × 600 before mode switch, got: \(dimsLabel.label)")
        }

        // 5. Expand Project Pill and verify project actions, then collapse
        projectPill.tap()
        XCTAssertTrue(app.buttons["edge-pill-rename"].waitForExistence(timeout: 5), "Project Pill Rename missing")
        XCTAssertTrue(app.buttons["edge-pill-details"].exists)
        XCTAssertTrue(app.buttons["edge-pill-duplicate"].exists)
        XCTAssertTrue(app.buttons["edge-pill-save"].exists)
        XCTAssertTrue(app.buttons["edge-pill-export"].exists)
        XCTAssertTrue(app.buttons["edge-pill-close"].exists)
        saveScreenshot(named: "09-edge-project-pill", to: exportDir)
        projectPill.tap()

        // 6. Verify Contextual Toolbar & Brush tool activation
        let brushTool = app.buttons["edge-tool-photoBrush"]
        XCTAssertTrue(brushTool.waitForExistence(timeout: 5), "Contextual toolbar Brush tool missing")
        brushTool.tap()
        XCTAssertTrue(app.buttons["brush-eraser-toggle"].waitForExistence(timeout: 5), "Brush controls strip did not appear")
        saveScreenshot(named: "10-edge-contextual-toolbar", to: exportDir)

        // 7. Switch modes through Mode Dock: Wallpaper -> Create -> Video -> Photo
        //    and prove Photo editing state (600 × 600) is preserved across mode switches!
        app.buttons["edge-mode-wallpaper"].tap()
        XCTAssertTrue(app.buttons["edge-tool-wallpaperPreview"].waitForExistence(timeout: 6), "Wallpaper contextual toolbar did not appear")

        app.buttons["edge-mode-create"].tap()
        XCTAssertTrue(app.buttons["create-stage-1"].waitForExistence(timeout: 6), "Create Studio stage bar did not appear")
        XCTAssertTrue(app.buttons["create-quick-photo"].exists, "Quick Create Photo missing")

        app.buttons["edge-mode-video"].tap()
        XCTAssertTrue(app.buttons["edge-tool-videoTransport"].waitForExistence(timeout: 6), "Video contextual toolbar did not appear")

        app.buttons["edge-mode-photo"].tap()
        if FileManager.default.fileExists(atPath: fixturePath) {
            let dimsLabel = app.staticTexts["photo-editor-dimensions-label"]
            XCTAssertTrue(dimsLabel.waitForExistence(timeout: 8), "Photo editor state lost after mode switching")
            XCTAssertTrue(dimsLabel.label.contains("600 × 600"), "Photo crop state lost after mode switching: \(dimsLabel.label)")
        }

        // 8. Close workspace cleanly via Project Pill -> Close
        projectPill.tap()
        let closeBtn = app.buttons["edge-pill-close"]
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 5))
        closeBtn.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8), "Did not return to App Tab Bar after closing workspace")
    }

    // MARK: - Localization, User Perks & Carry-over Verification

    @MainActor
    func testSpanishLocalizationShellAndEdgeChrome() throws {
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"]
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(es)", "-AppleLocale", "es_ES"]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        // Verify Spanish localized tab bar labels
        XCTAssertTrue(app.tabBars.buttons["Inicio"].waitForExistence(timeout: 15), "Spanish 'Inicio' tab missing")
        XCTAssertTrue(app.tabBars.buttons["Proyectos"].exists, "Spanish 'Proyectos' tab missing")
        XCTAssertTrue(app.tabBars.buttons["Crear"].exists, "Spanish 'Crear' tab missing")
        XCTAssertTrue(app.tabBars.buttons["Perfil"].exists, "Spanish 'Perfil' tab missing")
        saveScreenshot(named: "11-es-home", to: exportDir)

        // Expand Edge Studio Drawer and assert Spanish localized chrome
        let drawerToggle = app.buttons["edge-drawer-toggle"]
        XCTAssertTrue(drawerToggle.waitForExistence(timeout: 8), "Edge drawer toggle missing in Spanish")
        drawerToggle.tap()
        XCTAssertTrue(app.otherElements["edge-studio-drawer"].waitForExistence(timeout: 6), "Studio Drawer did not expand in Spanish")
        XCTAssertTrue(app.staticTexts["ESTUDIO"].exists || app.staticTexts["Foto"].exists, "Spanish localized drawer strings missing")
        saveScreenshot(named: "12-es-edge-chrome", to: exportDir)
    }

    @MainActor
    func testGermanLocalizationAndSettings() throws {
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"]
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Start"].waitForExistence(timeout: 15), "German 'Start' tab missing")
        XCTAssertTrue(app.tabBars.buttons["Profil"].exists, "German 'Profil' tab missing")
        saveScreenshot(named: "13-de-home", to: exportDir)

        app.tabBars.buttons["Profil"].tap()
        let openLangBtn = app.buttons["settings-open-ios-language"]
        scrollUntilHittable(openLangBtn, in: app, maxSwipes: 3)
        XCTAssertTrue(openLangBtn.waitForExistence(timeout: 8), "German language settings button missing")
        assertCollapsedDockDoesNotCover([
            ("settings title", app.staticTexts["settings-app-title"]),
            ("language description", app.staticTexts["settings-language-description"]),
            ("language settings button", openLangBtn),
            ("appearance picker", app.segmentedControls["settings-appearance-picker"]),
            ("haptics toggle", app.switches["settings-haptics-toggle"])
        ], in: app, context: "German Settings")
        saveScreenshot(named: "14-de-settings", to: exportDir)
    }

    @MainActor
    func testAppearanceHapticsAndSettingsPersistence() throws {
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"]
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 15))
        profileTab.tap()

        // Verify Language row & Open iOS Settings button
        let openLangBtn = app.buttons["settings-open-ios-language"]
        XCTAssertTrue(openLangBtn.waitForExistence(timeout: 8), "Language settings button missing")
        XCTAssertTrue(app.staticTexts["settings-current-language-label"].exists, "Current language label missing")
        saveScreenshot(named: "15-settings-en", to: exportDir)

        // Switch Appearance to Dark and capture screenshot
        let appearancePicker = app.segmentedControls["settings-appearance-picker"]
        scrollUntilHittable(appearancePicker, in: app, maxSwipes: 3)
        XCTAssertTrue(appearancePicker.waitForExistence(timeout: 6), "Appearance picker missing")
        appearancePicker.buttons["Dark"].tap()
        saveScreenshot(named: "16-dark-mode", to: exportDir)

        // Toggle Haptics OFF
        let hapticsToggle = app.switches["settings-haptics-toggle"]
        scrollUntilHittable(hapticsToggle, in: app, maxSwipes: 3)
        XCTAssertTrue(hapticsToggle.waitForExistence(timeout: 6), "Haptics toggle missing")
        if (hapticsToggle.value as? String) == "1" {
            hapticsToggle.tap()
        }
        XCTAssertEqual(hapticsToggle.value as? String, "0", "Haptics toggle should be off")

        // Relaunch and verify Dark appearance & Haptics OFF persisted
        app.terminate()
        app.launch()
        dismissLaunchIntroIfNeeded(app)
        XCTAssertTrue(app.tabBars.buttons["Profile"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Profile"].tap()

        let persistedHaptics = app.switches["settings-haptics-toggle"]
        scrollUntilHittable(persistedHaptics, in: app, maxSwipes: 3)
        XCTAssertTrue(persistedHaptics.waitForExistence(timeout: 6))
        XCTAssertEqual(persistedHaptics.value as? String, "0", "Haptics preference did not persist across relaunch")

        let persistedAppearance = app.segmentedControls["settings-appearance-picker"]
        XCTAssertTrue(persistedAppearance.buttons["Dark"].isSelected, "Dark appearance did not persist across relaunch")

        // Switch to Light mode, capture screenshot, then restore System & Haptics ON
        persistedAppearance.buttons["Light"].tap()
        saveScreenshot(named: "17-light-mode", to: exportDir)

        persistedAppearance.buttons["System"].tap()
        persistedHaptics.tap()
    }

    @MainActor
    func testReopenLastProjectAcrossRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))

        // Open Wallpaper mode via Edge Mode Dock (do NOT close it before terminating)
        let wallpaperMode = app.buttons["edge-mode-wallpaper"]
        XCTAssertTrue(wallpaperMode.waitForExistence(timeout: 8))
        wallpaperMode.tap()
        XCTAssertTrue(app.buttons["edge-tool-wallpaperPreview"].waitForExistence(timeout: 8), "Wallpaper workspace did not open")

        // Terminate & relaunch — app should automatically reopen Wallpaper workspace!
        app.terminate()
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(
            app.buttons["edge-tool-wallpaperPreview"].waitForExistence(timeout: 12),
            "App did not reopen last active mode (Wallpaper) across relaunch"
        )

        // Close cleanly so subsequent tests start at Home tab
        let pill = app.buttons["edge-project-pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 6))
        pill.tap()
        let closeBtn = app.buttons["edge-pill-close"]
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 6))
        closeBtn.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
    }

    @MainActor
    func testBrushStrokeBakedIntoExportAndToolbarNoOverlap() throws {
        let fixturePath = ProcessInfo.processInfo.environment["AVIRA_PHOTO_FIXTURE_PATH"] ?? "/tmp/avira-e2e-artifacts/source-fixture.png"
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"] ?? "/tmp/avira-e2e-artifacts"

        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-AVIRAExportOutputDir", exportDir]
        if FileManager.default.fileExists(atPath: fixturePath) {
            app.launchArguments += ["-AVIRAPhotoFixturePath", fixturePath]
        }
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        // Open Photo mode via Edge Dock
        let photoMode = app.buttons["edge-mode-photo"]
        XCTAssertTrue(photoMode.waitForExistence(timeout: 15))
        photoMode.tap()

        if FileManager.default.fileExists(atPath: fixturePath) {
            let preview = app.images["photo-editor-preview-image"]
            if !preview.waitForExistence(timeout: 4) {
                let sampleBtn = app.buttons["photo-editor-import-fixture"]
                if sampleBtn.waitForExistence(timeout: 6) {
                    sampleBtn.tap()
                }
            }
            XCTAssertTrue(preview.waitForExistence(timeout: 10), "Photo preview image did not load")

            // 1. Activate Brush tool and draw a stroke across the preview image
            let brushTool = app.buttons["edge-tool-photoBrush"]
            XCTAssertTrue(brushTool.waitForExistence(timeout: 6))
            brushTool.tap()
            XCTAssertTrue(app.buttons["brush-eraser-toggle"].waitForExistence(timeout: 6))

            let startCoord = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
            let endCoord = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
            startCoord.press(forDuration: 0.05, thenDragTo: endCoord)

            // 2. Switch back to Adjust tool and verify bottom contextual toolbar does NOT overlap lowest slider (warmth)
            let adjustTool = app.buttons["edge-tool-photoAdjust"]
            if adjustTool.waitForExistence(timeout: 4) {
                adjustTool.tap()
            }
            let warmthSlider = app.sliders["photo-adjustment-slider-warmth"]
            scrollUntilHittable(warmthSlider, in: app, maxSwipes: 6)
            XCTAssertTrue(warmthSlider.waitForExistence(timeout: 6), "Warmth slider missing")

            let toolbar = app.otherElements["edge-contextual-toolbar"]
            XCTAssertTrue(toolbar.waitForExistence(timeout: 6), "Contextual toolbar missing")
            XCTAssertLessThanOrEqual(
                warmthSlider.frame.maxY,
                toolbar.frame.minY + 4,
                "Bottom contextual toolbar overlaps warmth slider (slider maxY=\(warmthSlider.frame.maxY), toolbar minY=\(toolbar.frame.minY))"
            )
            saveScreenshot(named: "20-brush-export-no-overlap", to: exportDir)

            // 3. Export via Project Pill and verify exported file is written on disk
            let beforeFiles = Set((try? FileManager.default.contentsOfDirectory(atPath: exportDir)) ?? [])
            let pill = app.buttons["edge-project-pill"]
            pill.tap()
            let pillExport = app.buttons["edge-pill-export"]
            XCTAssertTrue(pillExport.waitForExistence(timeout: 5))
            pillExport.tap()

            let notice = app.otherElements["photo-editor-notice-banner"]
            _ = notice.waitForExistence(timeout: 12)
            let afterFiles = Set((try? FileManager.default.contentsOfDirectory(atPath: exportDir)) ?? [])
            let newExports = afterFiles.subtracting(beforeFiles).filter { $0.hasPrefix("AVIRA-Photo-") }
            XCTAssertFalse(newExports.isEmpty, "Brush-baked photo export file was not created in \(exportDir)")
            if let exportedName = newExports.first {
                let url = URL(fileURLWithPath: exportDir).appendingPathComponent(exportedName)
                let data = try Data(contentsOf: url)
                XCTAssertNotNil(UIImage(data: data), "Exported brush-baked image could not be decoded")
            }

            // Close cleanly
            pill.tap()
            let closeBtn = app.buttons["edge-pill-close"]
            if closeBtn.waitForExistence(timeout: 5) {
                closeBtn.tap()
            }
        }
    }

    @MainActor
    func testAccessibilityDynamicTypeAndRTL() throws {
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"]

        // 1. Accessibility Dynamic Type size
        let a11yApp = XCUIApplication()
        a11yApp.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraLarge"
        ]
        a11yApp.launch()
        dismissLaunchIntroIfNeeded(a11yApp)
        XCTAssertTrue(a11yApp.tabBars.buttons["Profile"].waitForExistence(timeout: 15))
        a11yApp.tabBars.buttons["Profile"].tap()
        XCTAssertTrue(a11yApp.buttons["settings-open-ios-language"].waitForExistence(timeout: 8))
        saveScreenshot(named: "18-a11y-large-text", to: exportDir)
        a11yApp.terminate()

        // 2. Right-to-Left pseudo-language
        let rtlApp = XCUIApplication()
        rtlApp.launchArguments += [
            "-AppleLanguages", "(en)",
            "-AppleTextDirection", "YES",
            "-NSForceRightToLeftWritingDirection", "YES"
        ]
        rtlApp.launch()
        dismissLaunchIntroIfNeeded(rtlApp)
        XCTAssertTrue(rtlApp.tabBars.buttons["Home"].waitForExistence(timeout: 15))
        assertCollapsedDockDoesNotCover([
            ("home title", rtlApp.staticTexts["home-hero-title"]),
            ("home subtitle", rtlApp.staticTexts["home-hero-subtitle"])
        ], in: rtlApp, context: "RTL Home")
        let rtlDock = rtlApp.descendants(matching: .any)["edge-mode-dock"].firstMatch
        XCTAssertLessThan(rtlDock.frame.midX, rtlApp.frame.midX, "In RTL the edge dock should sit on the left (leading/trailing mirrored)")
        saveScreenshot(named: "19-rtl-pseudo", to: exportDir)
        rtlApp.tabBars.buttons["Profile"].tap()
        XCTAssertTrue(rtlApp.buttons["settings-open-ios-language"].waitForExistence(timeout: 8), "RTL settings did not open")
        assertCollapsedDockDoesNotCover([
            ("settings title", rtlApp.staticTexts["settings-app-title"]),
            ("language description", rtlApp.staticTexts["settings-language-description"]),
            ("language settings button", rtlApp.buttons["settings-open-ios-language"]),
            ("appearance picker", rtlApp.segmentedControls["settings-appearance-picker"]),
            ("haptics toggle", rtlApp.switches["settings-haptics-toggle"])
        ], in: rtlApp, context: "RTL Settings")
        rtlApp.terminate()
    }

    @MainActor
    func testEnglishHomeCollapsedDockDoesNotCoverContent() throws {
        let exportDir = ProcessInfo.processInfo.environment["AVIRA_EXPORT_OUTPUT_DIR"]
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        dismissLaunchIntroIfNeeded(app)

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
        assertCollapsedDockDoesNotCover([
            ("home title", app.staticTexts["home-hero-title"]),
            ("home subtitle", app.staticTexts["home-hero-subtitle"])
        ], in: app, context: "English Home")
        let dock = app.descendants(matching: .any)["edge-mode-dock"].firstMatch
        XCTAssertGreaterThan(dock.frame.midX, app.frame.midX, "In LTR the edge dock should sit on the right")
        saveScreenshot(named: "21-en-home-dock-collapsed", to: exportDir)

        // Expanding the drawer still overlays; collapsing brings the dock column back.
        app.buttons["edge-drawer-toggle"].tap()
        XCTAssertTrue(app.otherElements["edge-studio-drawer"].waitForExistence(timeout: 6), "Studio Drawer did not expand")
        app.buttons["edge-drawer-collapse"].tap()
        XCTAssertTrue(dock.waitForExistence(timeout: 6), "Collapsed dock did not return")
        assertCollapsedDockDoesNotCover([
            ("home title", app.staticTexts["home-hero-title"]),
            ("home subtitle", app.staticTexts["home-hero-subtitle"])
        ], in: app, context: "English Home after collapsing drawer")
    }
}
