import Foundation
import Observation
import SwiftUI
import UIKit
import WatchConnectivity
import WidgetKit

/// Saatin durumu: telefondan gelen son paket (kalıcı). Vakitler yalnız gösterilir; telefona yalnız tesbihat sayımı gider.
@MainActor
@Observable
final class WatchModel {
  private(set) var state: WatchState?
  /// Dernek filigranı (telefondan gelen gri tonlamalı logo); kapalıysa ya da üyelik yoksa nil.
  private(set) var watermark: UIImage? = WatchStore.loadWatermark().flatMap { UIImage(data: $0) }
  private(set) var watermarkOpacity = WatchStore.loadWatermarkOpacity()
  private(set) var watermarkWidthFraction = WatchStore.loadWatermarkWidthFraction()

  /// DEBUG: `-SalahWatchNow HH:mm` ile sahte saat (gerçek saate göre fark).
  private(set) var clockOffset: TimeInterval = 0
  /// "Vakit girince titret" anahtarı (varsayılan kapalı).
  private(set) var vibrate = UserDefaults.standard.bool(forKey: "salah_watch_vibrate")
  @ObservationIgnored private let client = WatchConnectivityClient()
  let tasbih = WatchTasbihModel()

  init() {
    UserDefaults.standard.removeObject(forKey: "salah_watch_tasbih")
    #if DEBUG
    if UserDefaults.standard.bool(forKey: "SalahWatchSample") {
      // `-SalahWatchRamadan iftar|sahur` verilip saat verilmediyse o duruma uygun saat.
      let ud = UserDefaults.standard
      let fake = ud.string(forKey: "SalahWatchNow") ?? (ud.string(forKey: "SalahWatchRamadan").map { $0 == "sahur" ? "03:00" : "14:00" })
      if let hhmm = fake { clockOffset = timeOn(hhmm, Date()).timeIntervalSince(Date()) }
      let sample = WatchSample.make(now: Date().addingTimeInterval(clockOffset))
      state = sample
      WL.languageOverride = sample.language
      WL.hour12Override = sample.use12h
      tasbih.applyDebugLaunch()
      return
    }
    #endif
    state = WatchStore.loadState()
    WL.languageOverride = state?.language ?? Self.systemLanguage
    WL.hour12Override = state?.use12h
    client.onState = { [weak self] data in self?.receive(data) }
    client.onWatermark = { [weak self] data, opacity, size in self?.receiveWatermark(data, opacity: opacity, size: size) }
    client.onDhikr = { [weak self] data in self?.tasbih.receive(data) }
    client.onActivated = { [weak self] in self?.tasbih.flush() }
    tasbih.send = { [client] data in client.sendDhikr(data) }
    client.activate()
    refreshNotifications()
  }

  func setVibrate(_ on: Bool) {
    vibrate = on
    UserDefaults.standard.set(on, forKey: "salah_watch_vibrate")
    refreshNotifications()
  }

  /// Anahtar ya da paket değişince 7 günlük yerel bildirim planı yenilenir.
  func refreshNotifications() {
    let (state, on) = (state, vibrate)
    Task { await WatchNotifier.refresh(state: state, enabled: on) }
  }

  private static var systemLanguage: String {
    let code = Locale.current.language.languageCode?.identifier ?? "tr"
    return WL.languages.contains(code) ? code : "en"
  }

  var theme: WatchTheme { WatchTheme(state?.appColor) }
  var isRTL: Bool { WatchLogic.isRTL(state?.language ?? WL.lang) }

  /// Ekranın saati (üretimde gerçek saat; DEBUG örnek kipinde kaydırılmış olabilir).
  func shifted(_ date: Date) -> Date { date.addingTimeInterval(clockOffset) }

  func receiveWatermark(_ data: Data?, opacity: Double?, size: String?) {
    let imageChanged = data != WatchStore.loadWatermark()
    // Eski sürüm telefondan değer gelmezse opaklık 0.22, boyut m.
    let styleChanged = opacity != WatchStore.defaults.object(forKey: "salah_watch_org_watermark_opacity") as? Double
      || size != WatchStore.defaults.string(forKey: "salah_watch_org_watermark_size")
    guard imageChanged || styleChanged else { return }
    WatchStore.saveWatermark(data)
    if data != nil { WatchStore.saveWatermarkStyle(opacity: opacity, size: size) }
    watermark = data.flatMap { UIImage(data: $0) }
    watermarkOpacity = WatchStore.loadWatermarkOpacity()
    watermarkWidthFraction = WatchStore.loadWatermarkWidthFraction()
    WidgetCenter.shared.reloadAllTimelines()
  }

  func receive(_ data: Data) {
    guard let new = WatchState.decode(data) else { return }
    // Eski paket yenisinin üstüne yazmasın.
    if let state, new.updatedAt < state.updatedAt { return }
    state = new
    new.applyPrayerZone()
    WL.languageOverride = new.language
    WL.hour12Override = new.use12h
    WatchStore.saveState(new)
    WidgetCenter.shared.reloadAllTimelines()
    refreshNotifications()
  }
}

extension View {
  /// Dernek filigranı: ekranın tamamına göre ortalanır (güvenli alan dahil), içeriğin arkasında, ambient'te yok.
  /// Genişlik ekranın `watermarkWidthFraction`'ı; sayaç/pusula/çember dairesine kırpılmaz.
  func watchOrgWatermark(_ model: WatchModel, ambient: Bool) -> some View {
    background {
      if let mark = model.watermark, !ambient {
        OrgWatermark(image: mark, style: .center(widthFraction: model.watermarkWidthFraction), treatment: .none, opacity: model.watermarkOpacity)
          .ignoresSafeArea()
          .allowsHitTesting(false)
      }
    }
  }
}
