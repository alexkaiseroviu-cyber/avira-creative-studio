import XCTest
@testable import AVIRAStudioCore

final class AVIRACreativeProjectTests: XCTestCase {
    func testMetadataLifecycle() {
        var meta = AVIRAProjectMetadata(category: .photo, title: "Test")
        XCTAssertEqual(meta.saveState, .clean)
        meta.markDirty()
        XCTAssertEqual(meta.saveState, .dirty)
        meta.markSaved()
        XCTAssertEqual(meta.saveState, .saved)
        XCTAssertFalse(meta.id.isEmpty)
    }

    func testUndoRedoStack() {
        var stack = AVIRAUndoRedoStack<Int>()
        stack.commit(1)
        stack.commit(2)
        stack.commit(3)
        XCTAssertEqual(stack.current, 3)
        XCTAssertEqual(stack.undo(), 2)
        XCTAssertEqual(stack.undo(), 1)
        XCTAssertEqual(stack.redo(), 2)
        stack.commit(4) // discards redo branch
        XCTAssertNil(stack.redo())
        XCTAssertEqual(stack.current, 4)
    }

    func testNoOpCommit() {
        var stack = AVIRAUndoRedoStack<String>()
        stack.commit("a")
        stack.commit("a")
        XCTAssertEqual(stack.current, "a")
        XCTAssertFalse(stack.canUndo)
    }
}
