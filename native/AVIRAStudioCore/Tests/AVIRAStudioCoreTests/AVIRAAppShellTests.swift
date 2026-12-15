import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAAppShellRuntimeTests: XCTestCase {
    func testDefaultsToLegacyShellWhenNoOverrideIsSupplied() {
        let resolved = AVIRAShellRuntime.resolve(arguments: [], environment: [:])
        XCTAssertEqual(resolved.runtime, .legacy)
        XCTAssertNil(resolved.unknownSelection)
    }

    func testLaunchArgumentSelectsNativeShell() {
        let resolved = AVIRAShellRuntime.resolve(
            arguments: ["/path/to/AVIRA", "-AVIRAShell", "native"],
            environment: [:]
        )
        XCTAssertEqual(resolved.runtime, .native)
        XCTAssertNil(resolved.unknownSelection)
    }

    func testEnvironmentVariableSelectsNativeShell() {
        let resolved = AVIRAShellRuntime.resolve(
            arguments: [],
            environment: ["AVIRA_SHELL": "native"]
        )
        XCTAssertEqual(resolved.runtime, .native)
    }

    func testLaunchArgumentOutranksEnvironmentVariable() {
        let resolved = AVIRAShellRuntime.resolve(
            arguments: ["-AVIRAShell", "legacy"],
            environment: ["AVIRA_SHELL": "native"]
        )
        XCTAssertEqual(resolved.runtime, .legacy)
    }

    func testInlineLaunchArgumentFormIsAccepted() {
        let resolved = AVIRAShellRuntime.resolve(arguments: ["-AVIRAShell=native"], environment: [:])
        XCTAssertEqual(resolved.runtime, .native)
    }

    func testSelectionIsCaseInsensitive() {
        let resolved = AVIRAShellRuntime.resolve(arguments: ["-AVIRAShell", "NATIVE"], environment: [:])
        XCTAssertEqual(resolved.runtime, .native)
    }

    func testUnrecognizedSelectionFallsBackToLegacyAndIsReported() {
        let resolved = AVIRAShellRuntime.resolve(arguments: ["-AVIRAShell", "swiftui"], environment: [:])
        XCTAssertEqual(resolved.runtime, .legacy)
        XCTAssertEqual(resolved.unknownSelection, "swiftui")
    }

    func testEmptySelectionIsTreatedAsAbsent() {
        let resolved = AVIRAShellRuntime.resolve(arguments: ["-AVIRAShell", ""], environment: [:])
        XCTAssertEqual(resolved.runtime, .legacy)
        XCTAssertNil(resolved.unknownSelection)
    }

    func testDanglingLaunchArgumentFallsThroughToEnvironment() {
        let resolved = AVIRAShellRuntime.resolve(
            arguments: ["-AVIRAShell"],
            environment: ["AVIRA_SHELL": "native"]
        )
        XCTAssertEqual(resolved.runtime, .native)
    }
}

final class AVIRAAppShellResolverTests: XCTestCase {
    func testResolverReportsWarningForUnrecognizedSelection() {
        let sink = AVIRAMemoryLogSink()
        let descriptor = AVIRAAppShellResolver.resolve(
            arguments: ["-AVIRAShell", "bogus"],
            environment: [:],
            log: sink
        )
        XCTAssertFalse(descriptor.isNative)
        XCTAssertTrue(descriptor.hasDiagnosticWarning)
        XCTAssertEqual(descriptor.unknownRuntimeSelection, "bogus")
        XCTAssertTrue(
            sink.recentEvents().contains { $0.level == .warning && $0.category == "launch" }
        )
    }

    func testResolverEmitsNoWarningForCleanLaunch() {
        let sink = AVIRAMemoryLogSink()
        let descriptor = AVIRAAppShellResolver.resolve(
            arguments: ["-AVIRAShell", "native"],
            environment: [:],
            log: sink
        )
        XCTAssertTrue(descriptor.isNative)
        XCTAssertFalse(descriptor.hasDiagnosticWarning)
        XCTAssertFalse(sink.recentEvents().contains { $0.level == .warning })
    }

    func testDescriptorExposesTheSevenPrimaryDestinations() {
        let descriptor = AVIRAAppShellResolver.resolve(arguments: [], environment: [:], log: AVIRAMemoryLogSink())
        XCTAssertEqual(descriptor.destinations.count, 5)
        XCTAssertEqual(descriptor.studios.count, 3)
        XCTAssertEqual(
            Set(descriptor.destinations + descriptor.studios).count,
            AVIRADestination.allCases.count,
            "Every primary destination must appear in tabs or studios."
        )
    }
}

final class AVIRADestinationTests: XCTestCase {
    func testAllSevenPrimaryDestinationsExist() {
        XCTAssertEqual(AVIRADestination.allCases.count, 7)
    }

    func testRoutePathsAreStableAndUnique() {
        let paths = AVIRADestination.allCases.map(\.routePath)
        XCTAssertEqual(Set(paths).count, paths.count)
        XCTAssertEqual(AVIRADestination.photoStudio.routePath, "photo")
        XCTAssertEqual(AVIRADestination.wallpaperStudio.routePath, "wallpaper")
        XCTAssertEqual(AVIRADestination.mediaLibrary.routePath, "library")
    }

    func testDeepLinkResolutionAcceptsLeadingAndTrailingSlashes() {
        XCTAssertEqual(AVIRADestination.resolve(path: "/photo"), .photoStudio)
        XCTAssertEqual(AVIRADestination.resolve(path: "photo/"), .photoStudio)
        XCTAssertEqual(AVIRADestination.resolve(path: "/library"), .mediaLibrary)
    }

    func testDeepLinkResolutionIgnoresQueryAndFragment() {
        XCTAssertEqual(AVIRADestination.resolve(path: "avira://photo?project=abc"), .photoStudio)
        XCTAssertEqual(AVIRADestination.resolve(path: "/video#timeline"), .videoStudio)
    }

    func testDeepLinkResolutionIsCaseInsensitive() {
        XCTAssertEqual(AVIRADestination.resolve(path: "/SETTINGS"), .settings)
    }

    func testEmptyPathResolvesToHome() {
        XCTAssertEqual(AVIRADestination.resolve(path: ""), .home)
        XCTAssertEqual(AVIRADestination.resolve(path: "/"), .home)
    }

    func testUnknownPathResolvesToNil() {
        XCTAssertNil(AVIRADestination.resolve(path: "/nonexistent"))
    }

    func testRawValueResolutionAcceptsCanonicalIdentifiers() {
        XCTAssertEqual(AVIRADestination.resolve(path: "wallpaperStudio"), .wallpaperStudio)
    }
}
