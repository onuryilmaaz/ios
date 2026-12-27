import Foundation
import Observation

/// Ayarlar > Saat biçimi (`@salah_time_format_v1`: auto | 24 | 12; Android ile aynı).
/// Çözülmüş değer widget'lara App Group'tan, saate durum paketiyle gider.
@Observable
final class TimeFormatStore {
  static let shared = TimeFormatStore()
  static let key = "@salah_time_format_v1"

  enum Preference: String, CaseIterable { case auto, h24 = "24", h12 = "12" }

  private(set) var preference: Preference
  private(set) var twelve: Bool

  private init() {
    let saved = LocalStore.string(Self.key).flatMap(Preference.init(rawValue:)) ?? .auto
    preference = saved
    twelve = ClockText.uses12Hour(preference: saved.rawValue, device: ClockText.deviceUses12Hour())
  }

  func set(_ value: Preference) {
    preference = value
    LocalStore.set(value.rawValue, for: Self.key)
    refresh()
  }

  /// Cihazın saat ayarı değişmiş olabilir: açılışta ve her öne gelişte. Değiştiyse widget, saat ve bildirimler yenilenir.
  func refresh() {
    let value = ClockText.uses12Hour(preference: preference.rawValue, device: ClockText.deviceUses12Hour())
    let changed = value != twelve
    twelve = value
    WidgetBridge.setTimeFormat(twelve: value)
    guard changed, !DebugLaunch.isIsolated else { return }
    WatchBridge.shared.push()
    Task { await NotificationStore.shared.reschedule(force: true) }
    Task { await LiveActivityStarter.shared.send() }
  }
}

/// "HH:mm" → seçili biçimde görünen saat. Dar yerlerde `marker: false`.
func clockText(_ hhmm: String, marker: Bool = true) -> String {
  ClockText.format(hhmm, twelve: TimeFormatStore.shared.twelve, language: Localizer.shared.language.rawValue, marker: marker)
}

/// Anın saati; `zone` vakitlerde seçilen yerin, diğerlerinde cihazın saat dilimi.
func clockText(_ date: Date, zone: TimeZone = .current, marker: Bool = true) -> String {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = zone
  let c = calendar.dateComponents([.hour, .minute], from: date)
  return clockText(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0), marker: marker)
}

/// Vakit anı (seçilen yerin saatiyle).
func placeClockText(_ date: Date, marker: Bool = true) -> String {
  clockText(formatHHMM(date), marker: marker)
}
