import React
import AVFoundation
import UIKit

final class AVIRACompositionPlayerRegistry {
  static let shared = AVIRACompositionPlayerRegistry()
  private final class WeakViewBox { weak var view: AVIRACompositionPlayerView? }
  private var boxes: [String: WeakViewBox] = [:]
  func register(_ view: AVIRACompositionPlayerView, playerId: String) {
    let box = WeakViewBox(); box.view = view; boxes[playerId] = box
  }
  @discardableResult
  func load(playerId: String, spec: [String: Any], module: AVIRAMediaCoreModule) -> Bool {
    guard let view = boxes[playerId]?.view,
          let item = module.makeCompositionPlayerItem(spec: spec) as? AVPlayerItem else { return false }
    view.load(item: item); return true
  }
  func setPlaying(playerId: String, playing: Bool) { boxes[playerId]?.view?.setPlaying(playing) }
  func seek(playerId: String, timeUs: Double) { boxes[playerId]?.view?.seek(timeUs: timeUs) }
}

public final class AVIRACompositionPlayerView: UIView {
  @objc public var playerId: String = "" {
    didSet { if !playerId.isEmpty { AVIRACompositionPlayerRegistry.shared.register(self, playerId: playerId) } }
  }
  @objc public var playing: Bool = false { didSet { setPlaying(playing) } }
  @objc public var onPlaybackStatus: RCTDirectEventBlock?
  private let player = AVPlayer()
  private var playerLayer: AVPlayerLayer?
  private var timeObserver: Any?
  private var statusObservation: NSKeyValueObservation?
  private var endObserver: NSObjectProtocol?
  private var desiredPlaying = false

  public override init(frame: CGRect) { super.init(frame: frame); configurePlayerLayer() }
  public required init?(coder: NSCoder) { super.init(coder: coder); configurePlayerLayer() }
  private func configurePlayerLayer() {
    backgroundColor = .black; clipsToBounds = true
    let layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect; layer.backgroundColor = UIColor.black.cgColor
    self.layer.addSublayer(layer); playerLayer = layer
  }
  public override func layoutSubviews() { super.layoutSubviews(); playerLayer?.frame = bounds }
  func load(item: AVPlayerItem) {
    teardownObservers(); player.replaceCurrentItem(with: item)
    timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] _ in self?.emitStatus(didJustFinish: false) }
    statusObservation = item.observe(\.status, options: [.new]) { [weak self] _, _ in DispatchQueue.main.async { self?.emitStatus(didJustFinish: false) } }
    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.emitStatus(didJustFinish: true) }
    if desiredPlaying { player.play() }; emitStatus(didJustFinish: false)
  }
  func setPlaying(_ playing: Bool) {
    desiredPlaying = playing
    if playing { player.play() } else { player.pause() }
    emitStatus(didJustFinish: false)
  }
  func seek(timeUs: Double) {
    player.seek(to: CMTime(value: Int64(timeUs), timescale: 1_000_000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in self?.emitStatus(didJustFinish: false) }
  }
  private func emitStatus(didJustFinish: Bool) {
    let position = CMTimeGetSeconds(player.currentTime())
    let duration = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
    onPlaybackStatus?([
      "positionUs": position.isFinite ? Int64(position * 1_000_000) : 0,
      "durationUs": duration.isFinite ? Int64(duration * 1_000_000) : 0,
      "isPlaying": player.timeControlStatus == .playing,
      "didJustFinish": didJustFinish,
    ])
  }
  private func teardownObservers() {
    if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
    statusObservation?.invalidate(); statusObservation = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
  }
  deinit { teardownObservers(); player.pause() }
}

@objc(AVIRACompositionPlayerViewManager)
final class AVIRACompositionPlayerViewManager: RCTViewManager {
  override func view() -> UIView! { AVIRACompositionPlayerView(frame: .zero) }
  override static func requiresMainQueueSetup() -> Bool { false }
}
