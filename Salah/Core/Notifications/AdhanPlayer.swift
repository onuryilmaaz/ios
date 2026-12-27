import AVFoundation
import AudioToolbox
import UIKit

enum AdhanTiming {
  static func allowed(key: String, preferences: NotificationPreferences, now: Date, lastKey: String?, lastDate: Date?) -> Bool {
    guard key != "gunes", preferences.adhanEnabled[key] == true, !preferences.vibrateOnly, !preferences.isMuted(at: now) else { return false }
    return key != lastKey || lastDate.map { now.timeIntervalSince($0) >= 90 } ?? true
  }

  static func next(days: [PrayerDay], now: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> (key: String, date: Date)? {
    var result: (key: String, date: Date)?
    for day in days {
      guard let base = NotificationPlan.parseDay(day.date, calendar: calendar) else { continue }
      for key in NotificationPreferences.prayers where key != "gunes" {
        guard let raw = day.times[key], let date = NotificationPlan.clock(raw, on: base, calendar: calendar), date > now else { continue }
        if result == nil || date < result!.date { result = (key, date) }
      }
    }
    return result
  }
}

/// Ezan sesi: uygulama açıkken de kapalıyken de bildirimin kısa ezanı (notif_ezan.caf). Açıkken sistem sesi olarak
/// çalınır; böylece bildirimle aynı zil/uyarı ses düzeyini kullanır ve sessiz anahtarına uyar. Yönetici testi
/// vaktin tam ezan dosyasını medya sesiyle (en çok `maxDuration`) dener.
@Observable
final class AdhanPlayer: NSObject, AVAudioPlayerDelegate {
  static let shared = AdhanPlayer()
  /// Bildirim sesiyle aynı üst sınır; tam ezan okunmaz.
  static let maxDuration: TimeInterval = 6
  static let fadeDuration: TimeInterval = 1
  private(set) var activePrayer: String?
  @ObservationIgnored private var player: AVAudioPlayer?
  @ObservationIgnored private var systemSound: SystemSoundID?
  @ObservationIgnored private var timer: Task<Void, Never>?
  @ObservationIgnored private var cutoff: Task<Void, Never>?
  @ObservationIgnored private var lastKey: String?
  @ObservationIgnored private var lastDate: Date?
  @ObservationIgnored private var days: [PrayerDay] = []
  @ObservationIgnored private var isActive = false
  @ObservationIgnored private var pendingTap: (key: String, receivedAt: Date)?
  @ObservationIgnored private lazy var window = OverlayWindow(level: .init(rawValue: UIWindow.Level.alert.rawValue - 1)) { AdhanOverlay() }

  func activate() async {
    isActive = true
    guard !DebugLaunch.isIsolated else { return }
    if let tap = pendingTap {
      pendingTap = nil
      if Date().timeIntervalSince(tap.receivedAt) < 30 { _ = play(tap.key) }
    }
    let district = Locations.selectedDistrictId
    let fetched = await PrayerTimesService.upcomingDays(districtId: district)
    guard isActive, district == Locations.selectedDistrictId else { return }
    days = fetched
    scheduleNext()
  }

  func deactivate() {
    isActive = false
    timer?.cancel()
    timer = nil
    stop()
  }

  func receiveTap(_ key: String) {
    if isActive { _ = play(key) }
    else { pendingTap = (key, Date()) }
  }

  @discardableResult
  func play(_ key: String, test: Bool = false) -> Bool {
    let now = Date()
    // Timer ve bildirim aynı anda geldiyse ikinci çağrı da 'ses çalıyor' görsün.
    if activePrayer == key, player?.isPlaying == true || systemSound != nil { return true }
    guard test || (isActive && AdhanTiming.allowed(key: key, preferences: NotificationStore.shared.preferences,
      now: now, lastKey: lastKey, lastDate: lastDate)) else { return false }
    guard key != "gunes", NotificationPreferences.prayers.contains(key) else { return false }
    if !test { return playShort(key, now: now) }
    guard let url = Bundle.main.url(forResource: key, withExtension: "mp3", subdirectory: "audio") else { return false }
    stop()
    QuranAudioPlayer.shared.stop()
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .default, options: [.duckOthers])
      try session.setActive(true)
      let audio = try AVAudioPlayer(contentsOf: url)
      audio.delegate = self
      // Ses oturumu yeni açıldığında ilk hece kaybolmasın: hazırlanıp kısa bir gecikmeyle başlar.
      audio.prepareToPlay()
      guard audio.play(atTime: audio.deviceCurrentTime + 0.3) else { stop(); return false }
      player = audio
      activePrayer = key
      lastKey = key
      lastDate = now
      window.show()
      limit(audio)
      return true
    } catch {
      stop()
      return false
    }
  }

  /// Bildirimin kısa ezanı, sistem sesi olarak (zil/uyarı ses düzeyi, sessiz anahtarına uyar).
  private func playShort(_ key: String, now: Date) -> Bool {
    guard let url = Bundle.main.url(forResource: AdhanSound.name(key), withExtension: "caf") else { return false }
    stop()
    QuranAudioPlayer.shared.stop()
    var id: SystemSoundID = 0
    guard AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError else { return false }
    systemSound = id
    activePrayer = key
    lastKey = key
    lastDate = now
    window.show()
    // Sistem bu bloğu arka plan kuyruğunda çağırır; @Sendable olmazsa MainActor sayılır ve uygulama çöker.
    let soundID = id
    AudioServicesPlaySystemSoundWithCompletion(soundID) { @Sendable [weak self] in
      Task { @MainActor in
        guard let self, self.systemSound == soundID else { return }
        self.stop()
      }
    }
    return true
  }

  func stop() {
    if let id = systemSound {
      systemSound = nil
      AudioServicesDisposeSystemSoundID(id)
    }
    cutoff?.cancel()
    cutoff = nil
    let hadPlayer = player != nil
    player?.stop()
    player = nil
    activePrayer = nil
    window.hide()
    // Foreground ezan yokken Kur'an'ın arka plan ses oturumunu kapatma.
    if hadPlayer { try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation]) }
  }

  /// Ses dosyası uzunsa `maxDuration` dolmadan kısar ve durdurur.
  private func limit(_ audio: AVAudioPlayer) {
    guard audio.duration > Self.maxDuration else { return }
    let id = ObjectIdentifier(audio)
    cutoff = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(Self.maxDuration - Self.fadeDuration)) } catch { return }
      audio.setVolume(0, fadeDuration: Self.fadeDuration)
      do { try await Task.sleep(for: .seconds(Self.fadeDuration)) } catch { return }
      guard let self, self.player.map({ ObjectIdentifier($0) }) == id else { return }
      self.stop()
    }
  }

  private func scheduleNext() {
    timer?.cancel()
    guard isActive, let next = AdhanTiming.next(days: days, now: Date(), calendar: PrayerZone.calendar) else { return }
    timer = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(max(0, next.date.timeIntervalSinceNow))) }
      catch { return }
      guard let self, self.isActive else { return }
      _ = self.play(next.key)
      self.scheduleNext()
    }
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    let finishedID = ObjectIdentifier(player)
    Task { @MainActor in
      // Geç gelen eski oynatıcı callback'i yeni ezanı durdurmasın.
      if self.player.map({ ObjectIdentifier($0) }) == finishedID { self.stop() }
    }
  }

  #if DEBUG
  func preview() { activePrayer = "ogle"; window.show() }
  #endif
}

/// Vakit ezanı sesi: her vaktin kendi ezanından 6 saniyelik kesit (aynı ses düzeyine getirilmiş). Vakit dışı
/// (test, alarm önizlemesi) genel `notif_ezan`.
enum AdhanSound {
  static let prayers = ["imsak", "ogle", "ikindi", "aksam", "yatsi"]

  static func name(_ prayerKey: String?) -> String {
    guard let key = prayerKey, prayers.contains(key) else { return "notif_ezan" }
    return "notif_ezan_\(key)"
  }
}
