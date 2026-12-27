import Foundation
import UserNotifications

/// "Vakit girince titret": saat kendi başına (telefon olmadan) önümüzdeki 7 günün vakit girişleri için yerel bildirim
/// kurar. Bildirim sesi/titreşimi saatin kendi ayarıyla çalar.
enum WatchNotifier {
  private static let prefix = "salah.watch.prayer."
  static let presenter = Presenter()

  /// Uygulama öndeyken de bildirim görünsün ve titretsin.
  final class Presenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
      [.banner, .sound]
    }
  }

  /// Plan: kapalıysa temizler; açıksa (izin ilk açılışta istenir) 7 günlük girişleri yeniden kurar.
  static func refresh(state: WatchState?, enabled: Bool) async {
    let center = UNUserNotificationCenter.current()
    center.delegate = presenter
    let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
    center.removePendingNotificationRequests(withIdentifiers: pending)
    guard enabled, let state else { return }
    guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
    WL.languageOverride = state.language
    WL.hour12Override = state.use12h
    let cal = Calendar.current
    let now = Date()
    // Sabah, Öğle, İkindi, Akşam, Yatsı girişi (Güneş vakit girişi değildir).
    let rows: [(key: String, label: String)] = [("imsak", "sabah"), ("ogle", "ogle"), ("ikindi", "ikindi"), ("aksam", "aksam"), ("yatsi", "yatsi")]
    for offset in 0..<7 {
      guard let day = PrayerZone.calendar.date(byAdding: .day, value: offset, to: now), let times = state.times(on: day) else { continue }
      for row in rows {
        guard let hhmm = times[row.key] else { continue }
        let at = timeOn(hhmm, day)
        guard at > now else { continue }
        let content = UNMutableNotificationContent()
        content.title = "Salah"
        content.body = WL.t("watch.entered", WL.prayer(row.label))
        content.sound = .default
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        let request = UNNotificationRequest(
          identifier: "\(prefix)\(WatchState.dateKey(day)).\(row.key)", content: content,
          trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        try? await center.add(request)
      }
    }
    #if DEBUG
    // `-SalahWatchNotifyIn N`: ilk planlanan girişin aynı içeriği N saniye sonra da gelir (simülatörde saat değiştirilemiyor).
    let delay = UserDefaults.standard.double(forKey: "SalahWatchNotifyIn")
    if delay > 0, let first = await center.pendingNotificationRequests().filter({ $0.identifier.hasPrefix(prefix) })
      .min(by: { (($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture) < (($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture) }) {
      try? await center.add(UNNotificationRequest(
        identifier: "debug.\(first.identifier)", content: first.content,
        trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
    }
    #endif
  }
}
