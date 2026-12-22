import XCTest

/// Runtime iOS Simulator UI verification for AVIRA's native SwiftUI app.
///
/// Launches AVIRA.app with NO special launch arguments to prove that the
/// native SwiftUI shell is the real default entry point (not React Native)
/// and that core creative workflows are reachable at runtime.
final class AVIRAUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testNativeSwiftUIShellLaunchesByDefault() throws {
        let app = XCUIApplication()
        app.launch()

        // All five native SwiftUI tabs must be present on default launch.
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

        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))

        // Open Photo Editor from Home and verify its picker controls are hittable
        let openEditorButtons = app.buttons.matching(identifier: "Open Editor")
        XCTAssertTrue(openEditorButtons.firstMatch.waitForExistence(timeout: 5))
        openEditorButtons.firstMatch.tap()

        let choosePhoto = app.buttons["photo-editor-choose-photo"]
        let choosePhotoAlt = app.staticTexts["Choose Photo"]
        XCTAssertTrue(
            choosePhoto.waitForExistence(timeout: 8) || choosePhotoAlt.waitForExistence(timeout: 2),
            "Photo editor Choose Photo control did not appear"
        )
        XCTAssertTrue(app.buttons["photo-editor-import-files"].exists, "Photo editor Import from Files control missing")
        app.buttons["photo-editor-close"].tap()

        // Open Wallpaper Studio from Home and verify its controls
        let openStudioButtons = app.buttons.matching(identifier: "Open Studio")
        XCTAssertTrue(openStudioButtons.firstMatch.waitForExistence(timeout: 5))
        openStudioButtons.firstMatch.tap()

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

        XCTAssertTrue(app.tabBars.buttons["Projects"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Projects"].tap()

        let createButton = app.buttons["Create project"]
        XCTAssertTrue(createButton.waitForExistence(timeout: 8), "Create project button not found")
        createButton.tap()

        let nameField = app.textFields["Project name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "Project name text field not found")
        nameField.tap()
        nameField.typeText("CI Runtime Test")

        let confirmCreate = app.navigationBars.buttons["Create"]
        XCTAssertTrue(confirmCreate.waitForExistence(timeout: 5), "Create confirmation button not found")
        confirmCreate.tap()

        // Open the newly created project overview
        let projectCell = app.staticTexts["CI Runtime Test"].firstMatch
        XCTAssertTrue(projectCell.waitForExistence(timeout: 8), "Created project did not appear in list")
        projectCell.tap()

        let openTimeline = app.buttons["project-overview-open-editor"]
        XCTAssertTrue(openTimeline.waitForExistence(timeout: 8), "Open in editor button not found")
        openTimeline.tap()

        // Verify AVIRANativeTimelineEditorView controls are live
        XCTAssertTrue(app.buttons["timeline-editor-import"].waitForExistence(timeout: 10), "Timeline editor Import button not found")
        XCTAssertTrue(app.buttons["timeline-editor-export"].exists, "Timeline editor Export button not found")
        app.buttons["timeline-editor-close"].tap()
    }
}
