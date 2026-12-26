import Foundation
import Testing
@testable import Salah

/// Widget URL'leri (mobile/widget-src/Extension) ve RN App.tsx `handleUrl` ile aynı eşleme.
@MainActor
struct AppLinksTests {
  func target(_ s: String) -> AppLinks.Target? { AppLinks.target(for: URL(string: s)!) }

  @Test func widgetURLs() {
    #expect(target("salah://home") == .home(nil))
    #expect(target("salah://alarms") == .home(.alarms))
    #expect(target("salah://hutbe") == .home(.hutbe))
    #expect(target("salah://qibla") == .home(.qibla))
    #expect(target("salah://istatistik") == .tracker(nil, insights: true))
    #expect(target("salah://tracker/quran") == .tracker(.quran, insights: false))
    #expect(target("com.onur6541.salah://tracker/sadaka") == .tracker(.sadaka, insights: false))
  }

  @Test func organizationBoardNotificationLink() {
    let org = "3F2504E0-4F89-41D3-9A0C-0305E82C3301", item = "6BA7B810-9DAD-11D1-80B4-00C04FD430C8"
    #expect(target("salah://organizations?org=\(org)&item=\(item)") == .home(.memberItem(org.lowercased(), item.lowercased())))
    #expect(target("salah://organizations?org=x&item=\(item)") == .home(.organizations))
    #expect(target("salah://organizations?org=\(org)") == .home(.organizations))
    #expect(target("salah://organizations") == .home(.organizations))
  }

  @Test func newFeatureLinks() {
    #expect(target("salah://kaza") == .home(.kaza))
    #expect(target("salah://zikir") == .home(.dhikr))
    #expect(target("salah://seri/k7m2qpxa") == .home(.circles))
    #expect(StreakCircleAPI.pendingCode == "K7M2QPXA")
    StreakCircleAPI.pendingCode = nil
  }

  @Test func organizationNotificationsOpenExactContent() {
    let org = "12345678-1234-4321-8123-123456789abc"
    let item = "22345678-1234-4321-8123-123456789abc"
    let event = OrgLogic.ActivityTarget(kind: .event, id: UUID(uuidString: item)!)
    #expect(target("salah://organizations/\(org)/event/\(item)") == .home(.orgActivity(org, event)))
    #expect(target("salah://organizations/\(org)/hatim/invalid") == nil)
    #expect(target("salah://organizations/\(org)/invite/\(item)") == nil)
  }

  @Test func unknownIgnored() {
    #expect(target("salah://tracker/unknown") == .tracker(nil, insights: false))
    #expect(target("salah://paywall") == .plus)
    #expect(target("salah://plus") == .plus)
    #expect(target("https://onur-yilmaz.com/home") == nil)
  }
}

@MainActor
struct AuditFixTests {
  @Test func mushafLink() {
    #expect(AppLinks.target(for: URL(string: "salah://mushaf")!) == .mushaf)
  }

  @Test func permanentRejectionRule() {
    func rejects(_ status: Int) -> Bool { OfflineQueue.isPermanentRejection(APIError.http(status: status, body: Data())) }
    for status in [400, 404, 409, 422] { #expect(rejects(status)) }
    for status in [401, 403, 408, 429, 500, 503] { #expect(!rejects(status)) }
    #expect(!OfflineQueue.isPermanentRejection(APIError.network(URLError(.timedOut))))
    #expect(!OfflineQueue.isPermanentRejection(APIError.decoding(URLError(.unknown))))
  }

  @Test func widgetPendingPrayerReadsOldAndNewFormat() {
    let new = WidgetPendingPrayer(id: "asr", kaza: false, date: "2026-12-25", owner: "u1")
    #expect(WidgetPendingPrayer.decode("fajr,fajr:kaza,\(new.encoded),x") == [
      .init(id: "fajr", kaza: false), .init(id: "fajr", kaza: true), new,
    ])
  }

  @Test func ramadanMarksStayWithTheirAccount() {
    let marks = ["2026-02-20": true, "2026-02-20|A": false, "2026-02-21|B": true]
    let split = WidgetBridge.splitRamadanMarks(marks, account: "A")
    #expect(split.take == ["2026-02-20": false])
    #expect(split.keep == ["2026-02-21|B": true])
  }

  /// Namaz günü 04:00'te değil imsakta başlar (yazın daha erken, kışın daha geç).
  @Test(arguments: [
    ("03:24", "03:23", "2026-06-20"), ("03:24", "03:24", "2026-06-21"),
    ("06:50", "06:49", "2026-06-20"), ("06:50", "06:50", "2026-06-21"),
    ("23:40", "00:10", "2026-06-21"), ("", "03:59", "2026-06-20"), ("", "04:00", "2026-06-21"),
  ])
  func prayerDayStartsAtImsak(_ imsak: String, _ clock: String, _ expected: String) {
    let day = PrayerZone.calendar.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 12))!
    #expect(islamicDateString(timeOn(clock, day), imsak: imsak) == expected)
  }

  @Test func legacyServerDayChangesAtFourInIstanbul() {
    let f = ISO8601DateFormatter()
    #expect(GamificationStore.legacyServerDay(f.date(from: "2026-12-25T00:59:00Z")!) == "2026-12-24")
    #expect(GamificationStore.legacyServerDay(f.date(from: "2026-12-25T01:00:00Z")!) == "2026-12-25")
  }

  @Test func calendarStaysGregorian() {
    var user = Calendar(identifier: .buddhist)
    user.firstWeekday = 2
    let c = PrayerZone.gregorian(like: user)
    #expect(c.identifier == .gregorian)
    #expect(c.firstWeekday == 2)
    #expect(c.timeZone == user.timeZone)
  }

  @Test func overflowDropsFarthestContentFirst() {
    func notice(_ id: String, _ type: String, _ day: Double) -> PendingNotice {
      .init(id: id, type: type, date: Date(timeIntervalSince1970: day))
    }
    let pending = [notice("near", "verse", 1), notice("far", "verse", 9), notice("prayer", "prayer_time", 10)]
    #expect(NotificationStore.overflow(pending: pending, adding: ["prayer", "new"], limit: 3) == ["far"])
    #expect(NotificationStore.overflow(pending: pending, adding: ["prayer"], limit: 3).isEmpty)
  }

  @Test func signatureIgnoresCollectionOrder() {
    var a = NotificationPreferences(), b = NotificationPreferences()
    a.prayerEnabled = ["imsak": true, "ogle": false]
    b.prayerEnabled = Dictionary(minimumCapacity: 64)
    b.prayerEnabled["ogle"] = false
    b.prayerEnabled["imsak"] = true
    #expect(a.signature == b.signature)
    b.prayerEnabled["ogle"] = true
    #expect(a.signature != b.signature)
  }

  @Test func arabicDigitsParse() {
    #expect(ZakatCalc.latinDigits("١٢٫٥") == "12,5")
    #expect(ZakatCalc.latinDigits("۴۲") == "42")
  }

  @Test func assistantHistoryRespectsServerLimits() {
    let messages = (0..<25).map { AssistantModel.Message(role: .user, text: "\($0)") }
      + [AssistantModel.Message(role: .model, text: String(repeating: "😀", count: 1500))]
    let history = AssistantModel.history(messages)
    #expect(history.count == 20)
    #expect((history.last?["text"]?.stringValue?.utf16.count ?? 9999) <= 2000)
  }

  @Test func weeklyDatesKeepTheirCalendarDay() {
    let cal = PrayerZone.deviceCalendar
    let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 12))!
    for raw in ["2026-10-18", "2026-10-17T21:00:00.000Z", "2026-10-18T00:00:00.000Z"] {
      let daily: JSONValue = .array([["date": .string(raw), "prayer_count": .number(5)]])
      #expect(WeekDay.build(daily: daily, dayNames: [], now: now).last?.full == true)
    }
  }
}
