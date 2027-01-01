import XCTest
@testable import AVIRAStudioCore

final class AVIRAEdgeNavigationTests: XCTestCase {

    func testMutuallyExclusiveSurfaces() {
        var state = AVIRAEdgeNavigationState()
        XCTAssertEqual(state.activeSurface, .none)

        state.expandDrawer()
        XCTAssertTrue(state.isDrawerExpanded)
        XCTAssertFalse(state.isMenuPresented)
        XCTAssertFalse(state.isProjectPillExpanded)

        state.openStudioMenu()
        XCTAssertTrue(state.isMenuPresented)
        XCTAssertFalse(state.isDrawerExpanded)

        state.toggleProjectPill()
        XCTAssertTrue(state.isProjectPillExpanded)
        XCTAssertFalse(state.isMenuPresented)

        state.dismissActiveSurface()
        XCTAssertEqual(state.activeSurface, .none)
    }

    func testModeSwitchingPreservesProjectAndToolState() {
        var state = AVIRAEdgeNavigationState()
        state.setProject(id: "photo-001", title: "Sunset Raw", for: .photo)
        state.setProject(id: "video-002", title: "City Cut", for: .video)

        state.switchMode(to: .photo)
        XCTAssertTrue(state.selectToolGroup(.photoCrop))
        XCTAssertEqual(state.activeToolGroup, .photoCrop)

        state.switchMode(to: .video)
        XCTAssertEqual(state.activeMode, .video)
        XCTAssertEqual(state.activeToolGroup, .videoTransport)
        XCTAssertEqual(state.preservedProjectIDByMode[.photo], "photo-001")
        XCTAssertEqual(state.preservedProjectIDByMode[.video], "video-002")

        // Switch back to photo: crop tool & project ID must be preserved
        state.switchMode(to: .photo)
        XCTAssertEqual(state.activeToolGroup, .photoCrop)
        XCTAssertEqual(state.preservedProjectIDByMode[.photo], "photo-001")
        XCTAssertEqual(state.activeProjectTitleByMode[.photo], "Sunset Raw")
    }

    func testContextualToolGroupRejectsCrossModeSelection() {
        var state = AVIRAEdgeNavigationState(activeMode: .photo)
        XCTAssertFalse(state.selectToolGroup(.videoTimeline))
        XCTAssertEqual(state.activeToolGroup, .photoAdjust)

        XCTAssertTrue(state.selectToolGroup(.photoBrush))
        XCTAssertTrue(state.gestureContext.isBrushActive)
        XCTAssertFalse(state.gestureContext.allowsEdgeDrawerGesture)
    }

    func testGestureConflictAndSafeAreaBoundaries() {
        let normal = AVIRAGestureContext()
        // Valid trailing-edge drag in middle of iPhone viewport (393x852, top 59, bottom 34)
        XCTAssertTrue(
            normal.shouldExpandDrawerOnDrag(
                startX: 375,
                startY: 420,
                translationX: -40,
                containerWidth: 393,
                containerHeight: 852,
                topSafeInset: 59,
                bottomSafeInset: 34
            )
        )
        // Reject drag starting in Dynamic Island / top safe area
        XCTAssertFalse(
            normal.shouldExpandDrawerOnDrag(
                startX: 375,
                startY: 40,
                translationX: -40,
                containerWidth: 393,
                containerHeight: 852,
                topSafeInset: 59,
                bottomSafeInset: 34
            )
        )
        // Reject drag starting in home indicator region
        XCTAssertFalse(
            normal.shouldExpandDrawerOnDrag(
                startX: 375,
                startY: 830,
                translationX: -40,
                containerWidth: 393,
                containerHeight: 852,
                topSafeInset: 59,
                bottomSafeInset: 34
            )
        )
        // Reject drag when brush or timeline scrubbing is active
        let brushing = AVIRAGestureContext(isBrushActive: true)
        XCTAssertFalse(
            brushing.shouldExpandDrawerOnDrag(
                startX: 375,
                startY: 420,
                translationX: -40,
                containerWidth: 393,
                containerHeight: 852,
                topSafeInset: 59,
                bottomSafeInset: 34
            )
        )
        let scrubbing = AVIRAGestureContext(isTimelineScrubbing: true)
        XCTAssertFalse(scrubbing.allowsEdgeDrawerGesture)
        XCTAssertTrue(normal.shouldCollapseDrawerOnDrag(translationX: 32))
        XCTAssertFalse(normal.shouldCollapseDrawerOnDrag(translationX: 10))
    }

    func testCreateWorkflowStageNavigationPreservesInput() {
        var create = AVIRACreateWorkflowState()
        XCTAssertFalse(create.canAdvance)
        XCTAssertFalse(create.advance())

        create.promptText = "Moody architectural shadow study"
        XCTAssertTrue(create.canAdvance)
        XCTAssertTrue(create.advance())
        XCTAssertEqual(create.currentStage, .style)
        XCTAssertTrue(create.completedStages.contains(.prompt))

        create.selectedPreset = .mono
        create.aspectRatio = .portrait
        XCTAssertTrue(create.advance())
        XCTAssertEqual(create.currentStage, .preview)

        // Return to completed prompt stage and verify state preserved
        XCTAssertTrue(create.selectStage(.prompt))
        XCTAssertEqual(create.currentStage, .prompt)
        XCTAssertEqual(create.promptText, "Moody architectural shadow study")
        XCTAssertEqual(create.selectedPreset, .mono)
        XCTAssertEqual(create.aspectRatio, .portrait)

        // Jump forward to completed stage
        XCTAssertTrue(create.selectStage(.style))
        XCTAssertEqual(create.currentStage, .style)
    }

    func testRenderQueueLifecycleAndEtaReliability() {
        var queue = AVIRARenderQueueState()
        let t0 = Date(timeIntervalSince1970: 1_000)
        let job = queue.enqueue(title: "Photo Export", mode: .photo, outputType: .photoJPEG, now: t0)
        XCTAssertEqual(queue.activeCount, 1)
        XCTAssertEqual(job.status, .pending)

        XCTAssertTrue(queue.markProcessing(id: job.id, progress: 0.02, now: t0))
        // Too early / low progress -> ETA must be nil
        XCTAssertNil(queue.jobs[0].estimatedSecondsRemaining(now: t0.addingTimeInterval(0.2)))

        XCTAssertTrue(queue.markProcessing(id: job.id, progress: 0.25, now: t0.addingTimeInterval(2.0)))
        let eta = queue.jobs[0].estimatedSecondsRemaining(now: t0.addingTimeInterval(2.0))
        XCTAssertNotNil(eta)
        XCTAssertEqual(eta ?? -1, 6.0, accuracy: 0.05)

        let outURL = URL(fileURLWithPath: "/tmp/AVIRA-Photo-Test.jpg")
        XCTAssertTrue(queue.markCompleted(id: job.id, outputURL: outURL, now: t0.addingTimeInterval(8.0)))
        XCTAssertEqual(queue.activeCount, 0)
        XCTAssertEqual(queue.completedCount, 1)
        XCTAssertEqual(queue.jobs[0].outputURL, outURL)

        // Cannot cancel or fail an already completed job
        XCTAssertFalse(queue.cancel(id: job.id))
        XCTAssertFalse(queue.markFailed(id: job.id, message: "late error"))

        // Fail and retry flow on second job
        let job2 = queue.enqueue(title: "Video Cut", mode: .video, outputType: .videoMP4, now: t0)
        XCTAssertTrue(queue.markProcessing(id: job2.id, progress: 0.4, now: t0))
        XCTAssertTrue(queue.markFailed(id: job2.id, message: "Disk full", now: t0))
        XCTAssertEqual(queue.jobs.first(where: { $0.id == job2.id })?.status, .failed)

        let retried = queue.retry(id: job2.id, now: t0.addingTimeInterval(5))
        XCTAssertEqual(retried?.status, .pending)
        XCTAssertNil(retried?.errorMessage)

        XCTAssertTrue(queue.cancel(id: job2.id))
        XCTAssertTrue(queue.removeCompleted(id: job.id))
        XCTAssertEqual(queue.completedCount, 0)
    }

    func testBrushCoordinateStabilityUnderZoomAndPan() {
        let originX = 20.0
        let originY = 100.0
        let width = 300.0
        let height = 200.0
        let zoom = 2.0
        let panX = 35.0
        let panY = -18.0

        let targetNorm = AVIRABrushPoint(x: 0.25, y: 0.75)
        let viewPt = AVIRABrushCoordinateMapper.normalizedImageToView(
            point: targetNorm,
            imageOriginX: originX,
            imageOriginY: originY,
            imageWidth: width,
            imageHeight: height,
            zoomScale: zoom,
            panOffsetX: panX,
            panOffsetY: panY
        )

        let roundTrip = AVIRABrushCoordinateMapper.viewToNormalizedImage(
            viewX: viewPt.x,
            viewY: viewPt.y,
            imageOriginX: originX,
            imageOriginY: originY,
            imageWidth: width,
            imageHeight: height,
            zoomScale: zoom,
            panOffsetX: panX,
            panOffsetY: panY
        )
        XCTAssertNotNil(roundTrip)
        XCTAssertEqual(roundTrip?.x ?? -1, targetNorm.x, accuracy: 0.0001)
        XCTAssertEqual(roundTrip?.y ?? -1, targetNorm.y, accuracy: 0.0001)

        // Mask undo/redo/clear
        var mask = AVIRABrushMaskState()
        let stroke = AVIRABrushStroke(points: [targetNorm], settings: .default)
        mask.addStroke(stroke)
        XCTAssertTrue(mask.canUndo)
        XCTAssertTrue(mask.undoStroke())
        XCTAssertTrue(mask.isEmpty)
        XCTAssertTrue(mask.redoStroke())
        XCTAssertEqual(mask.strokes.count, 1)
        mask.clearMask()
        XCTAssertTrue(mask.isEmpty)
        XCTAssertFalse(mask.canRedo)
    }

    func testAccessibilityAnnouncementsAndPillSnapshot() {
        var state = AVIRAEdgeNavigationState(activeMode: .wallpaper)
        state.expandDrawer()
        XCTAssertTrue(state.accessibilityStateAnnouncement.contains("Wallpaper"))
        XCTAssertTrue(state.accessibilityStateAnnouncement.contains("expanded"))

        let pill = AVIRAProjectPillSnapshot(
            projectID: "wall-1",
            title: "Midnight iPhone",
            mode: .wallpaper,
            metadataSummary: "iPhone · 1320×2868",
            saveState: .saved
        )
        XCTAssertTrue(pill.accessibilitySummary.contains("Midnight iPhone"))
        XCTAssertTrue(pill.accessibilitySummary.contains("Wallpaper"))
        XCTAssertTrue(pill.accessibilitySummary.contains("Saved"))
    }
}
