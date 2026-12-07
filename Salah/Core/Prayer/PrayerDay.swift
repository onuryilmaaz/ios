import Foundation

/// ezanvakti API'sinin gün kaydı (yalnız kullanılan alanlar).
struct PrayerDay: Codable, Equatable, Sendable {
  /// ISO tarih, ör. "2026-07-01T00:00:00.000Z".
  var date: String
  var times: PrayerTimes
  /// Hicri tarih (yalnız ay kullanılır: Ramazan = 9, sahur alarmı için).
  var hijri_date: Hijri?

  struct Hijri: Codable, Equatable, Sendable {
    var month: Int?

    init(month: Int?) { self.month = month }

    /// Biçim beklenmedik gelirse (ör. metin) alan boş kalır; kayıt yine okunur.
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      month = (try? c.decodeIfPresent(JSONValue.self, forKey: .month))?.flatMap(\.intValue)
    }
  }

  init(date: String, times: PrayerTimes, hijri_date: Hijri? = nil) {
    self.date = date
    self.times = times
    self.hijri_date = hijri_date
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    date = try c.decode(String.self, forKey: .date)
    times = try c.decode(PrayerTimes.self, forKey: .times)
    hijri_date = try? c.decodeIfPresent(Hijri.self, forKey: .hijri_date)
  }

  /// Kaydın ait olduğu günün başlangıcı, SEÇİLEN YERİN saat diliminde. API tarihi UTC gece yarısı verir;
  /// günün takvim tarihi o UTC tarihidir (RN'deki `new Date(date).setHours(0,0,0,0)` Türkiye'de aynı sonucu verir).
  var localDay: Date? { localDay(in: PrayerZone.calendar) }

  func localDay(in calendar: Calendar) -> Date? {
    guard let instant = Self.parse(date) else { return nil }
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let c = utc.dateComponents([.year, .month, .day], from: instant)
    var greg = Calendar(identifier: .gregorian)
    greg.timeZone = calendar.timeZone
    guard let day = greg.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) else { return nil }
    return greg.startOfDay(for: day)
  }

  private static func parse(_ s: String) -> Date? {
    if let d = ISO8601DateFormatter.withFractionalSeconds.date(from: s) { return d }
    return ISO8601DateFormatter().date(from: s)
  }
}
