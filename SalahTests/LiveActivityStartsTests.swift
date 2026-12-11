import Foundation
import Testing
@testable import Salah

@MainActor
struct LiveActivityStartsTests {
  let times = PrayerTimes(imsak: "05:25", gunes: "06:49", ogle: "12:55", ikindi: "16:13", aksam: "18:51", yatsi: "20:10")
  let cal = Calendar.current

  func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: d))! }
  func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))! }
  var days: [(day: Date, times: PrayerTimes)] { (1...3).map { (day(1 + $0 - 1), times) } }
  let alert: (String, String, Date) -> (title: String, body: String) = { ("\($0)", "\($1)@\(formatHHMM($2))") }

  @Test func buildsFivePrayersPerDayWithoutSunrise() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), alert: alert)
    #expect(list.count == 15)
    #expect(list.map(\.prayerName).prefix(5) == ["Sabah", "Öğle", "İkindi", "Akşam", "Yatsı"])
    #expect(!list.contains { $0.prayerName == "Güneş" })
    #expect(list[0].mode == "current")
    #expect(list[0].title == "Sabah")
    #expect(list[0].body == "Güneş@06:49")
    #expect(list[0].start == list[0].at)
  }

  @Test func yatsiEndsNextDayImsak() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), alert: alert)
    let yatsi = list.first { $0.prayerName == "Yatsı" }!
    #expect(yatsi.end == at(2, 5, 25))
    #expect(yatsi.nextPrayer == "Sabah")
  }

  @Test func skipsPastEntries() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 13, 0), alert: alert)
    #expect(list.first?.prayerName == "İkindi")
  }

  @Test func coveredEntriesAreDropped() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 13, 0), coveredUntil: at(1, 18, 51), alert: alert)
    #expect(list.first?.prayerName == "Yatsı")
  }

  @Test func ramadanDaysUseIftarAndSahur() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), ramadan: { _ in true }, alert: alert)
    #expect(list.map(\.prayerName).prefix(3) == ["İftar", "Sahur", "İftar"])
    #expect(list[0].mode == "upcoming")
    #expect(list[0].title == "Sahur")
    #expect(list[1].title == "İftar")
    #expect(list[1].end == at(2, 5, 25))
    // Son gün: yarın yok, akşam normal girişe döner.
    #expect(list.last?.prayerName == "Akşam")
  }

  @Test func capsAtLimit() {
    let many = (0..<20).map { (day: cal.date(byAdding: .day, value: $0, to: day(1))!, times: times) }
    let list = LiveActivityStarts.build(days: many, now: at(1, 0, 30), horizonDays: 20, alert: alert)
    #expect(list.count == LiveActivityStarts.maxEntries)
  }

  @Test func everyEntryCarriesFollowWindowStartingAtItsEnd() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), alert: alert)
    for e in list.dropLast(1) {
      let f = e.follow
      #expect(f != nil)
      if e.prayerName == "Sabah" {
        #expect(f?.mode == .upcoming && f?.prayerName == "Öğle" && f!.end > e.end)
      } else {
        #expect(f?.start == e.end)
      }
    }
  }

  @Test func yatsiFollowsNextDaySabah() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), alert: alert)
    let yatsi = list.first { $0.prayerName == "Yatsı" }!
    #expect(yatsi.follow?.prayerName == "Sabah")
    #expect(yatsi.follow?.mode == .current)
    #expect(yatsi.follow?.start == at(2, 5, 25))
    #expect(yatsi.follow?.end == at(2, 6, 49))
    #expect(yatsi.follow?.nextPrayer == "Güneş")
    let s = yatsi.contentState
    #expect(s.followName == "Sabah" && s.followEndMs == at(2, 6, 49).timeIntervalSince1970 * 1000)
  }

  @Test func ramadanFollowsIftarAndSahur() {
    let list = LiveActivityStarts.build(days: days, now: at(1, 0, 30), ramadan: { _ in true }, alert: alert)
    #expect(list[0].follow?.prayerName == "Sahur")
    #expect(list[0].follow?.end == at(2, 5, 25))
    #expect(list[1].prayerName == "Sahur")
    #expect(list[1].follow?.prayerName == "İftar")
    #expect(list[1].follow?.end == at(2, 18, 51))
    #expect(list[1].follow?.mode == .upcoming)
  }

  @Test func contentStateJsonOmitsNilFollow() {
    let w = PrayerWindow(mode: .current, prayerName: "Öğle", start: at(1, 12, 55), end: at(1, 16, 13), nextPrayer: "İkindi")
    let plain = PrayerLiveActivity.state(w)
    #expect(plain.followName == nil && plain.followEndMs == nil)
    guard case .object(let o) = plain.json else { Issue.record("object bekleniyordu"); return }
    #expect(o["followName"] == nil && o["followEndMs"] == nil)
    let f = PrayerWindow(mode: .current, prayerName: "İkindi", start: at(1, 16, 13), end: at(1, 18, 51), nextPrayer: "Akşam")
    guard case .object(let o2) = PrayerLiveActivity.state(w, follow: f).json else { Issue.record("object bekleniyordu"); return }
    #expect(o2["followName"] != nil && o2["followEndMs"] != nil && o2["followMode"] != nil && o2["followStartMs"] != nil)
  }

  @Test func contentStateDecodesWithoutFollowFields() throws {
    let json = #"{"prayerName":"Öğle","nextPrayer":"İkindi","endTimeMs":1000,"mode":"current","startTimeMs":0}"#
    let s = try JSONDecoder().decode(SitePongActivityAttributes.ContentState.self, from: Data(json.utf8))
    #expect(s.followName == nil && s.followEndMs == nil)
  }

  @Test func followWindowCrossesMidnight() {
    let w = PrayerWindow.compute(times, completed: [], now: at(1, 22, 0), tomorrow: times)
    #expect(w.prayerName == "Yatsı")
    let f = PrayerLiveActivity.followWindow(after: w, times: times, completed: [], now: at(1, 22, 0), tomorrow: times)
    #expect(f.prayerName == "Sabah" && f.mode == .current)
    #expect(f.end == at(2, 6, 49))
  }

  @Test func followWindowSameDay() {
    let w = PrayerWindow.compute(times, completed: [], now: at(1, 13, 0), tomorrow: times)
    let f = PrayerLiveActivity.followWindow(after: w, times: times, completed: [], now: at(1, 13, 0), tomorrow: times)
    #expect(f.prayerName == "İkindi" && f.mode == .current && f.end == at(1, 18, 51))
  }
}
