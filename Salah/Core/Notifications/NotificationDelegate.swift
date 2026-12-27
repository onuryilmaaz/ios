import UIKit
import UserNotifications

/// Sistem bu delegeyi soğuk açılışta da çağırır; SwiftUI task'ından önce bağlanır.
final class SalahApplicationDelegate: NSObject, UIApplicationDelegate {
  func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
    ReadableLayout.orientations(for: window)
  }
  func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    let center = UNUserNotificationCenter.current()
    center.delegate = SalahNotificationDelegate.shared
    center.setNotificationCategories([UNNotificationCategory(identifier: "spiritual_reminder", actions: [], intentIdentifiers: [])])
    return true
  }
  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    MainActor.assumeIsolated { PushStore.shared.didRegister(deviceToken: deviceToken) }
  }
  /// Sunucunun gece gönderdiği sessiz bildirim: uygulama günlerce açılmasa da vakitler, alarmlar ve bildirim planı
  /// ileri kaydırılır (iOS en fazla 64 bildirim tutar; plan birkaç gün ileriyi kapsar).
  func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
    guard userInfo["type"] as? String == "plan_refresh" else { return .noData }
    await BackgroundRefresh.run()
    return .newData
  }
}

struct NotificationPayload: Sendable {
  let type: String
  let prayerKey: String
  let adhanSound: Bool
  let vibrate: Bool
  let body: String
  let subtitle: String
  let arabic: String
  let contentType: String
  /// Zikir hatırlatmasında oturum ("morning" / "evening").
  let when: String
  /// Duyuru bildiriminin bağlantısı.
  let url: String
  let campaignId: String

  nonisolated init(_ info: [AnyHashable: Any]) {
    type = info["type"] as? String ?? ""
    prayerKey = info["prayerKey"] as? String ?? ""
    adhanSound = info["adhanSound"] as? Bool ?? false
    vibrate = info["vibrate"] as? Bool ?? false
    body = info["body"] as? String ?? ""
    subtitle = info["subtitle"] as? String ?? ""
    arabic = info["arabic"] as? String ?? ""
    contentType = info["contentType"] as? String ?? "ayet"
    when = info["when"] as? String ?? ""
    url = info["url"] as? String ?? ""
    campaignId = info["campaignId"] as? String ?? ""
  }

  var inspiration: InspirationModel.Item? {
    guard type == "spiritual_reminder", !body.isEmpty else { return nil }
    return .init(kind: contentType == "hadis" ? .hadith : .verse, text: body, arabic: arabic, source: subtitle)
  }
}

@Observable
final class NotificationNavigation {
  static let shared = NotificationNavigation()
  private(set) var inspiration: InspirationModel.Item? {
    didSet { if let inspiration { InspirationModel.publish(inspiration) } }
  }
  private(set) var homeRequest = 0
  @ObservationIgnored private let readLast: () -> String?
  @ObservationIgnored private let writeLast: (String) -> Void
  @ObservationIgnored private let openHome: () -> Void

  init(readLast: @escaping () -> String? = { LocalStore.string("LAST_SPIRITUAL_TAP_NOTIF_ID") },
       writeLast: @escaping (String) -> Void = { LocalStore.set($0, for: "LAST_SPIRITUAL_TAP_NOTIF_ID") },
       openHome: @escaping () -> Void = { HomeNavigation.shared.path.removeAll() }) {
    self.readLast = readLast
    self.writeLast = writeLast
    self.openHome = openHome
  }

  @discardableResult
  func receive(_ payload: NotificationPayload, id: String) -> Bool {
    guard let item = payload.inspiration, readLast() != id else { return false }
    writeLast(id)
    inspiration = item
    homeRequest += 1
    openHome()
    return true
  }
  func clear() { inspiration = nil }
  func requestHome() { homeRequest += 1 }
}

final class SalahNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  static let shared = SalahNotificationDelegate()

  // async varyantlar kullanılmıyor: sistem tamamlama bloğunu Task bitince arka plan
  // iş parçacığından çağırıyor, UIKit "Call must be made on main thread" ile çöküyordu
  // (bildirime basınca). Tamamlama her zaman ana iş parçacığında çağrılır.
  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
    let entry = NoticeEntry(notification)
    let payload = NotificationPayload(notification.request.content.userInfo)
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        if NotificationStore.shared.preferences.isMuted() { return completionHandler([]) }
        if let entry { NoticeHistory.shared.merge([entry]) }
        // Yalnız titreşimde sessiz dosya .sound ile sunulur (titreşim), ezan çalınmaz.
        let plays = payload.type == "prayer_time" && payload.adhanSound && !payload.vibrate && AdhanPlayer.shared.play(payload.prayerKey)
        // Tam ezan çalınmıyorsa (ör. ses dosyası okunamadıysa) kısa sesi koru.
        completionHandler(plays ? [.banner, .list] : [.banner, .list, .sound])
      }
    }
  }

  nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
    guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
      DispatchQueue.main.async(execute: completionHandler)
      return
    }
    let entry = NoticeEntry(response.notification)
    let payload = NotificationPayload(response.notification.request.content.userInfo)
    let id = response.notification.request.identifier
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        if let entry { NoticeHistory.shared.merge([entry]) }
        NotificationNavigation.shared.receive(payload, id: id)
        if payload.type == "prayer_time" { AdhanPlayer.shared.receiveTap(payload.prayerKey) }
        if payload.type == "hatim_reminder", let url = URL(string: "salah://tracker/quran") { UIApplication.shared.open(url) }
        if payload.type == "dua_reminder", let url = URL(string: "salah://defter") { UIApplication.shared.open(url) }
        if payload.type == "ezkar_reminder", let url = URL(string: "salah://zikirler/\(EzkarSession(rawValue: payload.when)?.linkName ?? "sabah")") {
          UIApplication.shared.open(url)
        }
        if payload.type == "learn_reminder", let url = URL(string: "salah://ogren") { UIApplication.shared.open(url) }
        if payload.type == "ramadan_night", let url = URL(string: "salah://oruc") { UIApplication.shared.open(url) }
        if payload.type == "announcement" {
          PushStore.shared.recordOpen(payload.campaignId)
          if AppControlLogic.isAllowedLink(payload.url), let url = URL(string: payload.url) {
            if url.scheme == "salah" { AppLinks.shared.request = url }
            else { UIApplication.shared.open(url) }
          }
        }
      }
      completionHandler()
    }
  }
}

/// Only visible notification fields are retained. No navigation payload or push token is stored.
struct NoticeEntry: Codable, Sendable, Identifiable, Equatable {
  let id: String
  let type: String
  let title: String
  let subtitle: String
  let body: String
  let date: Date

  var group: Int {
    switch type {
    case "prayer_time", "prayer_reminder", "missed_prayer": 1
    case "announcement": 3
    default: 2
    }
  }
}

extension NoticeEntry {
  nonisolated init?(_ notification: UNNotification) {
    let content = notification.request.content
    let payload = NotificationPayload(content.userInfo)
    guard PlannedNotification.Kind(rawValue: payload.type) != nil || payload.type == "announcement" else { return nil }
    let full = payload.type == "spiritual_reminder" && !payload.body.isEmpty ? payload.body : content.body
    self.init(id: notification.request.identifier, type: payload.type, title: content.title,
              subtitle: content.subtitle, body: full, date: notification.date)
  }
}

@Observable final class NoticeHistory {
  static let shared = NoticeHistory()
  private static let key = "@salah_notice_history_v1"
  private static let cutoffKey = "@salah_notice_cleared_v1"
  private(set) var entries: [NoticeEntry] = []
  private var cleared: Date = .distantPast

  private init() {
    guard !DebugLaunch.isIsolated else { return }
    cleared = LocalStore.decode(Date.self, Self.cutoffKey) ?? .distantPast
    entries = LocalStore.decode([NoticeEntry].self, Self.key) ?? []
    merge([])
  }

  static func recent(_ input: [NoticeEntry], now: Date, cleared: Date) -> [NoticeEntry] {
    let cutoff = max(cleared, now.addingTimeInterval(-7 * 86400))
    var seen = Set<String>()
    let visible = input.filter { item in
      item.date > cutoff && item.date <= now && !item.id.isEmpty && (!item.title.isEmpty || !item.body.isEmpty)
    }.sorted { $0.date > $1.date }
    return Array(visible.filter { seen.insert($0.id).inserted }.prefix(100))
  }

  func refresh() async {
    guard !DebugLaunch.isIsolated else { return }
    let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
    merge(delivered.compactMap { NoticeEntry($0) })
  }

  func merge(_ incoming: [NoticeEntry]) {
    let next = Self.recent(incoming + entries, now: Date(), cleared: cleared)
    guard next != entries else { return }
    entries = next
    if !DebugLaunch.isIsolated { LocalStore.encode(next, for: Self.key) }
  }

  func clear() {
    cleared = Date()
    entries = []
    if !DebugLaunch.isIsolated {
      // Prevent already delivered items from reappearing when the app next becomes active.
      LocalStore.encode(cleared, for: Self.cutoffKey)
      LocalStore.remove(Self.key)
    }
  }
}
