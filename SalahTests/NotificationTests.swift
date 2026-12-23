import AVFoundation
import Foundation
import Testing
import UserNotifications
@testable import Salah

@MainActor
enum NotificationFixtures {
  static var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
    return cal
  }
  static func date(_ day: Int = 19, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
  }
  static let times = PrayerTimes(imsak: "05:25", gunes: "06:49", ogle: "12:55", ikindi: "16:13", aksam: "18:51", yatsi: "20:10")
  static var days: [PrayerDay] { (19...22).map { .init(date: "2026-10-\($0)T00:00:00.000Z", times: times) } }
  static var enabled: NotificationPreferences {
    var p = NotificationPreferences()
    p.enabled = true
    return p
  }
  static let verses = (0..<12).map { NotificationInspiration(id: "v\($0)", contentType: "ayet", subtitle: "source", body: String(repeating: "v\($0) ", count: 30), arabic: "عربي") }
  static let hadiths = (0..<12).map { NotificationInspiration(id: "h\($0)", contentType: "hadis", subtitle: "source", body: "hadith \($0)") }
}

@MainActor
struct NotificationPreferencesTests {
  @Test func defaultsMatchRN() {
    let p = NotificationPreferences.read(get: { _ in nil })
    #expect(!p.enabled && p.offsets == [0])
    // Ezan sesi isteğe bağlı: hiçbir vakitte varsayılan olarak açık değil.
    #expect(p.prayerEnabled["gunes"] == false && p.adhanEnabled.values.allSatisfy { !$0 })
    #expect(p.inspiration && p.religiousDays && p.friday)
  }

  @Test func restoresPartialRNDictionariesAndEpochMilliseconds() {
    let now = NotificationFixtures.date()
    let entries = ["PRAYER_NOTIFICATIONS_ENABLED": "true", "PRAYER_NOTIFICATION_EACH": #"{"ogle":false}"#,
      "ADHAN_PRAYERS_V2": #"{"ogle":true}"#, "NOTIFICATION_MUTE_UNTIL": String(now.addingTimeInterval(3600).timeIntervalSince1970 * 1000)]
    let p = NotificationPreferences.read(now: now, get: { entries[$0] })
    #expect(p.enabled && p.prayerEnabled["ogle"] == false && p.prayerEnabled["yatsi"] == true)
    #expect(p.adhanEnabled["imsak"] == false && p.adhanEnabled["ogle"] == true)
    #expect(p.muteUntil == now.addingTimeInterval(3600))
  }

  @Test(arguments: [("15", [0, 15]), ("0", [0]), ("broken", [0])])
  func legacyOffset(value: String, expected: [Int]) {
    #expect(NotificationPreferences.decodeOffsets(nil, legacy: value) == expected)
  }

  @Test func offsetsRejectCorruptValuesAndKeepValidNumbers() {
    #expect(NotificationPreferences.decodeOffsets(#"[15,"bad",0,15,-3,true,999999999999]"#, legacy: nil) == [0, 15])
    #expect(NotificationPreferences.decodeOffsets("[]", legacy: "15") == [0])
    #expect(NotificationPreferences.decodeOffsets("broken", legacy: "15") == [0, 15])
  }

  @Test(arguments: ["NaN", "Infinity", "0", "-1", "broken"])
  func invalidMuteExpires(raw: String) {
    #expect(NotificationPreferences.read(now: NotificationFixtures.date(), get: { $0 == "NOTIFICATION_MUTE_UNTIL" ? raw : nil }).muteUntil == nil)
  }
}

@MainActor
struct NotificationPlanTests {
  typealias F = NotificationFixtures
  func build(_ p: NotificationPreferences = F.enabled, now: Date = F.date(), verses: [NotificationInspiration] = F.verses, hadiths: [NotificationInspiration] = F.hadiths) -> [PlannedNotification] {
    NotificationPlan.build(days: F.days, preferences: p, now: now, calendar: F.calendar, verses: verses, hadiths: hadiths)
  }

  @Test func allCachedDaysUpToSevenFivePrayersAndNoSunrise() {
    let prayer = build().filter { $0.kind == .prayerTime }
    #expect(prayer.count == 20)
    #expect(!prayer.contains { $0.prayerKey == "gunes" })
    #expect(!prayer.contains { $0.adhan })
    #expect(Set(prayer.map(\.id)).count == prayer.count)
    #expect(prayer.allSatisfy { F.calendar.component(.day, from: $0.date) <= 22 })
  }

  @Test func comebackReminderThreeDaysLaterInDaytime() {
    let cal = F.calendar
    let lateNight = cal.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 23, minute: 30))!
    let plan = NotificationPlan.build(days: F.days, preferences: F.enabled, now: lateNight, calendar: cal)
    let comeback = plan.filter { $0.kind == .comeback }
    #expect(comeback.count == 1)
    #expect(comeback.first?.id == "comeback")
    #expect(cal.component(.day, from: comeback[0].date) == 22 && cal.component(.hour, from: comeback[0].date) == 20)
    #expect(!comeback[0].title.isEmpty && !comeback[0].body.isEmpty)
    let early = cal.date(from: DateComponents(year: 2026, month: 10, day: 19, hour: 3))!
    #expect(cal.component(.hour, from: NotificationPlan.comebackDate(after: early, calendar: cal)!) == 10)
    var off = F.enabled
    off.inspiration = false
    for key in off.prayerEnabled.keys { off.prayerEnabled[key] = false }
    #expect(!NotificationPlan.build(days: F.days, preferences: off, now: lateNight, calendar: cal).contains { $0.kind == .comeback })
  }

  @Test func sevenDayCapAndPendingLimitKeepNearestDays() {
    let days = (19...30).map { PrayerDay(date: "2026-10-\($0)T00:00:00.000Z", times: F.times) }
    var p = F.enabled
    p.offsets = [0, 15]
    let plan = NotificationPlan.build(days: days, preferences: p, now: F.date(), calendar: F.calendar)
    let prayers = plan.filter { $0.kind == .prayerTime || $0.kind == .prayerReminder }
    #expect(prayers.count <= NotificationPlan.prayerLimit)
    // Bütçe + "uygulamayı aç" hatırlatması: iOS 64 bekleyen bildirim sınırının altında.
    #expect(plan.count <= 64)
    #expect(prayers.allSatisfy { F.calendar.component(.day, from: $0.date) < 19 + NotificationPlan.daysAhead })
    // Bütçe dolunca yakın günler kalır: ilk günün sabahı planda.
    #expect(prayers.contains { F.calendar.component(.day, from: $0.date) == 19 })
  }

  @Test func adhanOnlyOnPrayersTheUserEnabled() {
    var p = F.enabled
    p.adhanEnabled["ogle"] = true
    let prayer = build(p).filter { $0.kind == .prayerTime }
    #expect(prayer.filter(\.adhan).map(\.prayerKey) == ["ogle", "ogle", "ogle", "ogle"])  // fixture: 4 gün
    #expect(SystemNotificationDelivery.content(prayer.first { !$0.adhan }!).sound == .default)
  }

  /// Ezanı açık vakit: "15 dk önce" seçili ya da vakit bildirimi kapalı olsa da vakit girince ezanlı bildirim.
  @Test func adhanPrayerAlwaysGetsExactTimeNotification() {
    var p = F.enabled
    p.offsets = [15]
    p.prayerEnabled["yatsi"] = false
    p.adhanEnabled["yatsi"] = true
    p.adhanEnabled["ogle"] = true
    p.adhanEnabled["gunes"] = true
    let day = build(p).filter { F.calendar.component(.day, from: $0.date) == 19 }
    let yatsi = day.filter { $0.prayerKey == "yatsi" }
    #expect(yatsi.count == 1 && yatsi[0].adhan && yatsi[0].date == F.date(19, 20, 10))
    let ogle = day.filter { $0.prayerKey == "ogle" }.sorted { $0.date < $1.date }
    #expect(ogle.map(\.date) == [F.date(19, 12, 40), F.date(19, 12, 55)])
    #expect(ogle.map(\.adhan) == [false, true])
    #expect(!day.contains { $0.prayerKey == "gunes" })
    #expect(!day.contains { $0.prayerKey == "ikindi" && $0.kind == .prayerTime })
  }

  /// Her şey açıkken (iki bildirim anı, ezan, kılınmamış vakit, hatim, Ramazan geceleri) plan 64 sınırına dayanmaz.
  @Test func planNeverReachesSystemLimit() {
    var p = F.enabled
    p.offsets = [0, 15]
    p.prayerEnabled["gunes"] = true
    for key in NotificationPreferences.prayers { p.adhanEnabled[key] = true }
    let nights = RamadanNightsReminder(nights: (19...22).map { F.calendar.startOfDay(for: F.date($0)) }, kadir: F.calendar.startOfDay(for: F.date(21)))
    let missed = MissedReminder(prayers: ["ogle", "ikindi"], done: [])
    let plan = NotificationPlan.build(days: F.days, preferences: p, now: F.date(), calendar: F.calendar, verses: F.verses, hadiths: F.hadiths,
                                      religiousDays: [], hatim: HatimReminder(hour: 21, minute: 0, dailyPages: 20, targetDate: "2026-12-31"),
                                      nights: nights, missed: missed)
    #expect(plan.count <= NotificationPlan.maxPending)
    #expect(plan.contains { $0.kind == .comeback })
    #expect(plan.filter(\.isPrayer).count == NotificationPlan.prayerLimit)
  }

  /// Dua defteri: yalnız seçili günlerde, saatinde; geçmiş saat kurulmaz; çok hatırlatma vakitleri dışarıda bırakmaz.
  @Test func journalRemindersOnChosenDaysAndUnderLimit() {
    let monday = F.calendar.component(.weekday, from: F.date(19)) - 1
    let one = JournalReminder(id: "a", title: "Annem için", hour: 21, minute: 30, days: [monday])
    let plan = NotificationPlan.build(days: F.days, preferences: F.enabled, now: F.date(19, 8), calendar: F.calendar, journal: [one])
    let journal = plan.filter { $0.kind == .journal }
    #expect(!journal.isEmpty)
    #expect(journal.allSatisfy { F.calendar.component(.weekday, from: $0.date) - 1 == monday && $0.body == "Annem için" })
    #expect(journal.allSatisfy { $0.date > F.date(19, 8) })
    let many = (0..<20).map { JournalReminder(id: "\($0)", title: "d\($0)", hour: 9, minute: 0, days: Set(0...6)) }
    let full = NotificationPlan.build(days: F.days, preferences: F.enabled, now: F.date(), calendar: F.calendar, journal: many)
    #expect(full.count <= NotificationPlan.maxPending)
    #expect(full.filter(\.isPrayer).count == build().filter(\.isPrayer).count)
  }

  @Test func masterOffCancelsEveryKind() {
    #expect(build(NotificationPreferences()).isEmpty)
  }

  @Test func legacyMultipleOffsetsCannotConsumeOtherBudgets() {
    var p = F.enabled
    p.offsets = [0, 5, 10, 15, 30]
    p.prayerEnabled["gunes"] = true
    p.adhanEnabled["gunes"] = true
    let plan = build(p)
    #expect(plan.filter { $0.kind == .prayerTime || $0.kind == .prayerReminder }.count == 44)
    #expect(plan.count <= 62)
    #expect(!plan.filter { $0.prayerKey == "gunes" }.contains { $0.adhan })
    #expect(plan.contains { $0.kind == .inspiration })
  }

  @Test func reminderUsesSelectedOffsetWithoutAdhan() {
    var p = F.enabled
    p.offsets = [15]
    let first = build(p).first!
    #expect(first.kind == .prayerReminder && !first.adhan)
    #expect(first.date == F.date(19, 5, 10))
  }

  @Test func neverSchedulesPastTimes() {
    let now = F.date(19, 20, 11)
    #expect(build(now: now).allSatisfy { $0.date > now })
  }

  @Test func muteSchedulesOnlyAfterEndEvenWithoutReopening() {
    var p = F.enabled
    p.muteUntil = F.date(19, 13)
    let plan = build(p)
    #expect(!plan.isEmpty)
    #expect(plan.allSatisfy { $0.date > p.muteUntil! })
    #expect(plan.contains { $0.prayerKey == "ikindi" && $0.date == F.date(19, 16, 13) })
  }

  @Test func blackoutAndDistinctAlternatingContent() {
    let plan = build(now: F.date(19, 22, 37)).filter { $0.kind == .inspiration }
    #expect(plan.count <= 24 && !plan.isEmpty)
    #expect(plan.allSatisfy { (7..<23).contains(F.calendar.component(.hour, from: $0.date)) })
    #expect(plan.allSatisfy { F.calendar.component(.minute, from: $0.date) == 0 })
    #expect(plan.prefix(4).map(\.contentType) == ["ayet", "hadis", "ayet", "hadis"])
    #expect(Set(plan.map(\.body)).count == plan.count)
  }

  @Test func shortVerseFallsBackToHadithAndEmptyPoolsSkip() {
    let short = NotificationInspiration(id: "short", contentType: "ayet", subtitle: "", body: "abc")
    let fallback = build(verses: [short]).filter { $0.kind == .inspiration }
    #expect(fallback.allSatisfy { $0.contentType == "hadis" })
    #expect(!build(verses: [], hadiths: []).contains { $0.kind == .inspiration })
  }

  @Test func topicsKeepOnlySelectedVersesAndNoHadith() {
    var p = F.enabled
    p.inspirationTopics = ["sabir"]
    let short = (0..<4).map { NotificationInspiration(id: "t\($0)", contentType: "ayet", subtitle: "s", body: "kisa \($0)") }
    let plan = build(p, verses: short, hadiths: F.hadiths).filter { $0.kind == .inspiration }
    #expect(!plan.isEmpty)
    #expect(plan.allSatisfy { $0.contentType == "ayet" && $0.body.hasPrefix("kisa") })
  }

  @Test func frequencySlots() {
    var p = F.enabled
    let now = F.date(19, 6)
    func hours(_ f: InspirationFrequency) -> [Int] {
      p.inspirationFrequency = f
      return build(p, now: now).filter { $0.kind == .inspiration }.map { F.calendar.component(.hour, from: $0.date) }
    }
    #expect(hours(.daily).allSatisfy { $0 == 10 } && !hours(.daily).isEmpty)
    #expect(Set(hours(.twiceDaily)) == [10, 20])
    #expect(hours(.every4h).count < hours(.every2h).count)
    for f in InspirationFrequency.allCases {
      p.inspirationFrequency = f
      #expect(build(p, now: now).count <= NotificationPlan.maxPending)
    }
    p.inspirationFrequency = .twiceDaily
    let slots = NotificationPlan.inspirationSlots(now: F.date(19, 11), calendar: F.calendar, frequency: .twiceDaily)
    #expect(slots.first == F.date(19, 20))
  }

  @Test func topicPreferencesRoundTrip() {
    let entries = ["INSPIRATION_TOPICS": #"["sabir","yok","sabir","umut"]"#, "INSPIRATION_FREQUENCY": "daily"]
    let p = NotificationPreferences.read(get: { entries[$0] })
    #expect(p.inspirationFrequency == .daily)
    #expect(p.inspirationTopics == TopicCatalog.valid(["sabir", "umut"]))
    #expect(NotificationPreferences.read(get: { _ in nil }).inspirationTopics.isEmpty)
  }

  @Test func fridayTimesMatchRN() {
    let friday = build(now: F.date(22, 12)).filter { $0.kind == .friday }
    #expect(friday.map(\.date) == [F.date(22, 20), F.date(23, 9)])
  }

  @Test func religiousDayMorningSurvivesAfterMidnight() {
    let day = ReligiousDay(id: "example", name: "day", date: F.date(21), hijriDate: "date")
    let plan = NotificationPlan.build(days: F.days, preferences: F.enabled, now: F.date(21, 3), calendar: F.calendar,
      verses: F.verses, hadiths: F.hadiths, religiousDays: [day])
    #expect(plan.filter { $0.kind == .religiousDay }.map(\.date) == [F.date(21, 8)])
  }

  @Test func religiousDayReservesSlots() {
    let day = ReligiousDay(id: "example", name: "day", date: F.date(21), hijriDate: "date")
    let plan = NotificationPlan.build(days: F.days, preferences: F.enabled, now: F.date(), calendar: F.calendar,
      verses: F.verses, hadiths: F.hadiths, religiousDays: [day])
    let religious = plan.filter { $0.kind == .religiousDay }
    #expect(religious.map(\.date) == [F.date(20, 20), F.date(21, 8)])
    #expect(plan.count <= 62)
  }

  @Test func alarmCoverageSkipsOnlyExactTime() {
    var p = F.enabled
    p.offsets = [0, 15]
    let plan = NotificationPlan.build(days: F.days, preferences: p, now: F.date(), calendar: F.calendar, alarmCovered: ["imsak"])
    #expect(!plan.contains { $0.prayerKey == "imsak" && $0.offset == 0 })
    #expect(plan.contains { $0.prayerKey == "imsak" && $0.offset == 15 })
  }

  @Test func daylightSavingUsesLocalPrayerClock() {
    var cal = F.calendar
    cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let days = [PrayerDay(date: "2026-10-25", times: F.times)]
    let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 25))!
    let first = NotificationPlan.build(days: days, preferences: F.enabled, now: now, calendar: cal).first!
    #expect(cal.component(.hour, from: first.date) == 5)
    #expect(cal.component(.minute, from: first.date) == 25)
  }

  @Test func throttleAndMissingPending() {
    let now = F.date(), last = now.timeIntervalSince1970 * 1000
    #expect(!NotificationPlan.shouldRefresh(last: last, now: now.addingTimeInterval(3600), force: false, hasPending: true))
    #expect(NotificationPlan.shouldRefresh(last: last, now: now.addingTimeInterval(48 * 3600), force: false, hasPending: true))
    #expect(NotificationPlan.shouldRefresh(last: last, now: now, force: true, hasPending: true))
    #expect(NotificationPlan.shouldRefresh(last: last, now: now, force: false, hasPending: false))
  }

  @Test func payloadRetainsLongBodyAndArabic() {
    let body = String(repeating: "long text ", count: 40)
    let content = SystemNotificationDelivery.content(.init(id: "test", date: F.date(), kind: .inspiration,
      title: "title", subtitle: "source", body: body, arabic: "عربي"))
    #expect(content.body != body)
    #expect(content.categoryIdentifier == "spiritual_reminder")
    let payload = NotificationPayload(content.userInfo)
    #expect(payload.inspiration?.text == body && payload.inspiration?.arabic == "عربي")
  }
}

@MainActor
struct ReligiousCalendarTests {
  /// RN utils/__tests__/hijri.test.ts ile aynı girdiler.
  @Test func knownJulianDayAndRoundTrips() {
    let cal = NotificationFixtures.calendar
    #expect(HijriMath.julian(date: cal.date(from: DateComponents(year: 2000, month: 1, day: 1))!, calendar: cal) == 2451545)
    for jdn in stride(from: 2460000, to: 2462000, by: 37) {
      #expect(HijriMath.julian(date: HijriMath.date(jdn, calendar: cal), calendar: cal) == jdn)
    }
    for year in 1440...1460 {
      for month in 1...12 {
        for day in [1, 29] { #expect(HijriMath.hijri(HijriMath.julian(year, month, day)) == .init(year: year, month: month, day: day)) }
      }
    }
  }

  @Test func calibratesAgainstDiyanetAndBuildsRegaib() {
    let cal = NotificationFixtures.calendar
    let date = cal.date(from: DateComponents(year: 2026, month: 2, day: 19))!
    #expect(abs(HijriMath.julian(1447, 9, 1) - HijriMath.julian(date: date, calendar: cal)) <= 1)
    let calendar = ReligiousCalendar(cache: .init(year: 2026, fetchedAt: 0, days: ["2026-02-19": [1447, 9, 1]]), calendar: cal)
    #expect(calendar.date(year: 1447, month: 9, day: 1) == date)
    #expect(calendar.hijri(date) == .init(year: 1447, month: 9, day: 1))
    #expect(calendar.religiousDays(now: date).filter { $0.id.hasPrefix("regaib_") }.allSatisfy { cal.component(.weekday, from: $0.date) == 5 })
  }
}

@MainActor
struct AdhanTimingTests {
  @Test func dedupesForNinetySecondsAndNeverPlaysSunriseOrMuted() {
    let now = NotificationFixtures.date()
    var p = NotificationFixtures.enabled
    // Varsayılan kapalı: kullanıcı açmadan çalmaz.
    #expect(!AdhanTiming.allowed(key: "ogle", preferences: p, now: now, lastKey: nil, lastDate: nil))
    p.adhanEnabled["ogle"] = true
    #expect(!AdhanTiming.allowed(key: "ogle", preferences: p, now: now, lastKey: "ogle", lastDate: now.addingTimeInterval(-89)))
    #expect(AdhanTiming.allowed(key: "ogle", preferences: p, now: now, lastKey: "ogle", lastDate: now.addingTimeInterval(-90)))
    p.adhanEnabled["gunes"] = true
    #expect(!AdhanTiming.allowed(key: "gunes", preferences: p, now: now, lastKey: nil, lastDate: nil))
    p.muteUntil = now.addingTimeInterval(60)
    #expect(!AdhanTiming.allowed(key: "ogle", preferences: p, now: now, lastKey: nil, lastDate: nil))
  }

  @Test func nextUsesActualTomorrowTimes() {
    let next = AdhanTiming.next(days: NotificationFixtures.days, now: NotificationFixtures.date(19, 23), calendar: NotificationFixtures.calendar)
    #expect(next?.key == "imsak" && next?.date == NotificationFixtures.date(20, 5, 25))
  }

  /// Sistem, ses bitti bloğunu arka plan kuyruğunda çağırır; blok MainActor'a bağlı kalırsa uygulama çöker (1.3.2 (3)).
  @Test func shortAdhanCompletionFromBackgroundQueueStopsPlayer() async throws {
    let store = NotificationStore.shared
    let previous = store.preferences
    store.update { $0.adhanEnabled["ogle"] = true; $0.muteUntil = nil }
    defer { store.update { $0 = previous } }
    let player = AdhanPlayer.shared
    await player.activate()
    #expect(player.play("ogle"))
    #expect(player.activePrayer == "ogle")
    for _ in 0..<150 where player.activePrayer != nil { try await Task.sleep(for: .milliseconds(100)) }
    #expect(player.activePrayer == nil)
    player.stop()
  }
}

@MainActor
final class FakeNotificationDelivery: NotificationDelivery {
  var status = NotificationPermission.allowed
  var notices: [PlannedNotification] = []
  var grants = true
  var failAdd = false
  var failAlternating = false
  var attempts = 0
  var afterAdd: (() -> Void)?
  func permission() async -> NotificationPermission { status }
  func requestPermission() async throws -> Bool { grants }
  func pending() async -> [PendingNotice] { notices.map { .init(id: $0.id, type: $0.kind.rawValue) } }
  func removePending() { notices.removeAll() }
  func remove(_ identifiers: [String]) { notices.removeAll { identifiers.contains($0.id) } }
  func identifier(_ notice: PlannedNotification) -> String { notice.id }
  func add(_ notice: PlannedNotification) async throws {
    attempts += 1
    if failAdd || (failAlternating && attempts % 2 == 0) { throw URLError(.unknown) }
    // Sistem gibi: aynı kimlikle eklenen eskisinin yerini alır.
    notices.removeAll { $0.id == notice.id }
    notices.append(notice)
    afterAdd?()
  }
}

@MainActor
struct NotificationStoreTests {
  typealias F = NotificationFixtures
  func store(_ delivery: FakeNotificationDelivery, days: @escaping () async -> [PrayerDay] = { F.days }) -> NotificationStore {
    NotificationStore(preferences: F.enabled, delivery: delivery, now: { F.date() }, loadDays: days,
      loadPools: { ([], []) }, loadCalendar: { ReligiousCalendar() }, persists: false)
  }

  /// Yeniden kurma yarıda kalsa (ekleme hatası, süre dolması) telefonda eski plan durur; önce hepsi silinmez.
  @Test func failedRebuildKeepsExistingPlan() async {
    let delivery = FakeNotificationDelivery()
    let store = store(delivery)
    await store.reschedule(force: true)
    let before = delivery.notices.map(\.id).sorted()
    #expect(!before.isEmpty)
    delivery.failAdd = true
    await store.reschedule(force: true)
    #expect(delivery.notices.map(\.id).sorted() == before)
  }

  /// Yeni planda olmayan eski bildirimler silinir, aynı kimlikliler çoğalmaz.
  @Test func rebuildRemovesStaleAndDoesNotDuplicate() async {
    let delivery = FakeNotificationDelivery()
    let store = store(delivery)
    delivery.notices = [PlannedNotification(id: "prayer.1.eski.0", date: F.date(19, 23), kind: .prayerTime, title: "x", body: "x")]
    await store.reschedule(force: true)
    let ids = delivery.notices.map(\.id)
    #expect(!ids.contains("prayer.1.eski.0"))
    #expect(Set(ids).count == ids.count)
  }

  /// Throttle içinde aynı girdilerle yeniden kurulmaz; gün değişince (girdi değişti) beklemeden kurulur.
  @Test func changedInputsRebuildInsideThrottle() async {
    let d = FakeNotificationDelivery()
    var clock = F.date(19, 1)
    var loads = 0
    let s = NotificationStore(preferences: F.enabled, delivery: d, now: { clock }, loadDays: { loads += 1; return F.days },
      loadPools: { ([], []) }, loadCalendar: { ReligiousCalendar() }, persists: false)
    await s.reschedule()
    #expect(loads == 1)
    clock = F.date(19, 9)
    await s.reschedule()
    #expect(loads == 1)
    clock = F.date(20, 9)
    await s.reschedule()
    #expect(loads == 2)
  }

  @Test func permissionDeniedDoesNotLoadOrSchedule() async {
    let d = FakeNotificationDelivery()
    d.status = .denied
    var loads = 0
    let s = store(d, days: { loads += 1; return F.days })
    await s.reschedule(force: true)
    #expect(loads == 0 && d.notices.isEmpty)
    d.grants = false
    #expect(await s.setEnabled(true) == false)
  }

  @Test func disableDuringDeliveryCannotReinstallStalePlan() async {
    let d = FakeNotificationDelivery()
    let actual = store(d)
    var disabled = false
    d.afterAdd = {
      if !disabled { disabled = true; actual.update { $0.enabled = false } }
    }
    await actual.reschedule(force: true)
    #expect(d.notices.isEmpty)
    #expect(!actual.preferences.enabled)
  }

  @Test func missingDaysPreservesPreviousPlan() async {
    let d = FakeNotificationDelivery()
    d.notices = [.init(id: "existing", date: F.date(20), kind: .prayerTime)]
    let s = store(d, days: { [] })
    await s.reschedule(force: true)
    #expect(d.notices.map(\.id) == ["existing"])
  }

  /// Önce başarılı bir plan kurar (throttle damgası taze), sonra eski ezanlı bildirim bırakır.
  func stalePlan(_ d: FakeNotificationDelivery, _ s: NotificationStore) async {
    await s.reschedule(force: true)
    d.notices = [.init(id: "stale", date: F.date(20), kind: .prayerTime, prayerKey: "ogle", adhan: true)]
  }

  @Test func forcedRefreshSurvivesPlainRescheduleDuringLoad() async {
    let d = FakeNotificationDelivery()
    var s: NotificationStore!
    var interrupt = false
    s = store(d, days: {
      // Yenileme sürerken uygulama öne gelir: zorlamasız reschedule() araya girer.
      if interrupt { interrupt = false; Task { await s.reschedule() }; await Task.yield() }
      return F.days
    })
    await stalePlan(d, s)
    interrupt = true
    await s.reschedule(force: true)
    #expect(!d.notices.contains { $0.id == "stale" })
    #expect(d.notices.contains { $0.kind == .prayerTime })
  }

  @Test func forcedRefreshThatFailsOfflineIsRetriedWithoutThrottle() async {
    let d = FakeNotificationDelivery()
    var offline = false
    let s = store(d, days: { offline ? [] : F.days })
    await stalePlan(d, s)
    offline = true
    await s.reschedule(force: true)
    #expect(d.notices.map(\.id) == ["stale"])
    offline = false
    await s.reschedule()
    #expect(!d.notices.contains { $0.id == "stale" })
  }

  @Test func settingChangeInvalidatesThrottleBeforeRescheduleRuns() async {
    let d = FakeNotificationDelivery(), s = store(d)
    await stalePlan(d, s)
    // update() içindeki Task hiç çalışmasa da (uygulama kapandı) sonraki reschedule() yeniden kurar.
    s.update { $0.adhanEnabled["ogle"] = false }
    await s.reschedule()
    #expect(!d.notices.contains { $0.id == "stale" || $0.adhan })
  }

  @Test func prayerNoticesAreInstalledBeforeContentDownload() async {
    let d = FakeNotificationDelivery()
    d.notices = [.init(id: "stale", date: F.date(20), kind: .prayerTime, prayerKey: "ogle", adhan: true)]
    var duringDownload: [PlannedNotification] = []
    let s = NotificationStore(preferences: F.enabled, delivery: d, now: { F.date() }, loadDays: { F.days },
      loadPools: { duringDownload = d.notices; return (F.verses, F.hadiths) }, loadCalendar: { ReligiousCalendar() }, persists: false)
    await s.reschedule(force: true)
    #expect(!duringDownload.isEmpty && duringDownload.allSatisfy(\.isPrayer))
    #expect(!duringDownload.contains { $0.id == "stale" })
    #expect(d.notices.contains { $0.kind == .inspiration })
    #expect(d.notices.count <= NotificationPlan.budget)
  }

  @Test func adhanToggleReplacesPendingSounds() async {
    let d = FakeNotificationDelivery(), s = store(d)
    s.update { $0.adhanEnabled["ogle"] = true }
    await s.reschedule()
    #expect(d.notices.contains { $0.adhan })
    s.update { $0.adhanEnabled["ogle"] = false }
    await s.reschedule()
    #expect(!d.notices.isEmpty && !d.notices.contains { $0.adhan })
  }

  /// Vakit ezanı 6 saniye; iOS 30 saniyeyi aşan bildirim sesini çalmaz.
  @Test func notificationAdhanSoundIsSixSeconds() throws {
    for name in ["notif_ezan"] + AdhanSound.prayers.map({ AdhanSound.name($0) }) {
      let url = try #require(Bundle.main.url(forResource: name, withExtension: "caf"), "\(name)")
      let file = try AVAudioFile(forReading: url)
      let seconds = Double(file.length) / file.fileFormat.sampleRate
      #expect(abs(seconds - AdhanPlayer.maxDuration) <= 0.1, "\(name)")
      #expect(seconds < 30)
    }
  }

  /// Her vakit kendi ezanını çalar; güneş ve vakit dışı genel ses.
  @Test func eachPrayerHasItsOwnAdhanSound() {
    #expect(AdhanSound.name("ogle") == "notif_ezan_ogle")
    #expect(AdhanSound.name("yatsi") == "notif_ezan_yatsi")
    #expect(AdhanSound.name("gunes") == "notif_ezan")
    #expect(AdhanSound.name(nil) == "notif_ezan")
  }

  @Test func testNotificationIsAddedAfterReschedule() async {
    let d = FakeNotificationDelivery(), s = store(d)
    #expect(await s.sendTest())
    #expect(d.notices.last?.id.hasPrefix("test.") == true)
    #expect(d.notices.last?.date == F.date().addingTimeInterval(2))
  }

  @Test func failedAddsAreRetriedWithoutThrottle() async {
    let d = FakeNotificationDelivery(), s = store(d)
    d.failAdd = true
    await s.reschedule(force: true)
    #expect(s.lastError != nil)
    d.failAdd = false
    await s.reschedule()
    #expect(!d.notices.isEmpty && s.lastError == nil)
  }

  @Test func partialFailureInvalidatesPreviousSuccessTimestamp() async {
    let d = FakeNotificationDelivery(), s = store(d)
    await s.reschedule(force: true)
    d.failAlternating = true
    await s.reschedule(force: true)
    let before = d.attempts
    #expect(!d.notices.isEmpty && s.lastError != nil)
    d.failAlternating = false
    await s.reschedule()
    #expect(d.attempts > before && s.lastError == nil)
  }

  @Test func testHostNeverSendsBackendRequests() async {
    #expect(DebugLaunch.isIsolated)
    do {
      _ = try await APIClient.shared.send("GET", "/health")
      Issue.record("Test host must block network before creating a request")
    } catch APIError.network(let error) {
      #expect(error.code == .notConnectedToInternet)
    } catch { Issue.record("Unexpected error: \(error)") }
  }
}

@MainActor
struct NotificationNavigationTests {
  @Test func coldStartDeduplicatesAndKeepsFullText() {
    var saved: String?
    var navigations = 0
    let nav = NotificationNavigation(readLast: { saved }, writeLast: { saved = $0 }, openHome: { navigations += 1 })
    let body = String(repeating: "full text ", count: 40)
    let payload = NotificationPayload(["type": "spiritual_reminder", "body": body, "contentType": "hadis", "subtitle": "source"])
    #expect(nav.receive(payload, id: "one"))
    #expect(!nav.receive(payload, id: "one"))
    #expect(nav.inspiration?.text == body && nav.inspiration?.kind == .hadith)
    #expect(navigations == 1 && nav.homeRequest == 1)
    let relaunched = NotificationNavigation(readLast: { saved }, writeLast: { saved = $0 }, openHome: {})
    #expect(!relaunched.receive(payload, id: "one"))
    #expect(nav.receive(payload, id: "two"))
    nav.clear()
    #expect(nav.inspiration == nil)
  }

  @Test func malformedNotificationIsNotMarkedHandled() {
    var written = false
    let nav = NotificationNavigation(readLast: { nil }, writeLast: { _ in written = true }, openHome: {})
    #expect(!nav.receive(NotificationPayload(["type": "spiritual_reminder"]), id: "empty"))
    #expect(!written && nav.inspiration == nil)
  }
}

@MainActor
struct NoticeHistoryTests {
  let now = Date(timeIntervalSince1970: 2_000_000_000)
  func entry(_ id: String, _ age: Int) -> NoticeEntry {
    NoticeEntry(id: id, type: "prayer_time", title: "test", subtitle: "", body: "", date: now.addingTimeInterval(-Double(age)))
  }

  @Test func newestUniqueOnly() {
    let input = [entry("a", 30), entry("a", 10), entry("b", 15), entry("old", 7 * 86400), entry("future", -1)]
    #expect(NoticeHistory.recent(input, now: now, cleared: .distantPast) == [entry("a", 10), entry("b", 15)])
    #expect(NoticeHistory.recent(input, now: now, cleared: now.addingTimeInterval(-15)) == [entry("a", 10)])
    #expect(NoticeHistory.recent(input, now: now, cleared: now).isEmpty)
  }

  @Test func boundedAndGrouped() {
    let input = (1...120).map { entry(String($0), $0) }
    let result = NoticeHistory.recent(Array(input.reversed()), now: now, cleared: .distantPast)
    #expect(result == Array(input.prefix(100)))
    #expect(result.first?.group == 1)
  }
}
