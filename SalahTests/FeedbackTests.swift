import Foundation
import Testing
@testable import Salah

/// 1.4.0 geri bildirimi: saat biçimi, kaza sayısı, en yakın şehir ve GPS vakitleri, İmsak adı, yalnız titreşim.
@MainActor
@Suite(.serialized)
struct FeedbackTests {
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
    // Ülke bilinmiyorsa ülkesiz arama; 300 km dışında ve Türkiye kutusunda sonuç yok.
    #expect(Locations.locate(iso: nil, names: [], lat: 15.6, lon: 32.55)?.district._id == khartoum)
    #expect(Locations.locate(iso: nil, names: [], lat: 0, lon: -30) == nil)
    #expect(Locations.locate(iso: nil, names: [], lat: 39.0, lon: 35.0) == nil)
    #expect(Locations.insideTurkeyBox(lat: 41, lon: 29))
    #expect(Locations.insideTurkeyBox(lat: 35, lon: 33) == false)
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
