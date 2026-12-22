import AVFoundation

/// Ayet sesleri global ayet kimliğiyle okunur; arama listesi sırayı değiştirmez.
@Observable
final class QuranAudioPlayer {
  static let shared = QuranAudioPlayer()
  enum State { case idle, loading, playing, paused }
  private(set) var state = State.idle
  private(set) var activeIndex = -1
  private(set) var position: Double = 0
  private(set) var duration: Double = 0
  private(set) var failed = false
  private(set) var reciter = QuranReadingStore.shared.reciter
  private(set) var verses: [Verse] = []
  var repeatMode = QuranRepeatMode.off
  private(set) var title = ""
  private(set) var segment: [Int] = []
  private(set) var cursor = 0
  private(set) var sleepMinutes = 0
  @ObservationIgnored private var sleepTask: Task<Void, Never>?

  func setSleep(_ minutes: Int) {
    sleepTask?.cancel()
    sleepMinutes = minutes
    if minutes == -1 {
      repeatMode = .off
      segment = []
    }
    guard minutes > 0 else { return }
    sleepTask = Task { @MainActor [weak self] in
      do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
      self?.stop()
    }
  }

  func playRange(first: Int, last: Int, times: Int) {
    let queue = Self.rangeQueue(first: first, last: last, times: times, count: verses.count)
    guard let start = queue.first else { return }
    if sleepMinutes == -1 { setSleep(0) }
    repeatMode = .off
    segment = queue
    cursor = 0
    startItem(index: start)
  }

  static func rangeQueue(first: Int, last: Int, times: Int, count: Int) -> [Int] {
    guard first >= 1, first <= last, last <= count, [3, 5, 10].contains(times) else { return [] }
    return (0..<times).flatMap { _ in (first - 1)..<last }
  }

  func step(_ delta: Int) {
    if segment.isEmpty { play(index: activeIndex + delta); return }
    guard segment.indices.contains(cursor + delta) else { return }
    cursor += delta
    startItem(index: segment[cursor])
  }

  func advanceRepeat() {
    if sleepMinutes == -1 { setSleep(0) }
    if !segment.isEmpty { segment = []; return }
    repeatMode = repeatMode.nextMode
  }
  /// Dizi kendiliğinden bitince (durdurulunca değil) çağrılır; mushaf sonraki sayfaya geçer.
  @ObservationIgnored var onFinish: (() -> Void)?
  @ObservationIgnored private var player: AVPlayer?
  @ObservationIgnored private var statusObservation: NSKeyValueObservation?
  @ObservationIgnored private var endObserver: NSObjectProtocol?
  @ObservationIgnored private var timeObserver: Any?
  @ObservationIgnored private var generation = 0

  var playlistID: String?

  func configure(_ verses: [Verse], title: String = "") {
    playlistID = nil
    self.title = title
    if self.verses.map(\.id) != verses.map(\.id) { stop(); repeatMode = .off }
    self.verses = verses
    onFinish = nil
  }
  func chooseReciter(_ id: String) {
    guard QuranReciters.isAllowed(id), reciter != id else { return }
    stop()
    reciter = id
    QuranReadingStore.shared.setReciter(id)
  }
  private(set) var speed: Float = 1
  func changeSpeed(_ value: Float) {
    speed = value
    if state == .playing { player?.rate = speed }
  }

  func toggle() {
    switch state {
    case .idle: play(index: 0)
    case .loading: break
    case .playing: player?.pause(); state = .paused
    case .paused: player?.playImmediately(atRate: speed); state = .playing
    }
  }
  func play(index: Int) {
    segment = []
    startItem(index: index)
  }

  private func startItem(index: Int) {
    guard verses.indices.contains(index), let remote = QuranAudioSequence.url(surah: verses[index].surah_id, verse: verses[index].verse_number, globalVerseID: verses[index].id, reciter: reciter) else { stop(); return }
    // İndirilmişse çevrimdışı çalar.
    let url = QuranDownloads.localFile(surah: verses[index].surah_id, globalVerseID: verses[index].id, reciter: reciter) ?? remote
    releaseItem()
    guard !DebugLaunch.isIsolated else { return }
    // Ezan ve Kur'an aynı ses oturumunda üst üste çalmasın.
    AdhanPlayer.shared.stop()
    activeIndex = index
    state = .loading
    let version = generation
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default)
      try session.setActive(true)
    } catch { failed = true; state = .idle; return }
    let item = AVPlayerItem(url: url)
    let audio = AVPlayer(playerItem: item)
    player = audio
    statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      let status = item.status.rawValue
      Task { @MainActor in
        guard let self, self.generation == version else { return }
        if status == AVPlayerItem.Status.readyToPlay.rawValue {
          self.duration = self.player?.currentItem?.duration.seconds.finiteOrZero ?? 0
          self.player?.playImmediately(atRate: self.speed)
          self.state = .playing
        } else if status == AVPlayerItem.Status.failed.rawValue {
          self.stop()
          self.failed = true
        }
      }
    }
    timeObserver = audio.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
      let seconds = time.seconds
      Task { @MainActor in
        guard let self, self.generation == version else { return }
        self.position = seconds.finiteOrZero
        self.duration = self.player?.currentItem?.duration.seconds.finiteOrZero ?? 0
      }
    }
    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.generation == version else { return }
        if !self.segment.isEmpty {
          if self.cursor + 1 < self.segment.count { self.step(1) } else { self.stop() }
          return
        }
        if let next = QuranAudioSequence.next(index: self.activeIndex, count: self.verses.count, repeatMode: self.repeatMode) { self.play(index: next) }
        else {
          self.stop()
          self.onFinish?()
        }
      }
    }
  }
  func seek(_ seconds: Double) {
    guard seconds.isFinite, duration > 0 else { return }
    position = min(duration, max(0, seconds))
    player?.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
  }
  func stop() {
    playlistID = nil
    setSleep(0)
    segment = []
    cursor = 0
    releaseItem()
  }

  private func releaseItem() {
    generation += 1
    player?.pause()
    if let timeObserver { player?.removeTimeObserver(timeObserver) }
    timeObserver = nil
    statusObservation = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    endObserver = nil
    player = nil
    activeIndex = -1
    position = 0
    duration = 0
    state = .idle
    failed = false
  }
}

private extension Double {
  var finiteOrZero: Double { isFinite ? max(0, self) : 0 }
}
