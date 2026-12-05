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

  /// Kaydın ait olduğu yerel günün başlangıcı. API tarihi UTC gece yarısı
  /// verir; RN'deki `new Date(date).setHours(0,0,0,0)` ile aynı sonuç.
  var localDay: Date? {
    guard let instant = Self.parse(date) else { return nil }
    return Calendar.current.startOfDay(for: instant)
  }

  private static func parse(_ s: String) -> Date? {
    if let d = ISO8601DateFormatter.withFractionalSeconds.date(from: s) { return d }
    return ISO8601DateFormatter().date(from: s)
  }
}
