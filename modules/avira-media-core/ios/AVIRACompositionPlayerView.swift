import ExpoModulesCore
import AVFoundation
import UIKit

/// Registry connecting module functions (compositionPlayerLoad / Play /
/// Seek) to mounted composition player views by playerId. Views are held
/// weakly: a load for an unmounted id returns false so the TS layer can
/// report preview unavailable instead of pretending.
final class AVIRACompositionPlayerRegistry {
  static let shared = AVIRACompositionPlayerRegistry()

  private final class WeakViewBox {
    weak var view: AVIRACompositionPlayerView?
  }

  private var boxes: [String: WeakViewBox] = [:]

  func register(_ view: AVIRACompositionPlayerView, playerId: String) {
    let box = WeakViewBox()
    box.view = view
    boxes[playerId] = box
  }

  @discardableResult
  func load(playerId: String, spec: [String: Any], module: AVIRAMediaCoreModule) -> Bool {
    guard let view = boxes[playerId]?.view,
          let item = module.makeCompositionPlayerItem(spec: spec) as? AVPlayerItem else {
      return false
    }
    view.load(item: item)
    return true
  }

  func setPlaying(playerId: String, playing: Bool) {
    boxes[playerId]?.view?.setPlaying(playing)
  }

  func seek(playerId: String, timeUs: Double) {
    boxes[playerId]?.view?.seek(timeUs: timeUs)
  }
}

/// Composition preview player: an AVPlayer driven by an AVPlayerItem
/// built from the compiled timeline spec (AVMutableComposition + audio
/// mix), so multitrack audio and sequential/multi-clip video preview
/// from ONE clock — replacing the editor's separate video/audio players
/// and drift correction on iOS. Preview uses the platform compositor;
/// export applies the full layer-instruction transform stack.
public final class AVIRACompositionPlayerView: ExpoView {
  public var playerId: String = ""
  let onPlaybackStatus = EventDispatcher()

  private let player = AVPlayer()
  private var playerLayer: AVPlayerLayer?
  private var timeObserver: Any?
  private var statusObservation: NSKeyValueObservation?
  private var endObserver: NSObjectProtocol?
  private var desiredPlaying = false

  public required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    backgroundColor = .black
    clipsToBounds = true
    let layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect
    layer.backgroundColor = UIColor.black.cgColor
    self.layer.addSublayer(layer)
    playerLayer = layer
  }

  public override func layoutSubviews() {
    super.layoutSubviews()
    playerLayer?.frame = bounds
  }

  func load(item: AVPlayerItem) {
    teardownObservers()
    player.replaceCurrentItem(with: item)
    timeObserver = player.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 4),
      queue: .main
    ) { [weak self] _ in
      self?.emitStatus(didJustFinish: false)
    }
    statusObservation = item.observe(\.status, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { self?.emitStatus(didJustFinish: false) }
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      self?.emitStatus(didJustFinish: true)
    }
    if desiredPlaying {
      player.play()
    }
    emitStatus(didJustFinish: false)
  }

  func setPlaying(_ playing: Bool) {
    desiredPlaying = playing
    if playing {
      player.play()
    } else {
      player.pause()
    }
    emitStatus(didJustFinish: false)
  }

  func seek(timeUs: Double) {
    player.seek(
      to: CMTime(value: Int64(timeUs), timescale: 1_000_000),
      toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { [weak self] _ in
      self?.emitStatus(didJustFinish: false)
    }
  }

  private func emitStatus(didJustFinish: Bool) {
    let positionSeconds = CMTimeGetSeconds(player.currentTime())
    let durationSeconds = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
    onPlaybackStatus([
      "positionUs": positionSeconds.isFinite ? Int64(positionSeconds * 1_000_000) : 0,
      "durationUs": durationSeconds.isFinite ? Int64(durationSeconds * 1_000_000) : 0,
      "isPlaying": player.timeControlStatus == .playing,
      "didJustFinish": didJustFinish,
    ])
  }

  private func teardownObservers() {
    if let timeObserver {
      player.removeTimeObserver(timeObserver)
      self.timeObserver = nil
    }
    statusObservation?.invalidate()
    statusObservation = nil
    if let endObserver {
      NotificationCenter.default.removeObserver(endObserver)
      self.endObserver = nil
    }
  }

  deinit {
    teardownObservers()
    player.pause()
  }
}
