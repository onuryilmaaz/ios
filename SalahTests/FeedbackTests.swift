import Foundation
import Testing
@testable import Salah

/// 1.4.0 geri bildirimi: saat biçimi, kaza sayısı, en yakın şehir ve GPS vakitleri, İmsak adı, yalnız titreşim.
@MainActor
@Suite(.serialized)
struct FeedbackTests {
  @Test func nearbyFallback() async {
    let lat = 37.54627, lon = 44.25827
    let gps = Locations.locate(iso: nil, names: [], lat: lat, lon: lon)
    var calls = 0
    let api = NearbyDistricts { url in
      calls += 1
      #expect(url.absoluteString.contains("lat=37.55&lon=44.26"))
      return Data(#"{"success":true,"data":[{"district_id":"9509","country":{"iso2":"TR"},"coordinates":{"lat":37.54627,"lon":44.25827}}]}"#.utf8)
    }
    for _ in 0..<2 {
      let result = await api.resolve(gps, lat: lat, lon: lon, iso: nil)
      #expect(result?.district._id == "9509")
    }
    let border = await api.resolve(gps, lat: lat, lon: lon, iso: "IR")
    #expect(border?.district._id == Locations.gpsId)
    let offline = NearbyDistricts { _ in throw URLError(.notConnectedToInternet) }
    let fallback = await offline.resolve(gps, lat: lat, lon: lon, iso: nil)
    #expect(fallback?.district._id == Locations.gpsId)
    let distant = NearbyDistricts { _ in
      Data(#"{"success":true,"data":[{"district_id":"9509","country":{"iso2":"TR"},"coordinates":{"lat":39,"lon":44}}]}"#.utf8)
    }
    let far = await distant.resolve(gps, lat: lat, lon: lon, iso: "TR")
    #expect(far?.district._id == Locations.gpsId)
    let giza = Locations.locate(iso: nil, names: [], lat: 30.01, lon: 31.21)
    let local = await api.resolve(giza, lat: 30.01, lon: 31.21, iso: nil)
    #expect(local?.district._id == "15474")
    #expect(calls == 1)
  }

  // Diyanet: Hartum (Sudan).
  private let khartoum = "16285"
  private let times = PrayerTimes(imsak: "05:00", gunes: "06:30", ogle: "12:30", ikindi: "15:30", aksam: "18:00", yatsi: "19:30")

  @Test func twelveHourText() {
    #expect(ClockText.format("00:05", twelve: true, language: "en") == "12:05 AM")
    #expect(ClockText.format("12:00", twelve: true, language: "en") == "12:00 PM")
    #expect(ClockText.format("17:05", twelve: true, language: "en", marker: false) == "5:05")
    #expect(ClockText.format("17:05", twelve: true, language: "ar").hasSuffix("م"))
    #expect(ClockText.format("17:05", twelve: false, language: "en") == "17:05")
    #expect(ClockText.format("--:--", twelve: true, language: "en") == "--:--")
    #expect(ClockText.uses12Hour(preference: "auto", device: true))
    #expect(ClockText.uses12Hour(preference: nil, device: false) == false)
    #expect(ClockText.uses12Hour(preference: "24", device: true) == false)
    #expect(ClockText.uses12Hour(preference: "12", device: false))
  }

  @Test func watchPackageWithoutClockFieldStillDecodes() throws {
    let old = ##"{"version":3,"language":"en","appColor":{"preset":"forest","custom":"#000000"},"district":"x","days":[],"updatedAt":1}"##
    #expect(try #require(WatchState.decode(Data(old.utf8))).use12h == nil)
  }

  @Test func typedKazaCountAcceptsOtherDigits() {
    #expect(KazaPlan.parseCount("120") == 120)
    #expect(KazaPlan.parseCount("١٢٠") == 120)
    #expect(KazaPlan.parseCount("۱۲۰") == 120)
    #expect(KazaPlan.parseCount("১২০") == 120)
    #expect(KazaPlan.parseCount("१२०") == 120)
    #expect(KazaPlan.parseCount("100000") == 100_000)
    #expect(KazaPlan.parseCount("100001") == nil)
    #expect(KazaPlan.parseCount("") == nil)
    #expect(KazaPlan.parseCount("-3") == nil)
  }

  @Test func imsakIsFajrOutsideTurkish() {
    defer { Localizer.shared.setPreference(.system) }
    Localizer.shared.setPreference(.fixed(.en))
    #expect(prayerLabel("imsak") == t("prayers.sabah"))
    #expect(prayerLabel("İmsak") == "Fajr")
    #expect(t("prayers.imsak") == "Imsak")
    Localizer.shared.setPreference(.fixed(.tr))
    #expect(prayerLabel("imsak") == "İmsak")
  }

  @Test func unmatchedNameFallsBackToNearestCity() throws {
    let found = try #require(Locations.locate(iso: "SD", names: ["Bilinmeyen"], lat: 15.6, lon: 32.55))
    #expect(found.district._id == khartoum)
    #expect(found.gps != nil)
    // Adı eşleşen konumda nokta yok.
    #expect(Locations.locate(iso: "DE", names: ["München"], lat: 48.1, lon: 11.6)?.gps == nil)
    // Ülke bilinmiyorsa ülkesiz arama; şehir yoksa bağımsız GPS hesabı.
    #expect(Locations.locate(iso: nil, names: [], lat: 15.6, lon: 32.55)?.district._id == khartoum)
    #expect(Locations.locate(iso: nil, names: [], lat: 0, lon: -30)?.district._id == Locations.gpsId)
    #expect(Locations.locate(iso: nil, names: [], lat: 39.0, lon: 35.0)?.district._id == Locations.gpsId)
    #expect(Locations.insideTurkeyBox(lat: 41, lon: 29))
    #expect(Locations.insideTurkeyBox(lat: 35, lon: 33) == false)
  }

  // 28 Aralık 2026 Diyanet takvimi. Cihazın saat diliminden bağımsız hesaplanır.
  @Test func internationalTimetables() throws {
    let rows = [
      ("9541", "06:49 08:21 13:10 15:29 17:50 19:16"),
      ("15474", "05:24 06:43 12:01 14:48 17:10 18:24"),
      ("14096", "06:02 07:59 12:07 13:45 16:04 17:48"),
      ("8903", "05:41 07:12 12:02 14:22 16:43 18:03"),
      ("22182", "04:01 05:38 13:01 16:45 20:15 21:45"),
      ("14833", "05:18 06:43 11:47 14:21 16:42 18:01"),
      ("11002", "06:10 08:10 12:13 13:47 16:05 17:52")
    ]
    for (id, expected) in rows {
      let coord = id == "9541" ? PrayerCalc.Coordinates(lat: 41.01, lon: 28.98) : Locations.bundledCoordinates(id)
      let c = try #require(coord)
      var cal = Calendar(identifier: .gregorian)
      cal.timeZone = LocationTimeZone.zone(forDistrict: id)
      let date = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28)))
      let t = try #require(PrayerCalc.day(date, at: c, calendar: cal)?.times)
      let actual = [t.imsak, t.gunes, t.ogle, t.ikindi, t.aksam, t.yatsi]
      func minutes(_ s: String) -> Int {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        return parts[0] * 60 + parts[1]
      }
      let delta = zip(actual, expected.components(separatedBy: " ")).map { minutes($0.0) - minutes($0.1) }
      print("SalahCheck", id, cal.timeZone.identifier, actual, delta)
      #expect(delta.allSatisfy { abs($0) <= 2 })
      for offset in 0..<30 {
        let day = try #require(cal.date(byAdding: .day, value: offset, to: date))
        let record = try #require(PrayerCalc.day(day, at: c, calendar: cal, estimatePolar: true))
        let p = record.times
        print("SalahMonth", id, record.date.prefix(10), p.imsak, p.gunes, p.ogle, p.ikindi, p.aksam, p.yatsi)
      }
    }
  }

  @Test func seasonalIsha() throws {
    let rows = [
      ("14096", "2027-03-27", "20:05"),
      ("14096", "2027-03-28", "21:07"),
      ("14096", "2027-10-31", "18:17"),
      ("8903", "2027-03-14", "20:21"),
      ("8903", "2027-06-21", "22:19"),
      ("8903", "2027-11-07", "18:09"),
      ("11002", "2027-03-28", "21:16"),
      ("11002", "2027-10-31", "18:23"),
      ("22182", "2027-04-04", "19:06"),
      ("22182", "2027-10-03", "20:18")
    ]
    for (id, day, expected) in rows {
      let c = try #require(Locations.bundledCoordinates(id))
      var cal = Calendar(identifier: .gregorian)
      cal.timeZone = LocationTimeZone.zone(forDistrict: id)
      let parts = day.split(separator: "-").compactMap { Int($0) }
      let date = try #require(cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])))
      let value = try #require(PrayerCalc.day(date, at: c, calendar: cal, estimatePolar: true)?.times.yatsi)
      func minutes(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p[0] * 60 + p[1]
      }
      #expect(abs(minutes(value) - minutes(expected)) <= 2)
    }
  }

  @Test func egyptianGiza() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "Africa/Cairo"))
    let date = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 28)))
    let giza = PrayerCalc.Coordinates(lat: 30.01, lon: 31.21)
    let t = try #require(PrayerCalc.day(date, at: giza, calendar: cal, egyptian: true)?.times)
    #expect(t == PrayerTimes(imsak: "05:17", gunes: "06:50", ogle: "11:57", ikindi: "14:45", aksam: "17:03", yatsi: "18:26"))
    #expect(PrayerCalc.day(date, at: giza, calendar: cal)?.times != t)
  }

  @Test func remotePointNeedsNoCityOrServer() async throws {
    let old = LocalStore.string(Locations.gpsPointKey)
    defer { LocalStore.set(old, for: Locations.gpsPointKey); PrayerTimesService.gpsChanged() }
    let found = try #require(Locations.locate(iso: nil, names: [], lat: -24.37, lon: -128.33))
    #expect(found.district._id == Locations.gpsId)
    Locations.setGPSPoint(found.gps, districtId: found.district._id)
    let days = await PrayerTimesService.upcomingDays(districtId: Locations.gpsId)
    #expect(days.count == 30)
    #expect(days == PrayerTimesService.cachedDays(districtId: Locations.gpsId))
    #expect(Locations.standalone(lat: 91, lon: 0) == nil)
    #expect(PrayerCalc.hours(year: 2026, month: 6, day: 21, at: .init(lat: 80, lon: 15), tz: 2, estimatePolar: true) != nil)
  }

  @Test func ownCountryIsPreferredWithin100Km() throws {
    // Hartum'un 290 km kuzeyi: 100 km içinde şehir yok, 300 km sınırı geçerli.
    #expect(Locations.nearest(lat: 18.15, lon: 32.53, iso: "SD")?.district._id == khartoum)
    // Salzburg: ülke DE ise 100 km içindeki Alman şehri, ülke bilinmiyorsa Avusturya'daki en yakın.
    let german = try #require(Locations.nearest(lat: 47.80, lon: 13.04, iso: "DE"))
    let any = try #require(Locations.nearest(lat: 47.80, lon: 13.04, iso: nil))
    let germany = try #require(Locations.countries.first { $0.iso == "DE" })
    #expect(german.state.countryId == germany.id)
    #expect(any.state.countryId != germany.id)
  }

  @Test func pointRefreshRules() {
    let stored = Locations.GPSPoint(districtId: khartoum, lat: 16.0, lon: 32.53)
    let near = PrayerCalc.Coordinates(lat: 16.1, lon: 32.53)
    let far = PrayerCalc.Coordinates(lat: 16.5, lon: 32.53)
    #expect(LocationWatch.pointAction(stored: stored, found: near, source: "manual") == .keep)
    #expect(LocationWatch.pointAction(stored: stored, found: far, source: "manual") == .save)
    #expect(LocationWatch.pointAction(stored: stored, found: nil, source: "auto") == .clear)
    #expect(LocationWatch.pointAction(stored: nil, found: far, source: "auto") == .save)
    #expect(LocationWatch.pointAction(stored: nil, found: far, source: "manual") == .keep)
  }

  @Test func gpsPointChangesTimesOnlyBeyond30KmAndNeverTheCache() throws {
    let cacheKey = "@salah_prayer_times_cache_" + khartoum
    let former = LocalStore.string(cacheKey)
    defer {
      Locations.setGPSPoint(nil, districtId: khartoum)
      LocalStore.set(former, for: cacheKey)
    }
    let today = PrayerZone.calendar.startOfDay(for: Date())
    let c = PrayerZone.calendar.dateComponents([.year, .month, .day], from: today)
    let day = PrayerDay(date: String(format: "%04d-%02d-%02dT00:00:00.000Z", c.year!, c.month!, c.day!), times: times, hijri_date: .init(month: 9))
    let json = String(decoding: try JSONEncoder().encode([day]), as: UTF8.self)
    LocalStore.set("{\"fetchedAt\":0,\"days\":\(json)}", for: cacheKey)
    let raw = LocalStore.string(cacheKey)

    // Hartum 15.55, 32.53: yaklaşık 22 km.
    Locations.setGPSPoint(.init(lat: 15.75, lon: 32.53), districtId: khartoum)
    #expect(PrayerTimesService.gpsCoordinates(khartoum) == nil)
    #expect(PrayerTimesService.applyGPS([day], districtId: khartoum) == [day])
    // Yaklaşık 110 km.
    Locations.setGPSPoint(.init(lat: 16.55555, lon: 32.53), districtId: khartoum)
    #expect(Locations.gpsPoint == .init(districtId: khartoum, lat: 16.56, lon: 32.53))
    let adjusted = try #require(PrayerTimesService.applyGPS([day], districtId: khartoum).first)
    #expect(adjusted.times != times)
    #expect(adjusted.date == day.date && adjusted.hijri_date == day.hijri_date)
    #expect(PrayerTimesService.cachedDays(districtId: khartoum).first?.times != times)
    #expect(LocalStore.string(cacheKey) == raw)
    // Başka ilçede nokta etkisiz; silinince vakitler aynen.
    #expect(PrayerTimesService.gpsCoordinates("11022") == nil)
    Locations.setGPSPoint(nil, districtId: khartoum)
    #expect(Locations.gpsPoint == nil)
    #expect(PrayerTimesService.applyGPS([day], districtId: khartoum) == [day])
  }

  @Test func vibrateOnlyMutesPrayerSounds() {
    var p = NotificationPreferences()
    p.enabled = true
    p.vibrateOnly = true
    p.adhanEnabled["ogle"] = true
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 1))!
    let plan = NotificationPlan.build(days: [PrayerDay(date: "2026-03-01", times: times)], preferences: p, now: now)
      .filter(\.isPrayer)
    #expect(!plan.isEmpty)
    #expect(plan.allSatisfy { $0.vibrate && !$0.adhan })
    let content = SystemNotificationDelivery.content(plan[0])
    #expect(content.userInfo["vibrate"] as? Bool == true)
    #expect(Bundle.main.url(forResource: "silent", withExtension: "caf") != nil)
    #expect(!AdhanTiming.allowed(key: "ogle", preferences: p, now: now, lastKey: nil, lastDate: nil))
    #expect(NotificationPreferences.read { $0 == NotificationPreferences.vibrateOnlyKey ? "true" : nil }.vibrateOnly)
  }

  @Test func vibrateAlarmSoundSurvivesReload() throws {
    var settings = AlarmSettings.defaults
    settings.sound = "vibrate"
    let decoded = try JSONDecoder().decode(AlarmSettings.self, from: JSONEncoder().encode(settings))
    #expect(decoded.sound == "vibrate")
  }
}
