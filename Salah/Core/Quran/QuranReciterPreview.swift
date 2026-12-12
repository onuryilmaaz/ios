import AVFoundation

/// Okuyan listesindeki önizleme: Fatiha 1. ayeti seçilen okuyanla çalar, tekrar dokununca durur.
@Observable
final class QuranReciterPreview {
  static let shared = QuranReciterPreview()
  private(set) var playingID: String?
  private(set) var loadingID: String?
  @ObservationIgnored private var player: AVPlayer?
  @ObservationIgnored private var endObserver: NSObjectProtocol?
  @ObservationIgnored private var statusObservation: NSKeyValueObservation?

  func toggle(_ id: String) {
    if playingID == id || loadingID == id { stop(); return }
    stop()
    guard !DebugLaunch.isIsolated, let url = QuranAudioSequence.url(surah: 1, verse: 1, globalVerseID: 1, reciter: id) else { return }
    QuranAudioPlayer.shared.stop()
    AdhanPlayer.shared.stop()
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setActive(true)
    let item = AVPlayerItem(url: url)
    let audio = AVPlayer(playerItem: item)
    player = audio
    loadingID = id
    statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      let status = item.status
      Task { @MainActor in
        guard let self, self.loadingID == id || self.playingID == id else { return }
        if status == .readyToPlay { self.loadingID = nil; self.playingID = id; self.player?.play() }
        else if status == .failed { self.stop() }
      }
    }
    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
      Task { @MainActor in self?.stop() }
    }
  }

  func stop() {
    player?.pause()
    player = nil
    statusObservation = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    endObserver = nil
    playingID = nil
    loadingID = nil
  }
}
