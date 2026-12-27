import Foundation
import Testing
@testable import Salah

/// Vakit saatleri seçilen yerin saat dilimindedir: cihaz Türkiye'deyken Almanya seçilince de doğru an bulunur.
@MainActor
struct PrayerZoneTests {
  let berlin = TimeZone(identifier: "Europe/Berlin")!
  let istanbul = TimeZone(identifier: "Europe/Istanbul")!
  let times = PrayerTimes(imsak: "07:00", gunes: "08:20", ogle: "12:00", ikindi: "14:10", aksam: "16:30", yatsi: "18:00")

  func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

  /// Süre boyunca vakit saat dilimini sabitler (testler ana aktörde sırayla çalışır), sonra eskisine döner.
  func with<T>(_ zone: TimeZone, _ body: () -> T) -> T {
    let previous = PrayerZone.zone
    PrayerZone.pin(zone)
    defer { PrayerZone.pin(previous) }
    return body()
  }

  // MARK: - Dönüşüm

  @Test func berlinAksamIsCorrectInstantWhileDeviceIsIstanbul() {
    // Berlin kış saati UTC+1: 16:30 = 15:30Z. İstanbul'da (UTC+3) yorumlansaydı 13:30Z olurdu.
    let base = utc("2026-12-07T12:00:00Z")
    #expect(timeOn("16:30", base, zone: berlin) == utc("2026-12-07T15:30:00Z"))
    #expect(timeOn("16:30", base, zone: istanbul) == utc("2026-12-07T13:30:00Z"))
    // Seçili yerin saat dilimiyle de aynı.
    #expect(with(berlin) { timeOn("16:30", base) } == utc("2026-12-07T15:30:00Z"))
  }

  @Test func dayIsThePlacesDay() {
    // Berlin'de 8 Aralık 00:30 = İstanbul'da 02:30 (aynı gün) ama Tokyo/ABD için gün farklı olabilir: yer günü esas.
    let now = utc("2026-12-07T23:30:00Z")  // Berlin 8 Aralık 00:30
    #expect(with(berlin) { PrayerZone.dayKey(now) } == "2026-12-08")
    #expect(with(TimeZone(identifier: "America/Los_Angeles")!) { PrayerZone.dayKey(now) } == "2026-12-07")
    #expect(with(berlin) { timeOn("16:30", now) } == utc("2026-12-08T15:30:00Z"))
  }

  @Test func dstTransitionDays() {
    // Berlin 29 Mart 2026'da yaz saatine geçer (UTC+1 -> UTC+2), 25 Ekim'de kışa döner.
    #expect(timeOn("16:30", utc("2026-03-28T12:00:00Z"), zone: berlin) == utc("2026-03-28T15:30:00Z"))
    #expect(timeOn("16:30", utc("2026-03-29T12:00:00Z"), zone: berlin) == utc("2026-03-29T14:30:00Z"))
    #expect(timeOn("16:30", utc("2026-03-28T12:00:00Z"), dayOffset: 1, zone: berlin) == utc("2026-03-29T14:30:00Z"))
    #expect(timeOn("16:30", utc("2026-10-24T12:00:00Z"), zone: berlin) == utc("2026-10-24T14:30:00Z"))
    #expect(timeOn("16:30", utc("2026-10-25T12:00:00Z"), zone: berlin) == utc("2026-10-25T15:30:00Z"))
    // Geçiş gününün imsak sınırı: dünün yatsısı geçiş öncesinde, bugünün imsakı sonrasında; aralık 24 saatten kısa.
    let prev = timeOn("20:00", utc("2026-03-28T12:00:00Z"), zone: berlin)
    let next = timeOn("05:00", utc("2026-03-29T12:00:00Z"), zone: berlin)
    #expect(next.timeIntervalSince(prev) == 8 * 3600)
  }

  @Test func turkeyIsUnchanged() {
    let base = utc("2026-12-07T12:00:00Z")
    #expect(timeOn("16:30", base, zone: istanbul) == utc("2026-12-07T13:30:00Z"))
    // Yer ile cihaz aynı saat dilimindeyken eski cihaz-takvimi sonucuyla aynı.
    let device = Calendar.current.date(bySettingHour: 16, minute: 30, second: 0, of: Calendar.current.startOfDay(for: base))!
    #expect(with(TimeZone.current) { timeOn("16:30", base) } == device)
  }

  @Test func windowAndClockUseThePlace() {
    // 16:40 Berlin (15:40Z): Akşam vakti içindeyiz, çıkış 18:00 Berlin = 17:00Z.
    let now = utc("2026-12-07T15:40:00Z")
    let w = with(berlin) { PrayerWindow.compute(times, completed: [], now: now) }
    #expect(w.mode == .current && w.prayerName == "Akşam")
    #expect(w.end == utc("2026-12-07T17:00:00Z"))
    #expect(with(berlin) { formatHHMM(w.end) } == "18:00")
    #expect(with(berlin) { PrayerSlotState.of("maghrib", times: times, now: now) } == .current)
    #expect(with(berlin) { PrayerSlotState.of("asr", times: times, now: now) } == .expired)
    // Yatsıdan sonra sayaç yarının imsakına: 18:30 Berlin.
    let night = utc("2026-12-07T17:30:00Z")
    let n = with(berlin) { PrayerWindow.compute(times, completed: [], now: night) }
    #expect(n.prayerName == "Yatsı" && n.end == utc("2026-12-08T06:00:00Z"))
  }

  @Test func apiDayStaysTheSameCalendarDayWestOfUTC() {
    let day = PrayerDay(date: "2026-07-01T00:00:00.000Z", times: times)
    let la = PrayerZone.calendar(in: TimeZone(identifier: "America/Los_Angeles")!)
    #expect(day.localDay(in: la) == utc("2026-07-01T07:00:00Z"))
    let berlinCal = PrayerZone.calendar(in: berlin)
    #expect(day.localDay(in: berlinCal) == utc("2026-06-30T22:00:00Z"))
    let tokyo = PrayerZone.calendar(in: TimeZone(identifier: "Asia/Tokyo")!)
    #expect(day.localDay(in: tokyo) == utc("2026-06-30T15:00:00Z"))
    #expect(NotificationPlan.parseDay(day.date, calendar: la) == utc("2026-07-01T07:00:00Z"))
  }

  // MARK: - Bildirim

  @Test func notificationFiresAtTheAbsolutePlaceInstant() {
    var prefs = NotificationFixtures.enabled
    prefs.inspiration = false; prefs.religiousDays = false; prefs.friday = false
    let days = [PrayerDay(date: "2026-12-07T00:00:00.000Z", times: times)]
    let now = utc("2026-12-07T05:00:00Z")
    let plan = NotificationPlan.build(days: days, preferences: prefs, now: now, calendar: NotificationFixtures.calendar,
                                      prayerCalendar: PrayerZone.calendar(in: berlin))
    let aksam = plan.first { $0.prayerKey == "aksam" && $0.kind == .prayerTime }
    #expect(aksam?.date == utc("2026-12-07T15:30:00Z"))
    // Tetikleyici bileşenleri cihaz takvimiyle aynı ana çıkar (İstanbul 18:30).
    let comps = NotificationFixtures.calendar.dateComponents([.hour, .minute], from: aksam!.date)
    #expect(comps.hour == 18 && comps.minute == 30)
  }

  // MARK: - Tablo

  @Test func tableResolution() throws {
    let table = LocationTimeZone.table
    #expect(table.turkey == "Europe/Istanbul")
    let tr = Locations.turkeyId
    #expect(LocationTimeZone.zoneID(countryId: tr, stateId: nil, resolved: "Europe/Berlin", table: table) == "Europe/Istanbul")
    let de = try #require(Locations.countries.first { $0.iso == "DE" })
    #expect(LocationTimeZone.zoneID(countryId: de.id, stateId: nil, resolved: nil, table: table) == "Europe/Berlin")
    // ABD eyaleti: tablo ülke zone'undan önce gelir.
    let us = try #require(Locations.countries.first { $0.iso == "US" })
    let texas = try #require(Locations.states(ofCountry: us.id).first { $0.name == "Texas" })
    #expect(LocationTimeZone.zoneID(countryId: us.id, stateId: texas._id, resolved: nil, table: table) == "America/Chicago")
    let hawaii = try #require(Locations.states(ofCountry: us.id).first { $0.name == "Havai Adalari" })
    #expect(LocationTimeZone.zoneID(countryId: us.id, stateId: hawaii._id, resolved: nil, table: table) == "Pacific/Honolulu")
    // Rusya: çok dilimli, varsayılan Moskova; çözülmüş zone öncelikli; en yakın zone koordinattan.
    let ru = try #require(Locations.countries.first { $0.iso == "RU" })
    let state = try #require(Locations.states(ofCountry: ru.id).first)
    #expect(LocationTimeZone.zoneID(countryId: ru.id, stateId: state._id, resolved: nil, table: table) == "Europe/Moscow")
    #expect(LocationTimeZone.zoneID(countryId: ru.id, stateId: state._id, resolved: "Asia/Vladivostok", table: table) == "Asia/Vladivostok")
    let entries = try #require(table.multi[ru.id])
    #expect(LocationTimeZone.nearestZone(lat: 43.1, lon: 131.9, in: entries) == "Asia/Vladivostok")
    #expect(LocationTimeZone.nearestZone(lat: 55.7, lon: 37.6, in: entries) == "Europe/Moscow")
    // ISO'suz kayıtlar.
    let cyprus = try #require(Locations.countries.first { $0.name == "Kuzey Kıbrıs" })
    #expect(table.countries[cyprus.id] == "Asia/Nicosia")
    let crimea = try #require(Locations.countries.first { $0.name == "Ukrayna-Kırım" })
    #expect(table.countries[crimea.id] == "Europe/Simferopol")
    let jerusalem = try #require(Locations.countries.first { $0.name == "Kudüs" })
    #expect(table.countries[jerusalem.id] == "Asia/Jerusalem")
    // Bilinmeyen ülke: nil (çağıran cihaz saat dilimine düşer).
    #expect(LocationTimeZone.zoneID(countryId: nil, stateId: nil, resolved: nil, table: table) == nil)
  }

  /// Hatanın nedeni: Kazan'a en yakın zone.tab noktası Ulyanovsk (UTC+4); tablo Moskova saatini (UTC+3) verir.
  @Test func kazanNearestZoneGuessIsWrongButDistrictTableIsRight() throws {
    let table = LocationTimeZone.table
    let entries = try #require(table.multi["207"])
    #expect(LocationTimeZone.nearestZone(lat: 55.79, lon: 49.12, in: entries) == "Europe/Ulyanovsk")
    #expect(LocationTimeZone.zone(forDistrict: "16132").identifier == "Europe/Moscow")
    // Önbellekteki yanlış zone tabloyu ezemez; geocoder da çağrılmaz.
    #expect(
      LocationTimeZone.zoneID(
        countryId: "207", stateId: "805", districtId: "16132", resolved: "Europe/Ulyanovsk", table: table) == "Europe/Moscow")
    #expect(!LocationTimeZone.needsGeocode(districtId: "16132"))
    #expect(LocationTimeZone.cachePrefix == "@salah_district_tz_v2_")
  }

  @Test(arguments: [
    ("16132", 3), ("16137", 4), ("33353", 3),  // Kazan, Samara, Grozny
    ("8983", -7), ("8733", -6), ("8971", -5),  // El Paso, Pensacola, Knoxville
    ("12064", -3), ("12053", -4), ("12100", -5),  // Goiania, Campo Grande, Rio Branco
  ])
  func borderDistrictsUseTheirOfficialOffset(district: String, hours: Int) {
    let zone = LocationTimeZone.zone(forDistrict: district)
    #expect(zone.secondsFromGMT(for: utc("2026-12-27T09:00:00Z")) == hours * 3600)
  }

  @Test func everyDistrictZoneIsValidAndMultiZoneCountriesAreCovered() {
    let table = LocationTimeZone.table
    #expect(table.districts.values.allSatisfy { TimeZone(identifier: $0) != nil })
    for country in table.multi.keys {
      for state in Locations.states(ofCountry: country) {
        #expect(Locations.districts(ofState: state._id).allSatisfy { table.districts[$0._id] != nil })
      }
    }
  }

  /// Cihaz Moskova'da, Kazan seçili: İmsak 05:52 + 15 dk alarmı 06:07'de çalar (eskiden 05:07).
  @Test func kazanAlarmAndCountdownUsePlaceTime() {
    let moscow = PrayerZone.calendar(in: TimeZone(identifier: "Europe/Moscow")!)
    let kazan = LocationTimeZone.zone(forDistrict: "16132")
    var settings = AlarmSettings.defaults
    settings.prayers["imsak"] = .init(enabled: true, offset: 15)
    let day = AlarmPlan.Day(
      date: "2026-12-28T00:00:00.000Z",
      times: ["imsak": "05:52", "gunes": "08:10", "ogle": "11:50", "ikindi": "13:20", "aksam": "15:20", "yatsi": "17:20"],
      hijriMonth: nil)
    let plan = AlarmPlan.build(
      days: [day], settings: settings, now: utc("2026-12-27T21:00:00Z"), horizonDays: 1, calendar: moscow,
      prayerCalendar: PrayerZone.calendar(in: kazan))
    #expect(plan.map(\.fireAt) == [utc("2026-12-28T03:07:00Z")])
    // Geri sayım: Moskova saatiyle 05:00'te imsaka 52 dakika.
    let now = utc("2026-12-28T02:00:00Z")
    #expect(timeOn("05:52", now, zone: kazan).timeIntervalSince(now) == 52 * 60)
  }

  @Test func districtZone() throws {
    #expect(LocationTimeZone.zone(forDistrict: PrayerTimesService.defaultDistrictId).identifier == "Europe/Istanbul")
    let de = try #require(Locations.countries.first { $0.iso == "DE" })
    let state = try #require(Locations.states(ofCountry: de.id).first)
    let district = try #require(Locations.defaultDistrict(ofState: state._id))
    #expect(LocationTimeZone.zone(forDistrict: district._id).identifier == "Europe/Berlin")
    #expect(!LocationTimeZone.needsGeocode(districtId: district._id))
    // Bilinmeyen ilçe: cihaz saat dilimi.
    #expect(LocationTimeZone.zone(forDistrict: "no-such-district") == .current)
  }
}
