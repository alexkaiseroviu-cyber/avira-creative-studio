import Foundation
import XCTest
@testable import AVIRAStudioCore

final class AVIRAShellStateMachineTests: XCTestCase {
    func testInitialStateIsHomeWithRestorationEnabled() {
        let state = AVIRAShellStateMachine().snapshot()
        XCTAssertEqual(state.selection, .home)
        XCTAssertNil(state.activeProjectID)
        XCTAssertTrue(state.history.isEmpty)
        XCTAssertTrue(state.restorationEnabled)
    }

    func testSelectionChangesDestinationAndRecordsHistory() {
        let machine = AVIRAShellStateMachine()
        let state = machine.reduce(AVIRANavigationRequest(destination: .projects))
        XCTAssertEqual(state.selection, .projects)
        XCTAssertEqual(state.history.count, 1)
        XCTAssertEqual(state.history[0].request.destination, .projects)
    }

    func testSelectionRequestCarriesTheActiveProject() {
        let machine = AVIRAShellStateMachine()
        let state = machine.reduce(
            AVIRANavigationRequest(destination: .photoStudio, projectID: "project-1")
        )
        XCTAssertEqual(state.activeProjectID, "project-1")
    }

    func testProjectBindingSurvivesNavigationToADestinationWithoutOne() {
        let machine = AVIRAShellStateMachine()
        _ = machine.reduce(AVIRANavigationRequest(destination: .photoStudio, projectID: "project-1"))
        let state = machine.reduce(AVIRANavigationRequest(destination: .mediaLibrary))
        XCTAssertEqual(
            state.activeProjectID,
            "project-1",
            "Navigating away must not silently unbind the project being edited."
        )
    }

    func testSelectionClearsTheDestinationPath() {
        let machine = AVIRAShellStateMachine()
        _ = machine.push(.settings, in: .projects)
        XCTAssertEqual(machine.snapshot().path(for: .projects), [.settings])

        let state = machine.reduce(AVIRANavigationRequest(destination: .projects))
        XCTAssertTrue(
            state.path(for: .projects).isEmpty,
            "Re-selecting a tab must return it to its root."
        )
    }

    func testDeepLinkPreservesAnExistingPath() {
        let machine = AVIRAShellStateMachine()
        _ = machine.push(.settings, in: .projects)
        let state = machine.reduce(
            AVIRANavigationRequest(destination: .projects, origin: .deepLink)
        )
        XCTAssertEqual(state.path(for: .projects), [.settings])
    }

    func testHistoryIsBounded() {
        let machine = AVIRAShellStateMachine()
        for _ in 0..<(AVIRAShellState.historyLimit + 25) {
            _ = machine.reduce(AVIRANavigationRequest(destination: .home))
        }
        XCTAssertEqual(machine.snapshot().history.count, AVIRAShellState.historyLimit)
    }

    func testPushAndPopMaintainColumnPaths() {
        let machine = AVIRAShellStateMachine()
        _ = machine.push(.settings, in: .projects)
        _ = machine.push(.mediaLibrary, in: .projects)
        XCTAssertEqual(machine.snapshot().path(for: .projects), [.settings, .mediaLibrary])

        _ = machine.pop(in: .projects)
        XCTAssertEqual(machine.snapshot().path(for: .projects), [.settings])
    }

    func testPopOnAnEmptyPathIsSafe() {
        let machine = AVIRAShellStateMachine()
        _ = machine.pop(in: .settings)
        XCTAssertTrue(machine.snapshot().path(for: .settings).isEmpty)
    }

    func testSetRestorationEnabledTogglesTheFlag() {
        let machine = AVIRAShellStateMachine()
        XCTAssertFalse(machine.setRestorationEnabled(false).restorationEnabled)
        XCTAssertTrue(machine.setRestorationEnabled(true).restorationEnabled)
    }

    func testRestoreKeepsExistingHistory() {
        let machine = AVIRAShellStateMachine()
        _ = machine.reduce(AVIRANavigationRequest(destination: .projects))
        let restored = machine.restore(selection: .photoStudio, projectID: "p-9", paths: [:])
        XCTAssertEqual(restored.selection, .photoStudio)
        XCTAssertEqual(restored.activeProjectID, "p-9")
        XCTAssertEqual(
            restored.history.count,
            1,
            "Restoring must not fabricate navigation history."
        )
    }
}

final class AVIRARestorationRecordTests: XCTestCase {
    func testRoundTripPreservesSelectionAndPaths() {
        var state = AVIRAShellState(selection: .videoStudio, activeProjectID: "project-7")
        state.paths = [.projects: [.settings]]
        state.history = [AVIRANavigationEntry(request: AVIRANavigationRequest(destination: .videoStudio))]

        let record = AVIRARestorationRecord(state: state)
        XCTAssertEqual(record.version, AVIRARestorationRecord.currentVersion)
        XCTAssertEqual(record.selection, .videoStudio)
        XCTAssertEqual(record.activeProjectID, "project-7")
        XCTAssertEqual(record.paths["projects"], [.settings])
    }

    func testRecordEncodesAndDecodesThroughJSON() throws {
        let state = AVIRAShellState(selection: .mediaLibrary, activeProjectID: nil)
        let data = try JSONEncoder().encode(AVIRARestorationRecord(state: state))
        let decoded = try JSONDecoder().decode(AVIRARestorationRecord.self, from: data)
        XCTAssertEqual(decoded.toShellState().state.selection, .mediaLibrary)
    }

    func testUnknownDestinationKeysAreDiscardedNotFatal() {
        let record = AVIRARestorationRecord(
            selection: .home,
            activeProjectID: nil,
            paths: ["projects": [.settings], "futureStudio": [.home]]
        )
        let result = record.toShellState()
        XCTAssertEqual(result.state.path(for: .projects), [.settings])
        XCTAssertEqual(result.discardedKeys, ["futureStudio"])
    }
}

final class AVIRARestorationStoreTests: XCTestCase {
    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("avira-restoration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testLoadReturnsNilBeforeAnySave() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AVIRARestorationStore(directoryURL: directory, log: AVIRAMemoryLogSink())
        let loaded = await store.load()
        XCTAssertNil(loaded)
    }

    func testSaveThenLoadRoundTrips() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AVIRARestorationStore(directoryURL: directory, log: AVIRAMemoryLogSink())

        var state = AVIRAShellState(selection: .photoStudio, activeProjectID: "project-3")
        state.paths = [.photoStudio: [.settings]]
        await store.save(state)

        let loaded = await store.load()
        XCTAssertEqual(loaded?.selection, .photoStudio)
        XCTAssertEqual(loaded?.activeProjectID, "project-3")
        XCTAssertEqual(loaded?.path(for: .photoStudio), [.settings])
    }

    func testSaveIsSkippedWhenRestorationIsDisabled() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AVIRARestorationStore(directoryURL: directory, log: AVIRAMemoryLogSink())

        var state = AVIRAShellState(selection: .settings)
        state.restorationEnabled = false
        await store.save(state)

        let loaded = await store.load()
        XCTAssertNil(loaded, "A disabled restoration policy must not write anything.")
    }

    func testCorruptRecordIsIgnoredRatherThanThrowing() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("not json".utf8).write(to: directory.appendingPathComponent("restoration.json"))

        let sink = AVIRAMemoryLogSink()
        let store = try AVIRARestorationStore(directoryURL: directory, log: sink)
        let loaded = await store.load()
        XCTAssertNil(loaded)
        XCTAssertTrue(sink.recentEvents().contains { $0.category == "restoration" && $0.level == .warning })
    }

    func testClearRemovesTheStoredRecord() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AVIRARestorationStore(directoryURL: directory, log: AVIRAMemoryLogSink())
        await store.save(AVIRAShellState(selection: .projects))
        await store.clear()
        let loaded = await store.load()
        XCTAssertNil(loaded)
    }
}
