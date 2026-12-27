import Foundation

/// RN AsyncStorage anahtarları ve JSON biçimleri değişmez.
/// İlham (ayet/hadis) bildirimlerinin sıklığı.
enum InspirationFrequency: String, CaseIterable, Sendable {
  case every2h, every4h, twiceDaily, daily

  var labelKey: String {
    switch self {
    case .every2h: "settings.inspiration.freqH2"
    case .every4h: "settings.inspiration.freqH4"
    case .twiceDaily: "settings.inspiration.freqTwice"
    case .daily: "settings.inspiration.freqOnce"
    }
  }
}

struct NotificationPreferences: Equatable, Sendable {
  static let prayers = ["imsak", "gunes", "ogle", "ikindi", "aksam", "yatsi"]
  static let defaultPrayers = Dictionary(uniqueKeysWithValues: prayers.map { ($0, $0 != "gunes") })
  /// Ezan sesi isteğe bağlı: kullanıcı açana kadar vakit bildirimi varsayılan sesle gelir.
  static let defaultAdhan = Dictionary(uniqueKeysWithValues: prayers.map { ($0, false) })
  static let vibrateOnlyKey = "@salah_prayer_vibrate_only_v1"
  /// Sessiz ses dosyası: iOS bildirimde titreşimi ancak bir ses varken yapar.
  nonisolated static let silentSound = "silent.caf"
  var enabled = false
  var offsets = [0]
  var prayerEnabled = defaultPrayers
  var adhanEnabled = defaultAdhan
  /// "Yalnız titreşim" (`@salah_prayer_vibrate_only_v1`): vakit bildirimi ve ezan sesi çalmaz, telefon titrer.
  var vibrateOnly = false
  var inspiration = true
  /// Seçili ilham konuları (`topics.json` kimlikleri). Boşsa bugünkü davranış: karışık ayet ve hadis.
  var inspirationTopics: [String] = []
  var inspirationFrequency = InspirationFrequency.every2h
  var religiousDays = true
  var friday = true
  /// Kılınmamış vakit hatırlatması: en az kılınan iki vakit, vakit çıkmadan önce.
  var missed = true
  /// Sabah (güneşten 20 dk sonra) ve akşam (ikindiden 30 dk sonra) zikirleri hatırlatması.
  var ezkarMorning = false
  var ezkarEvening = false
  /// Nafile oruç hatırlatıcısı: gün grupları (varsayılan hepsi) ve imsaktan önce sahur bildirimi.
  var fasting = false
  var fastingGroups = Set(FastingGroup.allCases)
  var fastingSuhoor = false
  /// Kur'an Öğren günlük hatırlatması (`@salah_learn_reminder_v1`).
  var learn = LearnReminder()
  var muteUntil: Date?

  static func read(now: Date = Date(), get: (String) -> String? = { LocalStore.string($0) }) -> Self {
    var value = Self()
    value.enabled = get("PRAYER_NOTIFICATIONS_ENABLED") == "true"
    value.offsets = decodeOffsets(get("PRAYER_NOTIFICATION_OFFSETS"), legacy: get("PRAYER_NOTIFICATION_OFFSET"))
    value.prayerEnabled.merge(decode([String: Bool].self, get("PRAYER_NOTIFICATION_EACH")) ?? [:]) { _, new in new }
    value.adhanEnabled.merge(decode([String: Bool].self, get("ADHAN_PRAYERS_V2")) ?? [:]) { _, new in new }
    value.vibrateOnly = get(vibrateOnlyKey) == "true"
    value.inspiration = get("REMINDER_ENABLED").map { $0 == "true" } ?? true
    value.inspirationTopics = decode([String].self, get("INSPIRATION_TOPICS")).map(TopicCatalog.valid) ?? []
    value.inspirationFrequency = get("INSPIRATION_FREQUENCY").flatMap(InspirationFrequency.init(rawValue:)) ?? .every2h
    value.religiousDays = get("RELIGIOUS_DAY_NOTIFICATIONS_ENABLED").map { $0 == "true" } ?? true
    value.friday = get("CUMA_REMINDER_ENABLED").map { $0 == "true" } ?? true
    value.missed = get("MISSED_PRAYER_REMINDER_ENABLED").map { $0 == "true" } ?? true
    value.ezkarMorning = get("EZKAR_MORNING_REMINDER_ENABLED") == "true"
    value.ezkarEvening = get("EZKAR_EVENING_REMINDER_ENABLED") == "true"
    value.fasting = get("NAFILE_FAST_REMINDER_ENABLED") == "true"
    if let groups = decode([String].self, get("NAFILE_FAST_GROUPS")) { value.fastingGroups = Set(groups.compactMap(FastingGroup.init(rawValue:))) }
    value.fastingSuhoor = get("NAFILE_FAST_SUHOOR_ENABLED") == "true"
    if let reminder = decode(LearnReminder.self, get(LearnReminder.key)), (0...23).contains(reminder.hour), (0...59).contains(reminder.minute) { value.learn = reminder }
    if let raw = get("NOTIFICATION_MUTE_UNTIL"), let ms = Double(raw), ms.isFinite {
      let date = Date(timeIntervalSince1970: ms / 1000)
      if date > now { value.muteUntil = date }
    }
    return value
  }

  static func decodeOffsets(_ raw: String?, legacy: String?) -> [Int] {
    if let values = decode([JSONValue].self, raw) {
      let nums = values.compactMap { value -> Double? in
        if case .number(let number) = value { return number }
        return nil
      }
      let safe = nums.filter { $0.isFinite && $0 >= 0 && $0 <= 1440 && $0.rounded() == $0 }.map(Int.init)
      return safe.isEmpty ? [0] : Array(Set(safe)).sorted()
    }
    if let legacy, let n = Int(legacy), n > 0, n <= 1440 { return [0, n] }
    return [0]
  }

  private static func decode<T: Decodable>(_ type: T.Type, _ raw: String?) -> T? {
    raw.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(type, from: $0) }
  }

  /// Plan imzası: sözlük ve küme sırası süreçten sürece değişir, sıralanarak yazılır.
  var signature: String {
    Mirror(reflecting: self).children.map { child in
      switch child.value {
      case let flags as [String: Bool]: flags.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
      case let groups as Set<FastingGroup>: groups.map(\.rawValue).sorted().joined(separator: ",")
      default: String(describing: child.value)
      }
    }.joined(separator: ";")
  }

  func isMuted(at date: Date = Date()) -> Bool { muteUntil.map { $0 > date } ?? false }
}

func muteRemaining(_ until: Date, now: Date = Date()) -> String {
  let minutes = max(0, Int(ceil(until.timeIntervalSince(now) / 60)))
  if minutes == 0 { return t("mute.ended") }
  if minutes < 60 { return t("mute.minutes", ["count": minutes]) }
  let hours = minutes / 60, rest = minutes % 60
  return rest == 0 ? t("mute.hours", ["count": hours]) : t("mute.hoursMinutes", ["h": hours, "m": rest])
}
