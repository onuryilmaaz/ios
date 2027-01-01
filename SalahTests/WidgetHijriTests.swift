import Foundation
import Testing
@testable import Salah

struct WidgetHijriTests {
  /// Widget'a yazılan gün, uygulamanın takvimiyle (Diyanet kaydı öncelikli) aynı olmalı.
  @MainActor @Test func widgetTextsFollowTheAppCalendar() throws {
    let cache = ReligiousCalendar.Cache(year: 2027, fetchedAt: 0, days: ["2027-01-01": [1448, 7, 22], "2027-01-02": [1448, 7, 23]])
    let calendar = ReligiousCalendar(cache: cache)
    let zone = PrayerZone.calendar
    let now = try #require(zone.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 23, minute: 59)))
    let days = WidgetBridge.hijriDays(calendar, now: now, days: 40)
    #expect(days.count == 40)
    #expect(days["2027-01-01"] == "22 \(HijriCalendarText.monthName(7)) 1448")
    #expect(days["2027-01-02"] == "23 \(HijriCalendarText.monthName(7)) 1448")
    #expect(WidgetBridge.hijriParts(calendar, now: now, days: 2)["2027-01-01"] == ["22", HijriCalendarText.monthName(7), "1448"])
    // Kaydın dışındaki gün son bilinen tarihten devam eder.
    #expect(days["2027-01-03"] == "24 \(HijriCalendarText.monthName(7)) 1448")
  }
}
