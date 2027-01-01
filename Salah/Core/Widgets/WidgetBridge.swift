import ActivityKit
import Foundation
import WidgetKit
import UIKit

/// Widget'lar ve Live Activity için App Group verisi. Anahtarlar ve JSON biçimi RN köprüsüyle
/// (widget-src/SalahLiveActivityModule.swift) birebir aynı; widget kaynakları değişmeden okur.
enum WidgetBridge {
  static let appGroupID = "group.com.onur6541.salah.shared"

  private static var defaults: UserDefaults? { DebugLaunch.isIsolated ? nil : UserDefaults(suiteName: appGroupID) }

  private static func write(_ dict: Any, key: String, reload kind: String?) {
    guard let ud = defaults, let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
    if ud.data(forKey: key) == data { return }
    ud.set(data, forKey: key)
    if ["salah_widget_data","salah_tracker_data","salah_daily_reading","salah_ramadan_data"].contains(key) {
      WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio")
    }
    if let kind { WidgetCenter.shared.reloadTimelines(ofKind: kind) } else { WidgetCenter.shared.reloadAllTimelines() }
  }

  /// Widget ve Live Activity metinlerinin dili (WidgetL10n.swift okur).
  static func setLanguage(_ lang: String) {
    guard let ud = defaults, ud.string(forKey: "appLanguage") != lang else { return }
    ud.set(lang, forKey: "appLanguage")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Çözülmüş saat biçimi (WidgetL10n.swift `WL.clock` okur).
  static func setTimeFormat(twelve: Bool) {
    guard let ud = defaults, ud.object(forKey: ClockText.sharedKey) as? Bool != twelve else { return }
    ud.set(twelve, forKey: ClockText.sharedKey)
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Widget teması (SharedData.swift `WidgetThemeChoice` okur); widget'lar hemen yeniden çizilir.
  static func setWidgetTheme(_ raw: String) {
    guard let ud = defaults, ud.string(forKey: widgetThemeKey) != raw else { return }
    ud.set(raw, forKey: widgetThemeKey)
    WidgetCenter.shared.reloadAllTimelines()
  }

  static var widgetTheme: String? { defaults?.string(forKey: widgetThemeKey) }

  private static let widgetThemeKey = "salah_widget_theme"

  /// Uygulama rengi (SharedColors.swift `WidgetAppColor` okur); Ramazan tonunu widget kendisi hesaplar.
  static func setAppColor(_ raw: String) {
    guard let ud = defaults, ud.string(forKey: "salah_app_color") != raw else { return }
    ud.set(raw, forKey: "salah_app_color")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Seçili uygulama simgesi (alternatif ikon adı, varsayılanda nil); vakit kilidi ekranı aynı simgeyi gösterir.
  static func setAppIcon(_ alternateName: String?) {
    let id = alternateName.map { $0.replacingOccurrences(of: "AppIcon", with: "").lowercased() } ?? "default"
    guard let ud = defaults, ud.string(forKey: "salah_app_icon") != id else { return }
    ud.set(id, forKey: "salah_app_icon")
  }

  /// Özel uygulama rengi ("#RRGGBB"); `salah_app_color` "custom" iken widget ölçeği bundan üretir.
  static func setCustomColor(_ hex: String) {
    guard let ud = defaults, ud.string(forKey: "salah_app_color_custom") != hex else { return }
    ud.set(hex, forKey: "salah_app_color_custom")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Premium widget'ların erişim hakkı. Premium kapalıyken herkes erişir (kilit yok).
  static func setPremiumAccess(_ active: Bool) {
    guard let ud = defaults, ud.object(forKey: "salah_is_premium") as? Bool != active else { return }
    ud.set(active, forKey: "salah_is_premium")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Widget'ın kendi başına (Kıldım düğmesi) istek atabilmesi için sunucu adresi; token'lar ortak Keychain'de.
  static func setAPIURL(_ url: String) {
    guard let ud = defaults, ud.string(forKey: "salah_api_url") != url else { return }
    ud.set(url, forKey: "salah_api_url")
  }

  static func updatePrayerTimes(_ times: PrayerTimes, window: PrayerWindow) {
    write(
      [
        "prayerName": window.prayerName, "prayerTime": formatHHMM(window.end), "nextPrayer": window.nextPrayer,
        "endTimeMs": window.end.timeIntervalSince1970 * 1000,
        "imsak": times.imsak, "gunes": times.gunes, "ogle": times.ogle, "ikindi": times.ikindi, "aksam": times.aksam, "yatsi": times.yatsi,
        // Uygulama günlerce açılmasa da widget'lar o günün saatlerini kullansın (önbellekteki aylık veri).
        "days": PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId).prefix(31).compactMap { d -> [String: String]? in
          guard let day = d.localDay else { return nil }
          return ["date": PrayerZone.dayKey(day), "imsak": d.times.imsak, "gunes": d.times.gunes, "ogle": d.times.ogle,
                  "ikindi": d.times.ikindi, "aksam": d.times.aksam, "yatsi": d.times.yatsi]
        },
      ], key: "salah_widget_data", reload: "SalahPrayerTimesWidget")
  }

  /// Yeni namaz gününe geçilince önceki gün `_prev`'te saklanır: widget'lar gece yarısından
  /// İmsak'a kadar dünün kayıtlarını (ör. kılınan yatsı) okur.
  static func updateTracker(completed: [String], kaza: [String], date: String) {
    guard let ud = defaults else { return }
    if let existing = ud.data(forKey: "salah_tracker_data"),
      let obj = try? JSONSerialization.jsonObject(with: existing) as? [String: Any],
      let existingDate = obj["date"] as? String, existingDate != date
    {
      ud.set(existing, forKey: "salah_tracker_data_prev")
    }
    write(["completedPrayers": completed, "kazaPrayers": kaza, "date": date], key: "salah_tracker_data", reload: nil)
  }

  /// Oruç ve imsakiye widget'ları: Ramazan penceresi ve tutulan günler (vakitler `salah_widget_data` içinde).
  static func updateRamadan(on: Bool, window: RamadanWindow, fasted: [String]) {
    guard let ud = defaults, let data = try? JSONSerialization.data(withJSONObject: [
      "on": on, "hijriYear": window.hijriYear, "start": PrayerZone.dayKey(window.start), "last": PrayerZone.dayKey(window.last),
      "total": window.days, "fasted": fasted,
    ] as [String: Any]) else { return }
    if ud.data(forKey: "salah_ramadan_data") == data { return }
    ud.set(data, forKey: "salah_ramadan_data")
    WidgetCenter.shared.reloadTimelines(ofKind: "SalahRamadanFastWidget")
    WidgetCenter.shared.reloadTimelines(ofKind: "SalahRamadanTimetableWidget")
    WidgetCenter.shared.reloadTimelines(ofKind: "SalahRamadanLockWidget")
  }

  /// Widget'ların hicri tarihi: bugünden itibaren `days` gün, seçili dilde.
  static func updateHijri(_ calendar: ReligiousCalendar, now: Date = Date(), days: Int = 120) {
    let parts = hijriParts(calendar, now: now, days: days)
    let texts = hijriDays(calendar, now: now, days: days)
    guard let ud = defaults,
          ud.dictionary(forKey: "salah_hijri_days") as? [String: String] != texts
          || ud.dictionary(forKey: "salah_hijri_parts") as? [String: [String]] != parts else { return }
    ud.set(texts, forKey: "salah_hijri_days")
    ud.set(parts, forKey: "salah_hijri_parts")
    for kind in ["SalahPrayerTimesWidget", "SalahDayRingWidget", "SalahDailyReadingWidget", "SalahStudio"] {
      WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
  }

  static func hijriDays(_ calendar: ReligiousCalendar, now: Date, days: Int) -> [String: String] {
    hijriDates(calendar, now: now, days: days).mapValues { HijriCalendarText.hijri($0) }
  }

  /// Studio'nun yaprak ve büyük gün görünümü: [gün, ay adı, yıl].
  static func hijriParts(_ calendar: ReligiousCalendar, now: Date, days: Int) -> [String: [String]] {
    hijriDates(calendar, now: now, days: days).mapValues { ["\($0.day)", HijriCalendarText.monthName($0.month), "\($0.year)"] }
  }

  private static func hijriDates(_ calendar: ReligiousCalendar, now: Date, days: Int) -> [String: HijriDate] {
    var result: [String: HijriDate] = [:]
    let zone = PrayerZone.calendar
    for i in 0..<days {
      guard let day = zone.date(byAdding: .day, value: i, to: now) else { continue }
      let key = PrayerZone.dayKey(day)
      // Gün, vakit şehrinin takvim günü; hesap cihazın saat diliminde aynı güne bakar.
      guard let local = NotificationPlan.parseDay(key, calendar: calendar.calendar) else { continue }
      result[key] = calendar.hijri(local)
    }
    return result
  }

  /// Oturumdaki hesap (çıkışta boş): widget bekleyen işaretlere yazar.
  static func setAccount(_ id: String?) {
    defaults?.set(id ?? "", forKey: "salah_account")
  }

  /// Çıkışta: önceki günün kayıtları sonraki hesaba görünmesin.
  static func clearTrackerHistory() {
    defaults?.removeObject(forKey: "salah_tracker_data_prev")
  }

  /// Widget düğmesinin bıraktığı oruç işaretleri (gün -> tutuldu mu). Başka hesabın işaretleri yerinde kalır.
  static func takeRamadanMarks(account: String?) -> [String: Bool] {
    guard let ud = defaults, let marks = ud.dictionary(forKey: ramadanMarksKey) as? [String: Bool] else { return [:] }
    let split = splitRamadanMarks(marks, account: account)
    if split.keep.isEmpty { ud.removeObject(forKey: ramadanMarksKey) } else { ud.set(split.keep, forKey: ramadanMarksKey) }
    return split.take
  }

  /// Anahtar "gün" (sahipsiz) ya da "gün|hesap".
  static func splitRamadanMarks(_ marks: [String: Bool], account: String?) -> (take: [String: Bool], keep: [String: Bool]) {
    var take: [String: Bool] = [:], keep: [String: Bool] = [:]
    // Sıralı: aynı günde hesaplı işaret sahipsizin üzerine yazar.
    for (key, value) in marks.sorted(by: { $0.key < $1.key }) {
      let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
      if parts.count == 1 { take[key] = value }
      else if parts.count == 2, parts[1] == account { take[parts[0]] = value }
      else { keep[key] = value }
    }
    return (take, keep)
  }

  /// Çıkışta sahipsiz bekleyen işaretler ayrılan hesaba yazılır.
  static func claimRamadanMarks(_ owner: String) {
    guard let ud = defaults, let marks = ud.dictionary(forKey: ramadanMarksKey) as? [String: Bool] else { return }
    var next: [String: Bool] = [:]
    for (key, value) in marks.sorted(by: { $0.key < $1.key }) { next[key.contains("|") ? key : "\(key)|\(owner)"] = value }
    ud.set(next, forKey: ramadanMarksKey)
  }

  private static let ramadanMarksKey = "salah_ramadan_widget_marks"

  static func updateAmel(types: [String], total: Int, date: String) {
    write(["types": types, "totalCount": total, "date": date], key: "salah_amel_data", reload: "SalahAmelWidget")
  }

  static func updateInspiration(text: String, source: String, type: String, arabic: String, date: String) {
    write(["text": text, "source": source, "type": type, "arabic": arabic, "date": date], key: "salah_inspiration_data", reload: "SalahInspirationWidget")
  }

  /// Günün içeriği (en çok 6 öğe, widget 4 saatlik dilimlerde gezer). Boş liste anahtarı siler.
  static func updateInspirationDay(_ items: [[String: String]], date: String) {
    if items.isEmpty {
      guard let ud = defaults, ud.data(forKey: "salah_inspiration_day") != nil else { return }
      ud.removeObject(forKey: "salah_inspiration_day")
      WidgetCenter.shared.reloadTimelines(ofKind: "SalahInspirationWidget")
      return
    }
    write(["date": date, "items": Array(items.prefix(TopicDay.maxItems))], key: "salah_inspiration_day", reload: "SalahInspirationWidget")
  }

  /// Kilit ekranı saatlik ayetleri: bugün ve yarın (her gün en çok 24 öğe). Widget saat başı bir sonrakine geçer.
  static func updateLockVerses(_ days: [[String: Any]]) {
    guard !days.isEmpty else { return }
    write(["days": days], key: "salah_lock_verses", reload: "SalahInspirationWidget")
  }

  /// "Günün okuması" widget'ı: önümüzdeki günlerin esması, ayeti (meal dahil) ve duası. Widget ağa çıkmaz.
  static func updateDailyReading(_ days: [[String: Any]]) {
    guard !days.isEmpty else { return }
    write(["days": days], key: "salah_daily_reading", reload: "SalahDailyReadingWidget")
  }

  /// Kilit ekranı için önümüzdeki günlerin ayetleri; widget gece yarısı kendisi geçer.
  static func updateVerses(_ items: [[String: String]]) {
    write(items, key: "salah_inspiration_verses", reload: "SalahInspirationWidget")
  }

  /// Widget'lar sıradaki alarmı gösterebilsin diye kurulu alarm saatleri (en yakın 40).
  static func publishAlarmDates(_ dates: [Date]) {
    guard let ud = defaults else { return }
    ud.set(dates.prefix(40).map(\.timeIntervalSince1970), forKey: "salah_alarm_dates")
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Widget'ın "Kıldım" ile işaretleyip sunucuya gönderemediği vakitler.
  static func takePendingPrayers() -> [WidgetPendingPrayer] {
    guard let ud = defaults, let raw = ud.string(forKey: "salah_pending_prayers"), !raw.isEmpty else { return [] }
    ud.removeObject(forKey: "salah_pending_prayers")
    return WidgetPendingPrayer.decode(raw)
  }
}

/// Dynamic Island / kilit ekranı vakit kartı. RN: PrayerTimesCard `syncPrayerActivity` +
/// SalahLiveActivityModule. Aynı pencere için yeniden başlatılmaz; sunucu push ile
/// sonraki geçişleri günceller, push yoksa vakit bitince kart kalkar.
@MainActor
enum PrayerLiveActivity {
  /// Başlatması süren pencere anahtarı (aynı pencere için çift başlatmayı önler).
  private static var startingKey = ""
  /// Uygulamanın kendi başlattığı ya da üstlendiği kartlar.
  private static var knownIDs: Set<String> = []
  /// Açık kartın güncelleme takviminin kapsadığı son an; push ile başlatma bundan önceki girişleri atlar.
  private(set) static var coveredUntil: Date?

  static func sync(times: PrayerTimes, completed: [String], now: Date = Date()) {
    guard !DebugLaunch.isIsolated, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    // Ramazan modunda ikindide iftara, yatsıda sahura sayar; öbür vakitler normal.
    let ramadan = RamadanSchedule.liveTimeline(today: times, completed: completed, now: now)
    let w = ramadan?.first?.window ?? PrayerWindow.compute(times, completed: completed, now: now, tomorrow: PrayerTimesService.tomorrowTimes(now: now))
    let key = "\(w.mode.rawValue)|\(w.prayerName)|\(Int(w.end.timeIntervalSince1970))"
    guard key != startingKey else { return }
    // Push ile başlayan (ya da önceki açılıştan kalan) kart aynı pencereyi gösteriyorsa yeniden başlatılmaz.
    if Activity<SitePongActivityAttributes>.activities.contains(where: {
      ($0.activityState == .active || $0.activityState == .stale) && matches($0.content.state, w)
    }) { return }
    // Arka planda kart başlatılamaz; mevcut kart korunur ve anahtar yazılmaz (öne gelince yeniden denenir).
    guard UIApplication.shared.applicationState != .background else { return }
    let tomorrow = PrayerTimesService.tomorrowTimes(now: now)
    let timeline = ramadan ?? PrayerWindow.timeline(times, completed: completed, now: now, tomorrow: tomorrow)
    let fallback: (PrayerWindow) -> PrayerWindow = { followWindow(after: $0, times: times, completed: completed, now: now, tomorrow: tomorrow) }
    startingKey = key
    Task {
      _ = await start(w, timeline: timeline, fallback: fallback)
      if startingKey == key { startingKey = "" }
    }
  }

  private static func matches(_ s: SitePongActivityAttributes.ContentState, _ w: PrayerWindow) -> Bool {
    s.mode == w.mode.rawValue && s.prayerName == w.prayerName && abs(s.endTimeMs - w.end.timeIntervalSince1970 * 1000) < 1000
  }

  /// Pencere + (varsa) ondan sonraki pencere: kart push gelmese de sonrakine kendi geçer.
  static func state(_ w: PrayerWindow, follow f: PrayerWindow? = nil) -> SitePongActivityAttributes.ContentState {
    .init(prayerName: w.prayerName, nextPrayer: w.nextPrayer, endTimeMs: w.end.timeIntervalSince1970 * 1000,
          mode: w.mode.rawValue, startTimeMs: (w.start?.timeIntervalSince1970 ?? 0) * 1000,
          followName: f?.prayerName, followNext: f?.nextPrayer, followEndMs: f.map { $0.end.timeIntervalSince1970 * 1000 },
          followMode: f?.mode.rawValue, followStartMs: f?.start.map { $0.timeIntervalSince1970 * 1000 })
  }

  /// `w` bittiği anda (+1 sn) başlayan pencere. Gece yarısını aşan geçişte (Yatsı -> ertesi Sabah) yarının vakitleri kullanılır.
  nonisolated static func followWindow(after w: PrayerWindow, times: PrayerTimes, completed: [String], now: Date, tomorrow: PrayerTimes?) -> PrayerWindow {
    let t = w.end.addingTimeInterval(1)
    let imsakToday = timeOn(times.imsak, now)
    let dayEnd = now < imsakToday ? imsakToday : timeOn((tomorrow ?? times).imsak, now, dayOffset: 1)
    let sameDay = PrayerZone.calendar.isDate(t, inSameDayAs: now)
    return PrayerWindow.compute(sameDay ? times : (tomorrow ?? times), completed: t < dayEnd ? completed : [], now: t, tomorrow: tomorrow)
  }

  /// Çizelgede `initial`'dan sonra gelen pencere; yoksa `fallback` hesaplar.
  private static func follow(afterInitial initial: PrayerWindow, timeline: [(at: Date, window: PrayerWindow)], fallback: (PrayerWindow) -> PrayerWindow) -> PrayerWindow {
    timeline.first { $0.at >= initial.end.addingTimeInterval(-5) }?.window ?? fallback(initial)
  }

  /// Kart gerçekten başladıysa true. Yeni kart istenmeden eskisi kapatılmaz (istek başarısız olursa mevcut kart kalır).
  private static func start(_ w: PrayerWindow, timeline: [(at: Date, window: PrayerWindow)], fallback: (PrayerWindow) -> PrayerWindow) async -> Bool {
    let old = Activity<SitePongActivityAttributes>.activities
    // staleDate = vakit bitişi: sistem bu ana kadar sayacı işletir.
    let content = ActivityContent(state: state(w, follow: follow(afterInitial: w, timeline: timeline, fallback: fallback)), staleDate: w.end)
    let activity: Activity<SitePongActivityAttributes>
    do {
      // Push token'lı: sunucu vakit geçişlerinde kartı APNs ile günceller (uygulama kapalıyken de).
      activity = try Activity.request(attributes: SitePongActivityAttributes(), content: content, pushType: .token)
    } catch {
      guard let fallback = try? Activity.request(attributes: SitePongActivityAttributes(), content: content, pushType: nil) else { return false }
      activity = fallback
    }
    for previous in old { await previous.end(nil, dismissalPolicy: .immediate) }
    knownIDs.insert(activity.id)
    coveredUntil = nil
    var pushing = false
    if let token = await firstPushToken(activity) { pushing = await schedulePushes(token, initial: w, timeline: timeline, fallback: fallback) }
    if !pushing { await keepLocalCountdown(id: activity.id) }
    await LiveActivityStarter.shared.send()
    return true
  }

  /// Push ile (uygulama kapalıyken) başlayan kartı üstlenir: diğer kartları kapatır, bu pencerenin
  /// sonraki geçişlerini sunucu takvimine yazar. Kart bu uygulama oturumunda zaten tanınıyorsa dokunmaz.
  static func adoptPushStarted() async {
    let all = Activity<SitePongActivityAttributes>.activities
    let fresh = all.filter { !knownIDs.contains($0.id) }
    knownIDs.formIntersection(all.map(\.id))
    guard let card = fresh.last else { return }
    knownIDs.formUnion(all.map(\.id))
    for other in Activity<SitePongActivityAttributes>.activities where other.id != card.id {
      await other.end(nil, dismissalPolicy: .immediate)
    }
    let c = card.content.state
    guard c.endTimeMs > 0, let mode = PrayerWindow.Mode(rawValue: c.mode) else { return }
    let w = PrayerWindow(mode: mode, prayerName: c.prayerName, start: c.startTimeMs > 0 ? Date(timeIntervalSince1970: c.startTimeMs / 1000) : nil,
                         end: Date(timeIntervalSince1970: c.endTimeMs / 1000), nextPrayer: c.nextPrayer)
    coveredUntil = nil
    let now = Date()
    guard let today = PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId).first?.times else { return }
    let completed = GamificationStore.shared.stats?.today_prayers ?? []
    let tomorrow = PrayerTimesService.tomorrowTimes(now: now)
    let timeline = RamadanSchedule.liveTimeline(today: today, completed: completed, now: now)?.filter { $0.at > now } ?? PrayerWindow.timeline(today, completed: completed, now: now, tomorrow: tomorrow)
    let fallback: (PrayerWindow) -> PrayerWindow = { followWindow(after: $0, times: today, completed: completed, now: now, tomorrow: tomorrow) }
    var pushing = false
    if let token = await firstPushToken(card, timeout: 8) { pushing = await schedulePushes(token, initial: w, timeline: timeline, fallback: fallback) }
    if !pushing { await keepLocalCountdown(id: card.id) }
    await LiveActivityStarter.shared.send()
  }

  /// Yerel (Debug test ekranından başlatılan) kartı tanınmış sayar: `adoptPushStarted` onu push ile başlamış sanıp sunucu takvimine yazmaz.
  static func registerLocal(_ id: String) { knownIDs.insert(id) }

  /// Açık kart sayısı (push ile başlatma gereksiz ise atlansın diye değil, Canlı Etkinlik kapanışını izlemek için).
  static var hasCard: Bool { !Activity<SitePongActivityAttributes>.activities.isEmpty }

  /// İlk push token'ı (hex); 4 sn içinde gelmezse nil.
  private static func firstPushToken(_ activity: Activity<SitePongActivityAttributes>, timeout: Int = 4) async -> String? {
    final class Once {
      var continuation: CheckedContinuation<String?, Never>?
      func finish(_ value: String?) {
        continuation?.resume(returning: value)
        continuation = nil
      }
    }
    let once = Once()
    return await withCheckedContinuation { continuation in
      once.continuation = continuation
      let reader = Task {
        for await data in activity.pushTokenUpdates {
          once.finish(data.map { String(format: "%02x", $0) }.joined())
          return
        }
        once.finish(nil)
      }
      Task {
        try? await Task.sleep(for: .seconds(timeout))
        reader.cancel()
        once.finish(nil)
      }
    }
  }

  /// Kompakt adanın sayaca geçtiği an: bitişten bu kadar önce (+30 sn pay, push erken gelse de sayaç görünsün).
  static let hourMark: TimeInterval = 3600 - 30

  /// Sunucu push gönderebiliyorsa true (uç yok / APNs ayarsız / hata: false).
  private static func schedulePushes(_ token: String, initial: PrayerWindow, timeline: [(at: Date, window: PrayerWindow)], fallback: (PrayerWindow) -> PrayerWindow) async -> Bool {
    struct Response: Decodable { let pushEnabled: Bool? }
    var previous = initial
    let updates = timeline.enumerated().map { index, item -> JSONValue in
      let next = index + 1 < timeline.count ? timeline[index + 1].window : fallback(item.window)
      let s = state(item.window, follow: next)
      var obj: [String: JSONValue] = [
        "atMs": .number(item.at.timeIntervalSince1970 * 1000),
        "state": s.json,
      ]
      // Push ile başlatma kayıtlıysa vakit uyarısını "start" push'u verir (kart kapansa da gelir);
      // burada da verilirse uyarı iki kez gelir.
      if !LiveActivityStarter.handlesEntryAlerts, let alert = entryAlert(at: item.at, from: previous, to: item.window) {
        obj["alert"] = .object(["title": .string(alert.title), "body": .string(alert.body)])
      }
      previous = item.window
      return .object(obj)
    }
    // Kompakt ada 1 saat kala ezan saatinden canlı sayaca geçer: o an kart aynı durumla yeniden çizilir.
    var marks: [JSONValue] = []
    let windows: [(at: Date, window: PrayerWindow)] = [(Date(), initial)] + timeline
    for (index, item) in windows.enumerated() {
      let at = item.window.end.addingTimeInterval(-hourMark)
      guard at > Date().addingTimeInterval(30), at > item.at else { continue }
      let next = index + 1 < windows.count ? windows[index + 1].window : fallback(item.window)
      var s = state(item.window, follow: next)
      // İçerik değişmezse sistem güncellemeyi yok sayabilir: zararsız bir alan 1 ms kaydırılır.
      if s.startTimeMs > 0 { s.startTimeMs += 1 } else if let f = s.followStartMs { s.followStartMs = f + 1 }
      marks.append(.object(["atMs": .number(at.timeIntervalSince1970 * 1000), "state": s.json]))
    }
    let all = Array((updates + marks).sorted { ($0.atMs ?? 0) < ($1.atMs ?? 0) }.prefix(16))
    let res = try? await APIClient.shared.post("/live-activity/schedule", body: ["pushToken": .string(token), "updates": .array(all)], as: Response.self)
    guard res?.pushEnabled == true else { return false }
    coveredUntil = timeline.last?.at ?? Date()
    return true
  }

  #if DEBUG
  /// Deneme: -SalahDebugLiveAlert YES ile açılan Debug build arka plana geçince 3 sn sonra
  /// açık vakit kartına sunucudaki uyarının aynısını yerelden yollar (Dinamik Ada genişler).
  static func debugAlertOnBackground() {
    let flag = UserDefaults.standard.bool(forKey: "SalahDebugLiveAlert")
    let count = Activity<SitePongActivityAttributes>.activities.count
    print("[LiveAlert] arka plan: bayrak=\(flag) kart=\(count) izin=\(ActivityAuthorizationInfo().areActivitiesEnabled)")
    guard flag, count > 0 else { return }
    let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
    Task {
      try? await Task.sleep(for: .seconds(3))
      guard let activity = Activity<SitePongActivityAttributes>.activities.first else {
        print("[LiveAlert] 3 sn sonra kart yok")
        UIApplication.shared.endBackgroundTask(task)
        return
      }
      var s = activity.content.state
      // İçerik değişmezse sistem güncellemeyi yok sayabilir: ilerleme başlangıcı 1 ms kaydırılır.
      s.startTimeMs += 1
      let title = t("liveAlert.title", ["prayer": prayerLabel(s.prayerName)])
      let body = t("liveAlert.body", ["next": prayerLabel(s.nextPrayer), "time": placeClockText(Date(timeIntervalSince1970: s.endTimeMs / 1000))])
      print("[LiveAlert] gönderiliyor: \(title) / \(body) durum=\(activity.activityState)")
      let alert = AlertConfiguration(title: LocalizedStringResource(stringLiteral: title), body: LocalizedStringResource(stringLiteral: body), sound: .default)
      await activity.update(ActivityContent(state: s, staleDate: activity.content.staleDate), alertConfiguration: alert)
      print("[LiveAlert] update bitti")
      UIApplication.shared.endBackgroundTask(task)
    }
  }
  #endif

  /// Yeni bir namaz vaktinin (ya da Ramazan'da iftar/sahur anının) GİRDİĞİ geçişe Dinamik Ada uyarısı.
  /// Güneş gibi namaz olmayan geçişlerde ve şu andan önceki ilk öğede nil.
  private static func entryAlert(at: Date, from prev: PrayerWindow, to next: PrayerWindow) -> (title: String, body: String)? {
    guard at > Date().addingTimeInterval(5) else { return nil }
    let entered: String
    if next.mode == .current, let start = next.start, abs(start.timeIntervalSince(at)) < 5 {
      entered = next.prayerName
    } else if prev.mode == .upcoming, abs(prev.end.timeIntervalSince(at)) < 5 {
      entered = prev.prayerName
    } else if next.mode == .upcoming, next.prayerName == "İftar" || next.prayerName == "Sahur", abs(prev.end.timeIntervalSince(at)) < 5 {
      // İkindi / yatsı girişi: başlık giren vakit, gövde iftara / sahura kalan.
      entered = prev.nextPrayer
    } else {
      return nil
    }
    let upcomingName = next.mode == .current ? next.nextPrayer : next.prayerName
    return alertText(entered: entered, upcoming: upcomingName, end: next.end)
  }

  /// Vakit giriş uyarısının metni (push ile başlatma çizelgesi de aynısını kullanır).
  /// Sahur biter, imsak girer: başlıkta İmsak yazar.
  static func alertText(entered: String, upcoming: String, end: Date) -> (title: String, body: String) {
    func label(_ name: String) -> String {
      switch name {
      case "İftar": t("ramadan.iftar")
      case "Sahur": t("ramadan.sahur")
      default: prayerLabel(name)
      }
    }
    let title = t("liveAlert.title", ["prayer": entered == "Sahur" ? t("prayers.imsak") : label(entered)])
    let body = t("liveAlert.body", ["next": label(upcoming), "time": placeClockText(end)])
    return (title, body)
  }

  /// Without push, let ActivityKit keep rendering the countdown from the supplied dates.
  private nonisolated static func keepLocalCountdown(id: String) async {
    guard let activity = Activity<SitePongActivityAttributes>.activities.first(where: { $0.id == id }),
          activity.activityState == .active || activity.activityState == .stale else { return }
    let content = activity.content
    var state = content.state
    guard state.compactCountdown != true else { return }
    state.compactCountdown = true
    await activity.update(ActivityContent(state: state, staleDate: content.staleDate, relevanceScore: content.relevanceScore))
  }
}

private extension JSONValue {
  var atMs: Double? {
    if case .object(let o) = self, case .number(let n)? = o["atMs"] { return n }
    return nil
  }
}

extension SitePongActivityAttributes.ContentState {
  /// Sunucuya giden durum; "sonraki pencere" alanları yalnız doluysa yazılır.
  var json: JSONValue {
    var o: [String: JSONValue] = [
      "prayerName": .string(prayerName), "nextPrayer": .string(nextPrayer), "endTimeMs": .number(endTimeMs),
      "mode": .string(mode), "startTimeMs": .number(startTimeMs),
    ]
    if let followName { o["followName"] = .string(followName) }
    if let followNext { o["followNext"] = .string(followNext) }
    if let followEndMs { o["followEndMs"] = .number(followEndMs) }
    if let followMode { o["followMode"] = .string(followMode) }
    if let followStartMs { o["followStartMs"] = .number(followStartMs) }
    return .object(o)
  }
}
