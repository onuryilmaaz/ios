import Foundation
import Testing

@testable import Salah

@MainActor
struct DayStripTests {
  @Test func arrowsStayInsideTheStrip() throws {
    let calendar = Calendar.current
    let today = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)))
    let days = DayStrip.days(today: today)
    #expect(days.count == 14)
    #expect(days.last == today)
    #expect(DayStrip.neighbor(of: today, by: 1, in: days) == nil)
    #expect(DayStrip.neighbor(of: days[0], by: -1, in: days) == nil)
    #expect(DayStrip.neighbor(of: days[11], by: -1, in: days) == days[10])
  }
}
