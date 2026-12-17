import Foundation
import AVFoundation

#if canImport(AVAudioSession)
import AVAudioSession
#endif

/// Snapshot of the playback engine state, published to the SwiftUI layer.
public struct AVIRAPlaybackState: Equatable, Sendable {
    public var isPrepared: Bool = false
    public var isPlaying: Bool = false
    public var isBuffering: Bool = false
    public var isScrubbing: Bool = false
    public var currentTimeUs: Int64 = 0
    public var durationUs: Int64 = 0
    public var activeClipIDs: [String] = []
    public var reachedEnd: Bool = false

    public init() {}
}

public enum AVIRAPlaybackError: Error, Equatable, Sendable {
    case notPrepared
    case compositionFailed(String)
    case itemFailed(String)
    case seekOutsideTimeline
}

/// Timeline-driven AVFoundation playback engine.
///
/// The engine owns a single `AVPlayer`, builds its item from the existing
/// AVIRA timeline document through `AVIRATimelineComposer`, and publishes
/// main-actor state updates. Design rules enforced here and covered by tests:
///
/// - All media preparation happens off the main actor; the main actor only
///   receives the finished `AVPlayerItem`.
/// - Rapid play/pause/seek/scrub sequences are safe: commands are serialized
///   on the main actor and stale asynchronous results are discarded via a
///   generation token.
/// - Observers (periodic time observer, KVO, end-of-item notification) are
///   removed in `shutdown()` and on deallocation.
/// - Missing or invalid sources surface as errors without corrupting state;
///   reloading a document preserves the playhead.
@MainActor
public final class AVIRAPlaybackEngine {

    public private(set) var state = AVIRAPlaybackState()
    public var onStateChange: (@MainActor (AVIRAPlaybackState) -> Void)?
    public var onError: (@MainActor (AVIRAPlaybackError) -> Void)?

    private let player = AVPlayer()
    private var item: AVPlayerItem?
    private var document: AVIRATimelineDocument?
    private var timeObserverToken: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var endObserverToken: (any NSObjectProtocol)?
    private var interruptionObserverToken: (any NSObjectProtocol)?
    private var generation = UUID()
    private var wasPlayingBeforeScrub = false

    /// The underlying player, for host layers (AVPlayerLayer) owned by the UI.
    public var playerForRendering: AVPlayer { player }

    public init() {
        player.actionAtItemEnd = .pause
        #if canImport(AVAudioSession)
        interruptionObserverToken = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if rawType == AVAudioSession.InterruptionType.began.rawValue {
                Task { @MainActor in
                    self.pause()
                }
            }
        }
        #endif
    }

    deinit {
        if let timeObserverToken {
            player.removeTimeObserver(timeObserverToken)
        }
        if let endObserverToken {
            NotificationCenter.default.removeObserver(endObserverToken)
        }
        if let interruptionObserverToken {
            NotificationCenter.default.removeObserver(interruptionObserverToken)
        }
        itemStatusObservation?.invalidate()
        player.pause()
    }

    /// Builds a composition plan for the document off the main actor and swaps
    /// in the resulting item. Any previously loaded item is torn down first.
    /// `preservePlayheadUs` keeps the transport position across reloads.
    public func load(
        document: AVIRATimelineDocument,
        resolver: any AVIRAMediaSourceResolving,
        preservePlayheadUs: Int64 = 0
    ) async {
        generation = UUID()
        let loadedGeneration = generation
        teardownItem()
        self.document = document
        state = AVIRAPlaybackState()
        state.durationUs = AVIRATimelineMath.totalDurationUs(of: document)

        let plan: AVIRACompositionPlan?
        do {
            plan = try await AVIRATimelineComposer.makePlan(document: document, resolver: resolver)
        } catch let error as AVIRACompositionError {
            let message: String
            switch error {
            case .noPlayableClips:
                message = "This timeline has no playable media yet."
            case .missingSources:
                message = "One or more media sources are missing from this device."
            }
            emitError(.compositionFailed(message))
            publish()
            return
        } catch {
            emitError(.compositionFailed(error.localizedDescription))
            publish()
            return
        }
        guard generation == loadedGeneration else { return }

        let newItem = AVPlayerItem(asset: plan.composition)
        if let videoComposition = plan.videoComposition {
            newItem.videoComposition = videoComposition
        }
        attach(item: newItem, playheadUs: preservePlayheadUs, diagnostics: plan.diagnostics)
        state.isPrepared = true
        publish()
    }

    private func attach(item newItem: AVPlayerItem, playheadUs: Int64, diagnostics: [AVIRAPipelineDiagnostic]) {
        item = newItem
        itemStatusObservation = newItem.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                self?.handleItemStatus(observedItem)
            }
        }
        endObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: newItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackEnded()
            }
        }
        player.replaceCurrentItem(with: newItem)
        installPeriodicObserverIfNeeded()
        let clamped = AVIRATimelineMath.clampedSeekTarget(playheadUs, durationUs: state.durationUs)
        if clamped > 0 {
            Task { @MainActor in
                await self.seek(toUs: clamped)
            }
        }
        for diagnostic in diagnostics where diagnostic.severity == .warning {
            // Surfaced through diagnostics; kept out of playback state.
            _ = diagnostic
        }
    }

    private var periodicObserverInstalled = false

    private func installPeriodicObserverIfNeeded() {
        guard !periodicObserverInstalled else { return }
        periodicObserverInstalled = true
        let interval = CMTime(value: 1, timescale: 30)
        timeObserverToken = player.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.handleTimeChanged(time)
            }
        }
    }

    // MARK: Commands

    public func play() {
        guard item != nil, state.isPrepared else {
            emitError(.notPrepared)
            return
        }
        if state.reachedEnd {
            state.reachedEnd = false
            Task { @MainActor in
                await self.seek(toUs: 0)
                self.player.play()
            }
            state.isPlaying = true
            publish()
            return
        }
        player.play()
        state.isPlaying = true
        publish()
    }

    public func pause() {
        player.pause()
        state.isPlaying = false
        publish()
    }

    public func togglePlayPause() {
        state.isPlaying ? pause() : play()
    }

    public func setRate(_ rate: Float) {
        let clamped = min(max(rate, 0.25), 4)
        if state.isPlaying {
            player.rate = clamped
        }
    }

    /// Precise seek. Errors when the target sits outside the timeline.
    public func seek(toUs: Int64) async {
        guard item != nil, state.isPrepared else {
            emitError(.notPrepared)
            return
        }
        guard toUs >= 0, toUs <= state.durationUs else {
            emitError(.seekOutsideTimeline)
            return
        }
        state.reachedEnd = false
        state.currentTimeUs = toUs
        publish()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.seek(
                to: CMTime(value: CMTimeValue(toUs), timescale: 1_000_000),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    _ = self
                    continuation.resume()
                }
            }
        }
    }

    /// Marks the transport as scrubbing: playback pauses without losing its
    /// playing state so it can resume after the scrub ends.
    public func beginScrub() {
        guard item != nil else { return }
        wasPlayingBeforeScrub = state.isPlaying
        if state.isPlaying {
            player.pause()
        }
        state.isScrubbing = true
        publish()
    }

    /// Moves the playhead during an active scrub without precise-tolerance work.
    public func scrub(toUs: Int64) {
        guard item != nil, state.isScrubbing else { return }
        let clamped = AVIRATimelineMath.clampedSeekTarget(toUs, durationUs: state.durationUs)
        state.reachedEnd = false
        state.currentTimeUs = clamped
        player.seek(
            to: CMTime(value: CMTimeValue(clamped), timescale: 1_000_000),
            toleranceBefore: .positiveInfinity,
            toleranceAfter: .positiveInfinity
        )
        publish()
    }

    /// Ends a scrub with a precise seek and resumes playback if it was active.
    public func endScrub() async {
        guard state.isScrubbing else { return }
        state.isScrubbing = false
        await seek(toUs: state.currentTimeUs)
        if wasPlayingBeforeScrub {
            player.play()
            state.isPlaying = true
        }
        publish()
    }

    /// Explicit lifecycle teardown: stops playback and removes every observer.
    public func shutdown() {
        player.pause()
        teardownItem()
        document = nil
        state = AVIRAPlaybackState()
        publish()
    }

    private func teardownItem() {
        if let timeObserverToken {
            player.removeTimeObserver(timeObserverToken)
            self.timeObserverToken = nil
            periodicObserverInstalled = false
        }
        if let endObserverToken {
            NotificationCenter.default.removeObserver(endObserverToken)
            self.endObserverToken = nil
        }
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        player.replaceCurrentItem(with: nil)
        item = nil
    }

    // MARK: Main-actor event handling

    private func handleTimeChanged(_ time: CMTime) {
        guard item != nil, state.isPrepared else { return }
        let microseconds = Int64((time.seconds * 1_000_000).rounded())
        let clamped = AVIRATimelineMath.clampedSeekTarget(microseconds, durationUs: state.durationUs)
        state.currentTimeUs = clamped
        state.isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if clamped != microseconds {
            // Media ran past the computed timeline end (rounding): treat as end.
            state.reachedEnd = true
            state.isPlaying = false
        }
        if let document {
            state.activeClipIDs = AVIRATimelineMath.activeClipIDs(at: clamped, in: document)
        }
        publish()
    }

    private func handlePlaybackEnded() {
        state.currentTimeUs = state.durationUs
        state.isPlaying = false
        state.reachedEnd = true
        if let document {
            state.activeClipIDs = AVIRATimelineMath.activeClipIDs(at: state.durationUs, in: document)
        }
        publish()
    }

    private func handleItemStatus(_ observedItem: AVPlayerItem) {
        guard observedItem === item else { return }
        switch observedItem.status {
        case .failed:
            let message = observedItem.error?.localizedDescription ?? "The media could not be prepared."
            state.isPlaying = false
            state.isPrepared = false
            emitError(.itemFailed(message))
            publish()
        case .readyToPlay:
            state.isBuffering = false
            publish()
        default:
            break
        }
    }

    private func emitError(_ error: AVIRAPlaybackError) {
        onError?(error)
    }

    private func publish() {
        onStateChange?(state)
    }
}
