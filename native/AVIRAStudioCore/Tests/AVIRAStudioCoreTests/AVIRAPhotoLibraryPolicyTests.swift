import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAPhotoLibraryPolicyTests: XCTestCase {

    func testNotDeterminedAddOnly() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .notDetermined, for: .addOnly)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testNotDeterminedReadWrite() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .notDetermined, for: .readWrite)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testRestrictedAddOnly() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .restricted, for: .addOnly)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testRestrictedReadWrite() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .restricted, for: .readWrite)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testDeniedAddOnly() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .denied, for: .addOnly)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertTrue(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testDeniedReadWrite() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .denied, for: .readWrite)
        XCTAssertFalse(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertTrue(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testAuthorizedAddOnly() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .authorized, for: .addOnly)
        XCTAssertTrue(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNil(decision.userMessage)
    }

    func testAuthorizedReadWrite() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .authorized, for: .readWrite)
        XCTAssertTrue(decision.canSave)
        XCTAssertTrue(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertFalse(decision.isLimited)
        XCTAssertNil(decision.userMessage)
    }

    func testLimitedAddOnly() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .limited, for: .addOnly)
        XCTAssertTrue(decision.canSave)
        XCTAssertFalse(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertTrue(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testLimitedReadWrite() {
        let decision = AVIRAPhotoLibraryPolicy.evaluate(status: .limited, for: .readWrite)
        XCTAssertTrue(decision.canSave)
        XCTAssertTrue(decision.canRead)
        XCTAssertFalse(decision.needsSettingsRedirect)
        XCTAssertTrue(decision.isLimited)
        XCTAssertNotNil(decision.userMessage)
    }

    func testAllStatusesWithAddOnly() {
        let statuses: [AVIRAPhotoLibraryStatus] = [.notDetermined, .authorized, .limited, .denied, .restricted]
        for status in statuses {
            let decision = AVIRAPhotoLibraryPolicy.evaluate(status: status, for: .addOnly)
            XCTAssertEqual(decision.canRead, false, "addOnly should never allow read for \(status)")
        }
    }

    func testAllStatusesWithReadWrite() {
        let statuses: [AVIRAPhotoLibraryStatus] = [.notDetermined, .authorized, .limited, .denied, .restricted]
        for status in statuses {
            let decision = AVIRAPhotoLibraryPolicy.evaluate(status: status, for: .readWrite)
            if status == .authorized || status == .limited {
                XCTAssertTrue(decision.canRead, "readWrite should allow read for \(status)")
            } else {
                XCTAssertFalse(decision.canRead, "readWrite should not allow read for \(status)")
            }
        }
    }

    func testDecisionEquality() {
        let d1 = AVIRAPhotoLibraryDecision(canSave: true, canRead: true, needsSettingsRedirect: false, isLimited: false, userMessage: nil)
        let d2 = AVIRAPhotoLibraryDecision(canSave: true, canRead: true, needsSettingsRedirect: false, isLimited: false, userMessage: nil)
        let d3 = AVIRAPhotoLibraryDecision(canSave: true, canRead: false, needsSettingsRedirect: false, isLimited: false, userMessage: nil)
        XCTAssertEqual(d1, d2)
        XCTAssertNotEqual(d1, d3)
    }

    func testStatusAndLevelEquality() {
        XCTAssertEqual(AVIRAPhotoLibraryStatus.authorized, .authorized)
        XCTAssertEqual(AVIRAPhotoLibraryAccessLevel.readWrite, .readWrite)
        XCTAssertNotEqual(AVIRAPhotoLibraryStatus.authorized, .limited)
        XCTAssertNotEqual(AVIRAPhotoLibraryAccessLevel.addOnly, .readWrite)
    }
}