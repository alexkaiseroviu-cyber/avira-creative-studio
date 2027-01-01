import React
import AVFoundation
import UIKit

final class AVIRACompositionPlayerRegistry {
  static let shared = AVIRACompositionPlayerRegistry()
  private final class WeakViewBox { weak var view: AVIRACompositionPlayerView? }
  private var boxes: [String: WeakViewBox] = [:]

  func register(_ view: AVIRACompositionPlayerView, playerId: String) {
    guard !playerId.isEmpty else { return }
    boxes = boxes.filter { $0.value.view != nil }
    boxes[playerId] = WeakViewBox()
    boxes[playerId]?.view = view
  }
  func unregister(_ view: AVIRACompositionPlayerView, playerId: String) {
    guard !playerId.isEmpty, boxes[playerId]?.view === view else { return }
    boxes.removeValue(forKey: playerId)
  }
  func load(playerId: String, spec: [String: Any], module: AVIRAMediaCoreModule, completion: @escaping (Bool) -> Void) {
    DispatchQueue.main.async { [weak self, weak module] in
      guard let self, let module, let view = self.boxes[playerId]?.view else { completion(false); return }
      let token = view.beginLoading()
      module.loadCompositionPlayerItem(spec: spec) { [weak view] result in
        DispatchQueue.main.async {
          guard let view, view.isCurrentLoad(token) else { completion(false); return }
          switch result {
          case .success(let item): view.load(item: item, token: token); completion(true)
          case .failure(let error): view.reportLoadError(error); completion(false)
          }
        }
      }
    }
  }
  func setPlaying(playerId: String, playing: Bool) { DispatchQueue.main.async { self.boxes[playerId]?.view?.setPlaying(playing) } }
  func seek(playerId: String, timeUs: Double) { DispatchQueue.main.async { self.boxes[playerId]?.view?.seek(timeUs: timeUs) } }
  func setMuted(playerId: String, muted: Bool) { DispatchQueue.main.async { self.boxes[playerId]?.view?.setMuted(muted) } }
  func setRate(playerId: String, rate: Double) { DispatchQueue.main.async { self.boxes[playerId]?.view?.setRate(rate) } }
}

public final class AVIRACompositionPlayerView: UIView {
  @objc public var playerId: String = "" {
    didSet {
      if oldValue != playerId {
        requestToken = UUID()
        retainedItem = nil
        teardownObservers(); player.pause(); player.replaceCurrentItem(with: nil)
        AVIRACompositionPlayerRegistry.shared.unregister(self, playerId: oldValue)
        if !playerId.isEmpty { AVIRACompositionPlayerRegistry.shared.register(self, playerId: playerId) }
      }
    }
  }
  @objc public var playing: Bool = false { didSet { setPlaying(playing) } }
  @objc public var onPlaybackStatus: RCTDirectEventBlock?
  private let player = AVPlayer()
  private var playerLayer: AVPlayerLayer?
  private var timeObserver: Any?
  private var statusObservation: NSKeyValueObservation?
  private var endObserver: NSObjectProtocol?
  private var lifecycleObservers: [NSObjectProtocol] = []
  private var desiredPlaying = false
  private var retainedItem: AVPlayerItem?
  private var requestToken = UUID()

  public override init(frame: CGRect) { super.init(frame: frame); configurePlayerLayer() }
  public required init?(coder: NSCoder) { super.init(coder: coder); configurePlayerLayer() }
  private func configurePlayerLayer() {
    backgroundColor = .black; clipsToBounds = true
    let layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect; layer.backgroundColor = UIColor.black.cgColor
    self.layer.addSublayer(layer); playerLayer = layer
    lifecycleObservers = [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification].map { name in
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        self?.setPlaying(false)
      }
    }
  }
  public override func layoutSubviews() { super.layoutSubviews(); playerLayer?.frame = bounds }
  public override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      AVIRACompositionPlayerRegistry.shared.unregister(self, playerId: playerId)
      requestToken = UUID()
      teardownObservers(); player.pause(); player.replaceCurrentItem(with: nil)
    } else if !playerId.isEmpty {
      AVIRACompositionPlayerRegistry.shared.register(self, playerId: playerId)
      if let retainedItem {
        let token = beginLoading(retaining: retainedItem)
        load(item: retainedItem, token: token)
      }
    }
  }
  func beginLoading(retaining itemToRestore: AVPlayerItem? = nil) -> UUID {
    precondition(Thread.isMainThread)
    retainedItem = itemToRestore
    requestToken = UUID(); let token = requestToken
    teardownObservers(); player.pause(); player.replaceCurrentItem(with: nil)
    emitStatus(didJustFinish: false)
    return token
  }
  func isCurrentLoad(_ token: UUID) -> Bool { Thread.isMainThread && requestToken == token }
  func load(item: AVPlayerItem, token: UUID) {
    guard isCurrentLoad(token) else { return }
    retainedItem = item
    player.replaceCurrentItem(with: item)
    timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 250_000, timescale: 1_000_000), queue: .main) { [weak self] _ in self?.emitStatus(didJustFinish: false) }
    statusObservation = item.observe(\.status, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { [weak self] in
        guard let self, self.requestToken == token else { return }
        if item.status == .failed { self.reportLoadError(item.error ?? NSError(domain: "AVIRACompositionPlayer", code: 1, userInfo: [NSLocalizedDescriptionKey: "The player item failed to load."])) }
        else { self.emitStatus(didJustFinish: false) }
      }
    }
    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.emitStatus(didJustFinish: true) }
    if desiredPlaying { player.play(); player.rate = desiredRate }
    emitStatus(didJustFinish: false)
  }
  func reportLoadError(_ error: Error) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.reportLoadError(error) }; return }
    onPlaybackStatus?(["positionUs": 0, "durationUs": 0, "isPlaying": false, "didJustFinish": false, "error": error.localizedDescription])
  }
  func setPlaying(_ playing: Bool) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.setPlaying(playing) }; return }
    desiredPlaying = playing
    if playing { player.play(); player.rate = desiredRate } else { player.pause() }
    emitStatus(didJustFinish: false)
  }
  func setMuted(_ muted: Bool) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.setMuted(muted) }; return }
    player.volume = muted ? 0 : 1
    player.isMuted = muted
  }
  /// Retained playback rate. AVPlayer resets rate to 1.0 on play(), so the
  /// desired rate is stored here and re-applied in setPlaying/load.
  private(set) var desiredRate: Float = 1.0
  func setRate(_ rate: Double) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.setRate(rate) }; return }
    guard rate.isFinite, rate > 0 else { return }
    desiredRate = Float(rate)
    if desiredPlaying { player.rate = desiredRate }
  }
  func seek(timeUs: Double) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.seek(timeUs: timeUs) }; return }
    guard timeUs.isFinite, timeUs >= 0, timeUs < Double(Int64.max) else { return }
    player.seek(to: CMTime(value: Int64(timeUs.rounded(.towardZero)), timescale: 1_000_000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      DispatchQueue.main.async { [weak self] in self?.emitStatus(didJustFinish: false) }
    }
  }
  private func emitStatus(didJustFinish: Bool) {
    guard Thread.isMainThread else { DispatchQueue.main.async { [weak self] in self?.emitStatus(didJustFinish: didJustFinish) }; return }
    let position = CMTimeGetSeconds(player.currentTime())
    let duration = CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
    func microseconds(_ seconds: Double) -> Int64 {
      guard seconds.isFinite, seconds > 0 else { return 0 }
      let value = seconds * 1_000_000
      guard value < Double(Int64.max) else { return Int64.max }
      return Int64(value.rounded(.towardZero))
    }
    onPlaybackStatus?(["positionUs": microseconds(position),
                       "durationUs": microseconds(duration),
                       "isPlaying": player.timeControlStatus == .playing, "didJustFinish": didJustFinish])
  }
  private func teardownObservers() {
    if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
    statusObservation?.invalidate(); statusObservation = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
  }
  deinit {
    if let timeObserver { player.removeTimeObserver(timeObserver) }
    statusObservation?.invalidate()
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    lifecycleObservers.forEach(NotificationCenter.default.removeObserver)
    player.pause()
  }
}

@objc(AVIRACompositionPlayerViewManager)
final class AVIRACompositionPlayerViewManager: RCTViewManager {
  override func view() -> UIView! { AVIRACompositionPlayerView(frame: .zero) }
  override static func requiresMainQueueSetup() -> Bool { true }
}
