import Foundation
import WatchConnectivity

/// iPhone tarafı: Apple Watch'a durum paketi gönderir. Saat yalnız tesbihat sayımını geri yollar
/// (`transferUserInfo`, bağlantı yoksa kuyrukta bekler); vakit ve ayarlar tek yönlüdür.
/// Eşleşmiş saat yoksa ya da WatchConnectivity desteklenmiyorsa hiçbir etkisi yoktur.
///
/// Akış: vakit önbelleği / dil / renk değişince ya da uygulama öne gelince `push()`
/// -> `WatchStateBuilder.build` -> `updateApplicationContext(["state": JSON])`.
@MainActor
final class WatchBridge: NSObject {
  static let shared = WatchBridge()

  private var session: WCSession?
  private var lastSent: WatchState?
  private var lastDhikr: WatchDhikrSnapshot?
  private var lastWatermark: Data?
  private var lastWatermarkStyle: String?
  private var pushTask: Task<Void, Never>?

  private override init() { super.init() }

  /// Açılışta bir kez.
  func activate() {
    guard !DebugLaunch.isIsolated, session == nil, WCSession.isSupported() else { return }
    let s = WCSession.default
    s.delegate = self
    session = s
    s.activate()
  }

  /// Durum değişti. Kısa bir bekleme art arda tetikleyenleri (takip, vakit, renk) tek gönderime indirir.
  /// - Parameter force: Aynı içerik olsa da yeniden gönder (öne gelişte).
  func push(force: Bool = false) {
    guard session != nil else { return }
    pushTask?.cancel()
    pushTask = Task {
      try? await Task.sleep(for: .milliseconds(force ? 0 : 400))
      guard !Task.isCancelled else { return }
      send(force: force)
    }
  }

  private func send(force: Bool) {
    guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
    let state = WatchStateBuilder.build()
    let dhikr = DhikrStore.shared.watchSnapshot()
    // Dernek filigranı: gri tonlamalı 160 px PNG; kapalıysa ya da üyelik bittiyse anahtar hiç gönderilmez (saat siler).
    // `watchSquare` ayarının biçimi PNG'ye pişirilir; opaklık ve boyut ayrı gider, saat çizerken uygular.
    let source = OrgLogoShared.watermarkSource(surface: .watchSquare, dark: true)
    let watermark = source.flatMap { OrgLogoSync.watchWatermarkPNG($0) }
    let style = watermark == nil ? nil : source.map { "\($0.look.opacity)|\($0.look.size.rawValue)" }
    if !force, let lastSent, lastSent.sameContent(as: state), lastDhikr == dhikr, lastWatermark == watermark, lastWatermarkStyle == style { return }
    guard let data = WatchState.encode(state) else { return }
    var context: [String: Any] = ["state": data]
    if let dhikrData = WatchDhikrSync.encode(dhikr) { context["dhikr"] = dhikrData }
    if let watermark, let look = source?.look {
      context["watermark"] = watermark
      context["watermarkOpacity"] = look.opacity
      context["watermarkSize"] = look.size.rawValue
    }
    do {
      try session.updateApplicationContext(context)
      lastSent = state
      lastDhikr = dhikr
      lastWatermark = watermark
      lastWatermarkStyle = style
    } catch {
      // Eşleşme ya da oturum hazır değil: sonraki tetikleyicide yeniden denenir.
    }
  }
}

extension WatchBridge: WCSessionDelegate {
  nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
    guard activationState == .activated else { return }
    Task { @MainActor in WatchBridge.shared.push(force: true) }
  }

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  /// Saatin tesbihat sayımı (artış + ilerleme); uygulama kapalıyken de iletilir.
  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    guard let data = userInfo["dhikr"] as? Data, let delta = WatchDhikrSync.decode(WatchDhikrDelta.self, data) else { return }
    Task { @MainActor in DhikrStore.shared.applyWatch(delta) }
  }

  nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
    Task { @MainActor in WatchBridge.shared.push(force: true) }
  }
}

/// Telefonun mevcut durumundan saat paketi üretir.
@MainActor
enum WatchStateBuilder {
  static func days() -> [WatchState.Day] {
    PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId).prefix(31).compactMap { d -> WatchState.Day? in
      guard let day = d.localDay else { return nil }
      return WatchState.Day(
        date: PrayerZone.dayKey(day), imsak: d.times.imsak, gunes: d.times.gunes, ogle: d.times.ogle,
        ikindi: d.times.ikindi, aksam: d.times.aksam, yatsi: d.times.yatsi)
    }
  }

  /// Telefondaki Ramazan kipi ve penceresi (`RamadanMode.isOn`, `RamadanSchedule.window`).
  static func ramadan(_ now: Date) -> WatchState.Ramadan {
    let window = RamadanSchedule.window(ReligiousCalendarService.cached(), now: now)
    return .init(active: RamadanMode.shared.isOn(now: now), start: PrayerZone.dayKey(window.start), end: PrayerZone.dayKey(window.last))
  }

  static func build(now: Date = Date()) -> WatchState {
    let store = AppColorStore.shared
    return WatchState(
      language: Localizer.shared.language.rawValue,
      appColor: .init(preset: store.current.rawValue, custom: store.customHex),
      district: Locations.selectedDisplayName,
      timeZone: PrayerZone.zone.identifier,
      days: days(),
      ramadan: ramadan(now),
      qibla: QiblaPlace.current(),
      use12h: TimeFormatStore.shared.twelve,
      updatedAt: Int(now.timeIntervalSince1970 * 1000))
  }
}
