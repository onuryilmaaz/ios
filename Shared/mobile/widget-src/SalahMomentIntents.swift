import ActivityKit
import AppIntents
import UserNotifications
import WidgetKit

// Yerel Canlı Etkinlik düğmeleri. `LiveActivityIntent` uygulamanın sürecinde çalışır ve `Activity.update`
// yalnız orada geçerlidir; bu yüzden bu dosyayı hem Salah hem SalahWidgets hedefi derler (her biri kendi modülünde).
// Widget hedefinde SALAH_WIDGET tanımlıdır: işaretleme orada MarkPrayerIntent'e, uygulamada AlarmMarkPrayer'a gider.

#if !SALAH_WIDGET
/// WidgetL10n.swift uygulamada da derlenir; dil App Group'tan okunur.
let appGroupID = "group.com.onur6541.salah.shared"
#endif

/// Açık yerel Canlı Etkinliği (türüne göre) günceller ya da kapanışa alır.
@available(iOS 17.0, *)
enum MomentActivities {
  typealias State = SalahMomentAttributes.ContentState

  static func current(_ kind: String) -> State? {
    Activity<SalahMomentAttributes>.activities.first { $0.attributes.kind == kind }?.content.state
  }

  /// `end` verilirse güncel durum gösterilip o ana kadar ekranda kalır, sonra kapanır.
  static func update(_ kind: String, end: Date? = nil, _ change: (inout State) -> Void) async {
    for activity in Activity<SalahMomentAttributes>.activities where activity.attributes.kind == kind {
      var s = activity.content.state
      change(&s)
      let content = ActivityContent(state: s, staleDate: nil)
      if let end {
        await activity.end(content, dismissalPolicy: .after(end))
      } else {
        await activity.update(content)
      }
    }
  }

  /// Zikirmatik durumunun (DhikrShared) Canlı Etkinlik karşılığı.
  static func dhikrState(_ s: DhikrShared.State, now: Date = Date()) -> State {
    let c = s.current
    var out = State()
    out.dhikrName = s.customName(c.id) ?? WL.t("dhikrW.\(c.id)")
    out.target = max(c.target, 1)
    let done = s.mode != "free" && s.tesbihat.done
    out.count = done ? out.target : (c.count > 0 && c.count % out.target == 0 ? out.target : c.count % out.target)
    out.round = s.mode == "free" ? (c.count > 0 ? (c.count - 1) / out.target + 1 : 1) : s.tesbihat.step + 1
    out.total = s.todayCount(now)
    return out
  }

  /// Namazı işaretler (kaza kuralı dahil).
  static func markPrayer(_ prayerId: String) async {
    #if SALAH_WIDGET
    _ = try? await MarkPrayerIntent(prayerId: prayerId).perform()
    #else
    await AlarmMarkPrayer.mark(widgetID: prayerId)
    WidgetCenter.shared.reloadAllTimelines()
    #endif
  }
}

/// Vakit girdi kartı: Kıldım. Namaz işaretlenir, sonra kart "kılındı" olur ve kapanır.
@available(iOS 17.0, *)
struct MomentPrayIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Mark prayer from Live Activity"
  static let isDiscoverable = false

  @Parameter(title: "Prayer ID")
  var prayerId: String

  init() {}
  init(prayerId: String) { self.prayerId = prayerId }

  @MainActor
  func perform() async throws -> some IntentResult {
    await MomentActivities.markPrayer(prayerId)
    await MomentActivities.update(SalahMomentAttributes.kindPrayer, end: Date().addingTimeInterval(6)) { $0.phase = "done" }
    return .result()
  }
}

/// Vakit girdi kartı: Ertele. 10 dakika sonrasına yerel hatırlatma kurar.
@available(iOS 17.0, *)
struct MomentSnoozeIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Snooze prayer from Live Activity"
  static let isDiscoverable = false

  @Parameter(title: "Prayer ID")
  var prayerId: String

  init() {}
  init(prayerId: String) { self.prayerId = prayerId }

  @MainActor
  func perform() async throws -> some IntentResult {
    let name = MomentActivities.current(SalahMomentAttributes.kindPrayer)?.prayerName ?? prayerId
    let content = UNMutableNotificationContent()
    content.title = WL.t("moment.snoozeTitle", WL.prayer(name))
    content.body = WL.t("moment.snoozeBody")
    content.sound = .default
    let request = UNNotificationRequest(
      identifier: "salah.moment.snooze.\(prayerId)", content: content,
      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
    try? await UNUserNotificationCenter.current().add(request)
    await MomentActivities.update(SalahMomentAttributes.kindPrayer, end: Date().addingTimeInterval(600)) { $0.phase = "snooze" }
    return .result()
  }
}

/// Zikirmatik kartı: Say. Widget ve uygulamayla aynı sayaç (`DhikrShared`), sonra kart güncellenir.
@available(iOS 17.0, *)
struct MomentDhikrIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Count dhikr from Live Activity"
  static let isDiscoverable = false

  init() {}

  @MainActor
  func perform() async throws -> some IntentResult {
    let state = DhikrShared.load() ?? DhikrShared.State()
    let next = DhikrShared.tap(state).0
    DhikrShared.save(next)
    let fresh = MomentActivities.dhikrState(next)
    await MomentActivities.update(SalahMomentAttributes.kindDhikr) { $0 = fresh }
    WidgetCenter.shared.reloadTimelines(ofKind: "SalahDhikrWidget")
    return .result()
  }
}
