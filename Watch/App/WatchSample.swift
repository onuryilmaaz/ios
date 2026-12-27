#if DEBUG
import Foundation

/// `-SalahWatchSample YES`: telefon eşleşmesi olmadan örnek durum paketi (simülatörde tek başına çalışır).
/// Ek: `-SalahWatchNow HH:mm` (sahte saat), `-SalahWatchComplications YES` (komplikasyon galerisi),
/// `-SalahWatchLang xx`, `-SalahWatchColor navy|purple|burgundy|forest`, `-SalahWatchStale YES` (30 günlük eski paket),
/// `-SalahWatchZone Asia/Tokyo` (telefon saat dilimi uyuşmazlığı), `-SalahWatchPage tasbih|settings`,
/// `-SalahWatchRamadan iftar|sahur`, `-SalahWatchAOD YES` (her zaman açık ekran), `-SalahWatchTasbih 32` (başlangıç sayısı),
/// `-SalahWatchAutoTap YES` (zikirmatik açılışta bir dokunuş).
enum WatchSample {
  static func make(now: Date = Date()) -> WatchState {
    let ud = UserDefaults.standard
    let cal = Calendar.current
    let days = (0..<31).compactMap { i -> WatchState.Day? in
      guard let d = cal.date(byAdding: .day, value: i, to: now) else { return nil }
      return WatchState.Day(date: WatchState.dateKey(d), imsak: "05:25", gunes: "06:49", ogle: "12:55", ikindi: "16:13", aksam: "18:51", yatsi: "20:10")
    }
    let age: Double = ud.bool(forKey: "SalahWatchStale") ? 30 * 86_400 : 0
    return WatchState(
      language: ud.string(forKey: "SalahWatchLang") ?? "tr",
      appColor: .init(preset: ud.string(forKey: "SalahWatchColor") ?? "forest", custom: "#1F7356"),
      district: "Kocaeli",
      timeZone: ud.string(forKey: "SalahWatchZone") ?? TimeZone.current.identifier,
      days: days,
      ramadan: ud.string(forKey: "SalahWatchRamadan") == nil ? nil : WatchState.Ramadan(
        active: true, start: WatchState.dateKey(cal.date(byAdding: .day, value: -10, to: now) ?? now),
        end: WatchState.dateKey(cal.date(byAdding: .day, value: 19, to: now) ?? now)),
      qibla: QiblaMath.bearing(latitude: 40.77, longitude: 29.94).map { .init(bearing: $0, place: "Kocaeli") },
      use12h: ud.bool(forKey: "SalahWatch12h"),
      updatedAt: Int((Date().timeIntervalSince1970 - age) * 1000))
  }
}
#endif
