import Foundation
import Testing
@testable import Salah

/// Apple Watch (v2, yalnız gösterir): durum paketi, sıradaki vakit, kalan süre, güvenlik durumları ve ortak saf kod.
@MainActor
struct WatchTests {
  let times = PrayerTimes(imsak: "05:25", gunes: "06:49", ogle: "12:55", ikindi: "16:13", aksam: "18:51", yatsi: "20:10")

  func at(_ hhmm: String, day: Int = 1) -> Date {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    return Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: day, hour: p[0], minute: p[1]))!
  }

  func state(zone: String? = TimeZone.current.identifier, updatedAt: Date? = nil, from: Int = 1, count: Int = 31) -> WatchState {
    let days = (0..<count).map { i -> WatchState.Day in
      let d = Calendar.current.date(byAdding: .day, value: i, to: at("00:00", day: from))!
      return WatchState.Day(date: WatchState.dateKey(d), imsak: times.imsak, gunes: times.gunes, ogle: times.ogle,
                            ikindi: times.ikindi, aksam: times.aksam, yatsi: times.yatsi)
    }
    return WatchState(
      language: "ar", appColor: .init(preset: "custom", custom: "#1F7356"), district: "Kocaeli", timeZone: zone, days: days,
      updatedAt: Int((updatedAt ?? at("12:00")).timeIntervalSince1970 * 1000))
  }

  // MARK: - Durum paketi

  @Test func stateRoundTrip() throws {
    let s = state()
    let data = try #require(WatchState.encode(s))
    #expect(WatchState.decode(data) == s)
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    for key in ["version", "language", "appColor", "district", "timeZone", "days", "updatedAt"] {
      #expect(json[key] != nil)
    }
    #expect((json["days"] as? [[String: Any]])?.count == 31)
    #expect(json["completed"] == nil && json["signedIn"] == nil)
  }

  @Test func sameContentIgnoresUpdatedAt() {
    var a = state()
    var b = state()
    b.updatedAt += 5000
    #expect(a.sameContent(as: b))
    a.language = "tr"
    #expect(!a.sameContent(as: b))
  }

  // MARK: - Sıradaki vakit ve kalan süre

  @Test(arguments: [
    ("03:00", "imsak", "05:25"), ("05:25", "gunes", "06:49"), ("06:00", "gunes", "06:49"), ("10:00", "ogle", "12:55"),
    ("13:00", "ikindi", "16:13"), ("17:00", "aksam", "18:51"), ("19:00", "yatsi", "20:10"), ("21:10", "imsak", "05:25"),
  ])
  func nextEvent(now: String, key: String, hhmm: String) throws {
    let n = try #require(WatchLogic.next(state(), now: at(now)))
    #expect(n.key == key)
    #expect(formatHHMM(n.at) == hhmm)
  }

  @Test func afterIshaCountsToTomorrowImsak() throws {
    let n = try #require(WatchLogic.next(state(), now: at("21:10")))
    #expect(Calendar.current.component(.day, from: n.at) == 2)
    #expect(formatHHMM(n.previous) == "20:10")
    #expect(abs(n.progress(at: at("21:10")) - 60.0 / 555) < 0.001)
  }

  @Test func beforeImsakPreviousIsYesterdaysIsha() throws {
    let n = try #require(WatchLogic.next(state(), now: at("03:00")))
    #expect(Calendar.current.component(.day, from: n.previous) == 30)
    #expect(formatHHMM(n.previous) == "20:10")
  }

  @Test func remainingMinutesRoundUpAndNeverZero() {
    let now = at("12:00")
    #expect(WatchLogic.remainingMinutes(until: now.addingTimeInterval(42 * 60), from: now) == 42)
    #expect(WatchLogic.remainingMinutes(until: now.addingTimeInterval(42 * 60 - 20), from: now) == 42)
    #expect(WatchLogic.remainingMinutes(until: now.addingTimeInterval(42 * 60 + 1), from: now) == 43)
    #expect(WatchLogic.remainingMinutes(until: now.addingTimeInterval(5), from: now) == 1)
    #expect(WatchLogic.remainingMinutes(until: now.addingTimeInterval(192 * 60), from: now) == 192)
  }

  @Test func currentKeyFollowsTimes() {
    #expect(WatchLogic.currentKey(times, now: at("13:00")) == "ogle")
    #expect(WatchLogic.currentKey(times, now: at("07:00")) == "gunes")
    #expect(WatchLogic.currentKey(times, now: at("03:00")) == "yatsi")
  }

  @Test func boundariesAreSortedAndFuture() {
    let b = WatchLogic.boundaries(state(), after: at("13:00"))
    #expect(!b.isEmpty && b == b.sorted())
    #expect(b.allSatisfy { $0 > at("13:00") })
    #expect(formatHHMM(b[0]) == "16:13")
  }

  // MARK: - Güvenlik durumları

  @Test func healthStates() {
    #expect(WatchLogic.health(state(), now: at("12:00")) == .ok)
    // Paket bugünü kapsamıyor (Ekim 2'den başlıyor).
    #expect(WatchLogic.health(state(from: 5), now: at("12:00")) == .noToday)
    // 25 günden eski paket.
    #expect(WatchLogic.health(state(updatedAt: at("12:00", day: 0 - 30)), now: at("12:00")) == .stale)
    #expect(WatchLogic.health(state(updatedAt: at("12:00", day: 1 - 24)), now: at("12:00")) == .ok)
    // Telefon başka saat diliminde.
    let other = TimeZone(identifier: "Asia/Tokyo")!
    let local = TimeZone(identifier: "Europe/Istanbul")!
    #expect(WatchLogic.health(state(zone: "Asia/Tokyo"), now: at("12:00"), zone: local) == .timeZoneMismatch)
    #expect(WatchLogic.health(state(zone: "Europe/Istanbul"), now: at("12:00"), zone: local) == .ok)
    #expect(WatchLogic.health(state(zone: nil), now: at("12:00"), zone: other) == .ok)
  }

  // MARK: - Ortak kod

  @Test func watchColorScalesMatchAppColors() {
    for color in AppColor.presets {
      let mine = WatchColorScales.scales(preset: color.rawValue, custom: "")
      #expect(mine.accent == color.scales.accent)
      #expect(mine.neutral == color.scales.neutral)
    }
    #expect(WatchColorScales.scales(preset: "custom", custom: "#1F7356").accent == CustomPalette.scales(seed: 0x1F7356).accent)
    #expect(WatchColorScales.scales(preset: "bogus", custom: "").accent == AppColor.forest.scales.accent)
  }

  @Test func sharedPrayerWindowStillComputes() {
    let w = PrayerWindow.compute(times, completed: [], now: at("13:00"))
    #expect(w.mode == .current && w.prayerName == "Öğle" && formatHHMM(w.end) == "16:13")
    #expect(PrayerSlotState.of("isha", times: times, now: at("01:00")) == .current)
    #expect(islamicDateString(at("03:59")) == "2026-09-30")
  }

  // MARK: - Ramazan ve zikirmatik

  func ramadanState(active: Bool = true) -> WatchState {
    var s = state()
    s.ramadan = .init(active: active, start: "2026-09-20", end: "2026-10-20")
    return s
  }

  @Test func ramadanCountsToIftarThenSahur() throws {
    let s = ramadanState()
    let day = try #require(WatchLogic.next(s, now: at("10:00")))
    #expect(day.key == "iftar" && formatHHMM(day.at) == "18:51" && formatHHMM(day.previous) == "05:25")
    let night = try #require(WatchLogic.next(s, now: at("21:00")))
    #expect(night.key == "sahur" && formatHHMM(night.at) == "05:25" && Calendar.current.component(.day, from: night.at) == 2)
    #expect(formatHHMM(night.previous) == "18:51")
    let late = try #require(WatchLogic.next(s, now: at("02:00")))
    #expect(late.key == "sahur" && Calendar.current.component(.day, from: late.at) == 1 && formatHHMM(late.at) == "05:25")
    #expect(Calendar.current.component(.day, from: late.previous) == 30)
  }

  @Test func ramadanOffOrOutOfRangeIsNormal() throws {
    #expect(try #require(WatchLogic.next(ramadanState(active: false), now: at("10:00"))).key == "ogle")
    var s = ramadanState()
    s.ramadan = .init(active: true, start: "2026-08-01", end: "2026-08-30")
    #expect(try #require(WatchLogic.next(s, now: at("10:00"))).key == "ogle")
    #expect(WatchLogic.next(state(), now: at("10:00"))?.key == "ogle")
  }

  @Test func ramadanFieldRoundTrips() throws {
    let s = ramadanState()
    #expect(WatchState.decode(try #require(WatchState.encode(s))) == s)
    // Ramazan alanı olmayan eski paket çözülür.
    let data = try #require(WatchState.encode(state()))
    var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    old.removeValue(forKey: "ramadan")
    #expect(WatchState.decode(try JSONSerialization.data(withJSONObject: old))?.ramadan == nil)
  }

  @Test func tasbihHapticsAndLaps() {
    var c = TasbihCounter()
    var events: [Int: TasbihCounter.Event] = [:]
    for i in 1...100 { events[i] = c.tap(dayKey: "2026-10-01") }
    #expect(events[32] == TasbihCounter.Event.none && events[33] == .light && events[66] == .light)
    #expect(events[99] == .strong && events[100] == TasbihCounter.Event.none)
    // 100. dokunuş yeni tur: sayı 1, tur 2.
    #expect(c.count == 1 && c.laps == 1 && c.round == 2 && c.total == 100)
  }

  @Test func tasbihDayTotalResetsAtMidnight() {
    var c = TasbihCounter()
    _ = c.tap(dayKey: "2026-10-01"); _ = c.tap(dayKey: "2026-10-01")
    #expect(c.todayTotal("2026-10-01") == 2 && c.todayTotal("2026-10-02") == 0)
    _ = c.tap(dayKey: "2026-10-02")
    #expect(c.total == 1 && c.count == 3)
    c.reset()
    #expect(c.count == 0 && c.laps == 0 && c.total == 1)
  }
}
