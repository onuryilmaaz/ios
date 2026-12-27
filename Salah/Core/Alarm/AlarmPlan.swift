import Foundation

/// Alarm planı: ayarlar + günlük vakitler → kurulacak alarmlar. Saf fonksiyonlar.
/// RN: modules/alarm/alarm.plan.ts (aynı kurallar, aynı testler).
///
/// Vakitler her gün kaydığı için AlarmKit'in haftalık tekrarı kullanılmaz;
/// her gün için ayrı, tarihli bir alarm üretilir.
nonisolated enum AlarmPlan {
  static let prayerKeys = ["imsak", "gunes", "ogle", "ikindi", "aksam", "yatsi"]
  static let tones = ["soft", "beep"]
  /// Ton → paketteki ses dosyası.
  static let toneSounds = ["soft": "tone_soft.caf", "beep": "tone_beep.caf"]
  /// Elle girilen dakika ayarlarının üst sınırı.
  static let maxOffsetMinutes = 180
  /// Kaç günlük alarm kurulur; uygulama açıldıkça yenilenir.
  static let planDays = 14

  struct Day: Sendable {
    /// API tarihi (ISO, UTC olabilir); yerel güne çevrilir.
    let date: String
    let times: [String: String]
    /// Hicri ay (Ramazan = 9).
    let hijriMonth: Int?
  }

  enum Planned: Equatable, Sendable {
    case prayer(fireAt: Date, key: String, offset: Int)
    case tahajjud(fireAt: Date)
    case sahur(fireAt: Date)
    case custom(fireAt: Date, id: String, label: String)

    var fireAt: Date {
      switch self {
      case .prayer(let d, _, _), .tahajjud(let d), .sahur(let d), .custom(let d, _, _): d
      }
    }
  }

  /// Gecenin son üçte birinin başı: akşamdan ertesi imsağa kadar olan gecenin 2/3'ü (dakikaya yuvarlı).
  static func lastThirdStart(maghrib: Date, nextFajr: Date) -> Date {
    let minutes = ((nextFajr.timeIntervalSince(maghrib) * 2 / 3) / 60).rounded()
    return maghrib.addingTimeInterval(minutes * 60)
  }

  /// Şimdiden sonraki ilk "saat:dakika" anı (tek seferlik alarm).
  static func nextOccurrence(hour: Int, minute: Int, now: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> Date {
    let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
    return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
  }

  /// - Parameter calendar: kullanıcının kendi alarmları (cihaz saati). `prayerCalendar`: vakitler (uygulama seçilen yerin
  ///   saat dilimini verir; yoksa `calendar`).
  static func build(
    days: [Day], settings: AlarmSettings, now: Date, horizonDays: Int = planDays, calendar: Calendar = PrayerZone.deviceCalendar,
    prayerCalendar prayerCalendarOverride: Calendar? = nil
  ) -> [Planned] {
    let prayerCalendar = prayerCalendarOverride ?? calendar
    let today = calendar.startOfDay(for: now)
    let horizonEnd = prayerCalendar.date(byAdding: .day, value: horizonDays, to: prayerCalendar.startOfDay(for: now))!
    var out: [Planned] = []

    let parsed = days.compactMap { d -> (day: Date, raw: Day)? in
      guard let day = localDay(d.date, calendar: prayerCalendar), day < horizonEnd else { return nil }
      return (day, d)
    }
    .sorted { $0.day < $1.day }

    // Gece yarısından sonra açıldıysa içinde bulunulan gecenin (dün akşam → bugün imsak)
    // teheccüdü için dünün akşamı bugününkinden tahmin edilir.
    if settings.tahajjud.enabled, let first = parsed.first,
      let fajr = at(first.day, first.raw.times["imsak"], prayerCalendar), let maghribToday = at(first.day, first.raw.times["aksam"], prayerCalendar)
    {
      let start = lastThirdStart(maghrib: maghribToday.addingTimeInterval(-24 * 3600), nextFajr: fajr)
      out.append(.tahajjud(fireAt: start.addingTimeInterval(Double(settings.tahajjud.offset) * 60)))
    }

    for (i, entry) in parsed.enumerated() {
      let (day, raw) = entry
      for key in prayerKeys {
        guard let s = settings.prayers[key], s.enabled, let base = at(day, raw.times[key], prayerCalendar) else { continue }
        for offset in s.offsets {
          out.append(.prayer(fireAt: base.addingTimeInterval(Double(offset) * 60), key: key, offset: offset))
        }
      }

      if settings.tahajjud.enabled, i + 1 < parsed.count {
        let next = parsed[i + 1]
        let isNextDay = next.day.timeIntervalSince(day) < 36 * 3600
        if isNextDay, let maghrib = at(day, raw.times["aksam"], prayerCalendar), let fajr = at(next.day, next.raw.times["imsak"], prayerCalendar), fajr > maghrib {
          let start = lastThirdStart(maghrib: maghrib, nextFajr: fajr)
          out.append(.tahajjud(fireAt: start.addingTimeInterval(Double(settings.tahajjud.offset) * 60)))
        }
      }

      if settings.sahur.enabled, !settings.sahur.onlyRamadan || raw.hijriMonth == 9, let fajr = at(day, raw.times["imsak"], prayerCalendar) {
        out.append(.sahur(fireAt: fajr.addingTimeInterval(-Double(settings.sahur.minutesBefore) * 60)))
      }
    }

    for c in settings.custom where c.enabled {
      if c.days.isEmpty {
        if let once = c.onceAtDate, once > now { out.append(.custom(fireAt: once, id: c.id, label: c.label)) }
        continue
      }
      for d in 0..<horizonDays {
        guard let day = calendar.date(byAdding: .day, value: d, to: today) else { continue }
        // Calendar.weekday 1 = Pazar; RN/JS günü 0 = Pazar.
        guard c.days.contains(calendar.component(.weekday, from: day) - 1),
          let fire = calendar.date(bySettingHour: c.hour, minute: c.minute, second: 0, of: day)
        else { continue }
        out.append(.custom(fireAt: fire, id: c.id, label: c.label))
      }
    }

    return out.filter { $0.fireAt > now }.sorted { $0.fireAt < $1.fireAt }
  }

  /// Herhangi bir alarm açık mı (değilse AlarmKit'e hiç dokunmaya gerek yok).
  static func hasAnyAlarm(_ s: AlarmSettings) -> Bool {
    prayerKeys.contains { s.prayers[$0]?.enabled == true } || s.tahajjud.enabled || s.sahur.enabled || s.custom.contains(where: \.enabled)
  }

  private static func localDay(_ raw: String, calendar: Calendar) -> Date? {
    let instant = ISO8601DateFormatter.withFractionalSeconds.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) ?? {
      let f = ISO8601DateFormatter()
      f.formatOptions = [.withFullDate]
      return f.date(from: raw)
    }()
    // Vakit günü: UTC takvim tarihi, seçilen yerin gün başlangıcı.
    return instant.flatMap { instant -> Date? in
      var utc = Calendar(identifier: .gregorian)
      utc.timeZone = TimeZone(secondsFromGMT: 0)!
      let c = utc.dateComponents([.year, .month, .day], from: instant)
      var greg = Calendar(identifier: .gregorian)
      greg.timeZone = calendar.timeZone
      return greg.date(from: DateComponents(year: c.year, month: c.month, day: c.day)).map { greg.startOfDay(for: $0) }
    }
  }

  /// "HH:mm" → o günün yerel saati.
  private static func at(_ day: Date, _ hhmm: String?, _ calendar: Calendar) -> Date? {
    guard let hhmm else { return nil }
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    guard p.count >= 2 else { return nil }
    return calendar.date(bySettingHour: p[0], minute: p[1], second: 0, of: day)
  }
}

/// Alarm ayarları; RN ile aynı anahtar (`ALARM_SETTINGS_V1`) ve JSON biçimi.
nonisolated struct AlarmSettings: Codable, Equatable, Sendable {
  struct Prayer: Codable, Equatable, Sendable {
    var enabled: Bool
    /// Vakte göre dakikalar: negatif = önce, pozitif = sonra. Sıralı, tekrarsız, 1-3 eleman.
    var offsets: [Int]

    static let maxOffsets = 3

    /// İlk zaman (eski tek zamanlı kod ve eski sürüm okuması için).
    var offset: Int { offsets.first ?? 0 }

    init(enabled: Bool, offsets: [Int]) {
      self.enabled = enabled
      self.offsets = Self.normalized(offsets)
    }

    init(enabled: Bool, offset: Int) { self.init(enabled: enabled, offsets: [offset]) }

    static func normalized(_ raw: [Int]) -> [Int] {
      let list = Array(Set(raw)).sorted().prefix(maxOffsets)
      return list.isEmpty ? [0] : Array(list)
    }

    private enum CodingKeys: String, CodingKey { case enabled, offset, offsets }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      let enabled = try c.decode(Bool.self, forKey: .enabled)
      if let list = try? c.decodeIfPresent([Int].self, forKey: .offsets), !list.isEmpty {
        self.init(enabled: enabled, offsets: list)
      } else {
        self.init(enabled: enabled, offset: try c.decode(Int.self, forKey: .offset))
      }
    }

    func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(enabled, forKey: .enabled)
      try c.encode(offset, forKey: .offset)
      try c.encode(offsets, forKey: .offsets)
    }
  }

  struct Tahajjud: Codable, Equatable, Sendable {
    var enabled: Bool
    /// Gecenin son üçte birinin başına göre dakika.
    var offset: Int
  }

  struct Sahur: Codable, Equatable, Sendable {
    var enabled: Bool
    var minutesBefore: Int
    var onlyRamadan: Bool
  }

  struct Custom: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var hour: Int
    var minute: Int
    /// Tekrar günleri (0 = Pazar … 6 = Cumartesi). Boşsa tek seferlik.
    var days: [Int]
    /// Tek seferlik alarmın anı (ms); tekrarlıda yok.
    var onceAt: Double?
    var label: String
    var enabled: Bool

    var onceAtDate: Date? { onceAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
  }

  var prayers: [String: Prayer]
  var tahajjud: Tahajjud
  var sahur: Sahur
  var custom: [Custom]
  /// adhan | default | soft | beep | vibrate (yalnız titreşim)
  var sound: String
  /// Vakit alarmında ikinci düğme: mark (Kıldım) | snooze (Ertele).
  var secondary: String
  var snoozeMinutes: Int

  static let defaults = AlarmSettings(
    prayers: [
      "imsak": .init(enabled: false, offset: 15),
      "gunes": .init(enabled: false, offset: -30),
      "ogle": .init(enabled: false, offset: 0),
      "ikindi": .init(enabled: false, offset: 0),
      "aksam": .init(enabled: false, offset: 0),
      "yatsi": .init(enabled: false, offset: 0),
    ],
    tahajjud: .init(enabled: false, offset: 0),
    sahur: .init(enabled: false, minutesBefore: 45, onlyRamadan: true),
    custom: [],
    sound: "adhan",
    secondary: "mark",
    snoozeMinutes: 10)

  init(prayers: [String: Prayer], tahajjud: Tahajjud, sahur: Sahur, custom: [Custom], sound: String, secondary: String, snoozeMinutes: Int) {
    self.prayers = prayers
    self.tahajjud = tahajjud
    self.sahur = sahur
    self.custom = custom
    self.sound = sound
    self.secondary = secondary
    self.snoozeMinutes = snoozeMinutes
  }

  /// Eksik/eski kayıtlar varsayılanlarla tamamlanır (RN `withDefaults`).
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let d = Self.defaults
    var prayers = d.prayers
    for (k, v) in (try? c.decodeIfPresent([String: Prayer].self, forKey: .prayers)) ?? [:] { prayers[k] = v }
    self.prayers = prayers
    tahajjud = (try? c.decodeIfPresent(Tahajjud.self, forKey: .tahajjud)) ?? d.tahajjud
    sahur = (try? c.decodeIfPresent(Sahur.self, forKey: .sahur)) ?? d.sahur
    custom = (try? c.decodeIfPresent([Custom].self, forKey: .custom)) ?? []
    let s = (try? c.decodeIfPresent(String.self, forKey: .sound)) ?? d.sound
    // Kaldırılan "chime" sesi "soft"a taşınır.
    let migrated = s == "chime" ? "soft" : s
    sound = migrated == "adhan" || migrated == "default" || migrated == "vibrate" || AlarmPlan.tones.contains(migrated) ? migrated : d.sound
    secondary = (try? c.decodeIfPresent(String.self, forKey: .secondary)) ?? d.secondary
    snoozeMinutes = (try? c.decodeIfPresent(Int.self, forKey: .snoozeMinutes)) ?? d.snoozeMinutes
  }
}
