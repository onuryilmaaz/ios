import Foundation

/// Bir günün vakitleri ("HH:mm", yerel saat).
nonisolated struct PrayerTimes: Codable, Equatable, Sendable {
  var imsak: String
  var gunes: String
  var ogle: String
  var ikindi: String
  var aksam: String
  var yatsi: String

  subscript(key: String) -> String? {
    switch key {
    case "imsak": imsak
    case "gunes": gunes
    case "ogle": ogle
    case "ikindi": ikindi
    case "aksam": aksam
    case "yatsi": yatsi
    default: nil
    }
  }
}

/// "HH:mm" saatini verilen günün (gün kaydırmalı) anına çevirir. Saat ve gün SEÇİLEN YERİN saat dilimindedir
/// (`PrayerZone`); `zone` verilmezse seçili yerin.
nonisolated func timeOn(_ hhmm: String, _ base: Date, dayOffset: Int = 0, zone: TimeZone? = nil) -> Date {
  let parts = hhmm.split(separator: ":").compactMap { Int($0) }
  let cal = zone.map { PrayerZone.calendar(in: $0) } ?? PrayerZone.calendar
  let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: base)) ?? base
  return cal.date(bySettingHour: parts.first ?? 0, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: day) ?? day
}

/// Bugünkü bir namazın o anki durumu (ana sayfa takip kartı ve Siri "Kıldım" aynı kuralı kullanır).
nonisolated enum PrayerSlotState: Equatable, Sendable {
  case upcoming, current, expired

  /// id → (vaktin anahtarı, çıkış anahtarı). Yatsının çıkışı ertesi imsaktır.
  static let keys: [String: (start: String, end: String?)] = [
    "fajr": ("imsak", "gunes"), "dhuhr": ("ogle", "ikindi"), "asr": ("ikindi", "aksam"),
    "maghrib": ("aksam", "yatsi"), "isha": ("yatsi", nil),
  ]

  /// Türkçe ad ("Öğle") → id ("dhuhr").
  static let idsByName = ["Sabah": "fajr", "Öğle": "dhuhr", "İkindi": "asr", "Akşam": "maghrib", "Yatsı": "isha"]

  static func of(_ prayerId: String, times: PrayerTimes, now: Date) -> PrayerSlotState {
    let cal = PrayerZone.calendar
    let nowMin = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
    func minutes(_ hhmm: String) -> Int {
      let p = hhmm.split(separator: ":").compactMap { Int($0) }
      return (p.first ?? 0) * 60 + (p.count > 1 ? p[1] : 0)
    }
    // Gece yarısı ile imsak arası hâlâ önceki namaz günü (islamicDateString ile aynı sınır).
    let inIslamicBridge = nowMin < PrayerZone.rolloverMinutes(imsak: times.imsak)
    let key = keys[prayerId]
    let start = minutes(key.flatMap { times[$0.start] } ?? "00:00")

    if prayerId == "isha" {
      return nowMin >= start || inIslamicBridge ? .current : .upcoming
    }
    if inIslamicBridge { return .expired }
    let end = key?.end.flatMap { times[$0] }.map(minutes) ?? start + 240
    if nowMin < start { return .upcoming }
    return nowMin < end ? .current : .expired
  }
}

/// Geçmiş ekranında vakti girmemiş namazın işaretlenmesini engeller.
nonisolated enum PrayerSlotGate {
  /// Kayıt id'si → vakit anahtarı.
  static let timeKeys = ["fajr": "imsak", "dhuhr": "ogle", "asr": "ikindi", "maghrib": "aksam", "isha": "yatsi"]

  /// Gelecek günde her vakit kapalıdır; bugünde vakit girene kadar kapalıdır.
  /// Geçmiş günlerde ya da vakit bilinmiyorsa (önbellek boş) açık bırakılır.
  static func notYet(_ prayerId: String, day: Date, now: Date, times: PrayerTimes?) -> Bool {
    let cal = PrayerZone.calendar
    let d = cal.startOfDay(for: day)
    let today = cal.startOfDay(for: now)
    if d > today { return true }
    guard d == today, let key = timeKeys[prayerId], let hhmm = times?[key] else { return false }
    return now < timeOn(hhmm, now)
  }
}

/// "HH:mm" (seçilen yerin saat diliminde; Diyanet'in yazdığı saatle aynı).
nonisolated func formatHHMM(_ date: Date) -> String {
  let c = PrayerZone.calendar.dateComponents([.hour, .minute], from: date)
  return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}
