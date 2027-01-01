import Foundation

let appGroupID = "group.com.onur6541.salah.shared"

/// Ayarlar'daki widget teması (uygulama yazar: WidgetBridge.setWidgetTheme). Anahtar yoksa telefon teması.
enum WidgetThemeChoice: String {
  case system, light, dark

  static func load() -> WidgetThemeChoice {
    UserDefaults(suiteName: appGroupID)?.string(forKey: "salah_widget_theme").flatMap(WidgetThemeChoice.init) ?? .system
  }

  /// Sabit temada koyu mu; telefon temasını izliyorsa nil.
  var forcedDark: Bool? {
    switch self {
    case .system: return nil
    case .light: return false
    case .dark: return true
    }
  }
}

struct WidgetData: Codable {
  var prayerName: String
  var prayerTime: String
  var nextPrayer: String
  var endTimeMs: Double
  var imsak: String
  var gunes: String
  var ogle: String
  var ikindi: String
  var aksam: String
  var yatsi: String
  /// Önümüzdeki günlerin vakitleri ("yyyy-MM-dd"); uygulama günlerce açılmasa da widget o günün
  /// saatlerini kullanır. Eski sürümün yazdığı veride yok.
  var days: [DayTimes]?

  struct DayTimes: Codable {
    var date: String
    var imsak: String
    var gunes: String
    var ogle: String
    var ikindi: String
    var aksam: String
    var yatsi: String
  }

  /// `date` gününün vakitleri; listede o gün yoksa son yazılan gün.
  static func load(at date: Date = Date()) -> WidgetData? {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_widget_data"),
      let obj = try? JSONDecoder().decode(WidgetData.self, from: data)
    else { return nil }
    return obj.resolved(for: date)
  }

  func resolved(for date: Date) -> WidgetData {
    let key = PrayerZone.dayKey(date)
    guard let d = days?.first(where: { $0.date == key }) else { return self }
    var w = self
    w.imsak = d.imsak; w.gunes = d.gunes; w.ogle = d.ogle
    w.ikindi = d.ikindi; w.aksam = d.aksam; w.yatsi = d.yatsi
    return w
  }
}

/// Uygulamanın hicri takviminden hazır metinler ("yyyy-MM-dd" -> "23 Receb 1448"). Widget kendisi hesaplamaz:
/// Ümmü'l-Kurâ takvimi Diyanet'ten bir gün sapabilir. Listede gün yoksa nil (satır çizilmez).
enum HijriShared {
  static func text(at date: Date) -> String? {
    (UserDefaults(suiteName: appGroupID)?.dictionary(forKey: "salah_hijri_days") as? [String: String])?[PrayerZone.dayKey(date)]
  }
  /// Aynı günün gün, ay adı ve yılı (Studio yaprak/büyük gün görünümü).
  static func parts(at date: Date) -> [String]? {
    let all = UserDefaults(suiteName: appGroupID)?.dictionary(forKey: "salah_hijri_parts") as? [String: [String]]
    return all?[PrayerZone.dayKey(date)].flatMap { $0.count == 3 ? $0 : nil }
  }
}

struct TrackerData: Codable {
  var completedPrayers: [String]
  var kazaPrayers: [String]
  var date: String

  /// Bugünün namaz gününe ait takip verisi. Namaz günü İmsak'ta başlar: gece
  /// yarısından İmsak'a kadar dünün kayıtları (ör. kılınan yatsı) geçerlidir.
  /// Uygulama yeni güne geçince önceki günü "_prev" anahtarında saklar.
  static func load(at date: Date = Date()) -> TrackerData? {
    guard let ud = UserDefaults(suiteName: appGroupID) else { return nil }
    let key = islamicDateString(date, imsak: WidgetData.load(at: date)?.imsak)
    for storageKey in ["salah_tracker_data", "salah_tracker_data_prev"] {
      if let data = ud.data(forKey: storageKey),
         let obj = try? JSONDecoder().decode(TrackerData.self, from: data),
         obj.date == key {
        return obj
      }
    }
    return nil
  }
}

struct AmelData: Codable {
  var types: [String]
  var totalCount: Int
  var date: String

  static func load() -> AmelData? {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_amel_data"),
      let obj = try? JSONDecoder().decode(AmelData.self, from: data)
    else { return nil }
    guard obj.date == todayDateString() else { return nil }
    return obj
  }
}

struct InspirationData: Codable {
  var text: String
  var source: String
  var type: String
  var arabic: String
  var date: String
  var ref: String? = nil

  /// Uygulamanın son yazdığı içerik (tarih kontrolü çağırana kalır).
  static func loadRaw() -> InspirationData? {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_inspiration_data"),
      let obj = try? JSONDecoder().decode(InspirationData.self, from: data)
    else { return nil }
    return obj
  }
}

/// Uygulamanın o gün için yazdığı en çok 6 içerik (konu seçiliyse). Widget günü 4 saatlik dilimlere bölüp sıradakini gösterir.
/// Anahtar yoksa ya da tarih bugün değilse eski tek öğe biçimi (`InspirationData`) kullanılır.
struct InspirationDay: Codable {
  struct Item: Codable {
    var text: String
    var source: String
    var type: String
    var arabic: String
    /// Kısa sure:ayet referansı ("3:5", "3:5-6"); eski kayıtlarda yok.
    var ref: String? = nil
  }
  var date: String
  var items: [Item]

  static let sliceHours = 4

  static func load(for day: String) -> InspirationDay? {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_inspiration_day"),
      let obj = try? JSONDecoder().decode(InspirationDay.self, from: data),
      obj.date == day, !obj.items.isEmpty
    else { return nil }
    return obj
  }

  /// Günün 4 saatlik diliminin içeriği (00-04, 04-08, ...); öğe sayısı dilimden azsa başa sarar.
  func item(at date: Date, calendar: Calendar = .current) -> InspirationData? {
    guard !items.isEmpty else { return nil }
    let slice = calendar.component(.hour, from: date) / Self.sliceHours
    let item = items[slice % items.count]
    return InspirationData(text: item.text, source: item.source, type: item.type, arabic: item.arabic, date: self.date)
  }
}

/// Kilit ekranı: uygulamanın bugün ve yarın için yazdığı saatlik ayetler. Saat başı bir sonraki öğeye geçilir.
struct LockVerseDay: Codable {
  var date: String
  var items: [InspirationDay.Item]

  private struct File: Codable { var days: [LockVerseDay] }

  static func load(for day: String) -> LockVerseDay? {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_lock_verses"),
      let file = try? JSONDecoder().decode(File.self, from: data)
    else { return nil }
    return file.days.first { $0.date == day && !$0.items.isEmpty }
  }

  /// `items[saat % öğe sayısı]`.
  func item(at date: Date, calendar: Calendar = .current) -> InspirationData? {
    guard !items.isEmpty else { return nil }
    let item = items[calendar.component(.hour, from: date) % items.count]
    return InspirationData(text: item.text, source: item.source, type: item.type, arabic: item.arabic, date: self.date, ref: item.ref)
  }
}

/// Uygulamanın önceden yazdığı günlük ayetler (widgetVerses.ts).
struct InspirationVerse: Codable {
  var date: String
  var text: String
  var source: String
  var arabic: String

  var asInspiration: InspirationData {
    InspirationData(text: text, source: source, type: "ayet", arabic: arabic, date: date)
  }

  static func loadAll() -> [InspirationVerse] {
    guard
      let ud = UserDefaults(suiteName: appGroupID),
      let data = ud.data(forKey: "salah_inspiration_verses"),
      let list = try? JSONDecoder().decode([InspirationVerse].self, from: data)
    else { return [] }
    return list.sorted { $0.date < $1.date }
  }

  /// O günün ayeti; yoksa (liste tükendiyse) en yakın önceki, o da yoksa ilki.
  /// Boş "Yükleniyor" yerine her zaman bir ayet gösterilir.
  static func pick(for day: String, in list: [InspirationVerse]) -> InspirationVerse? {
    if let exact = list.first(where: { $0.date == day }) { return exact }
    return list.last(where: { $0.date < day }) ?? list.first
  }
}

// MARK: - Date Helpers

private func todayDateString() -> String { dayKey(Date()) }

/// Yerel takvim günü ("yyyy-MM-dd").
func dayKey(_ date: Date) -> String {
  let f = DateFormatter()
  f.calendar = Calendar(identifier: .gregorian)
  f.locale = Locale(identifier: "en_US_POSIX")
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: date)
}

// MARK: - Dynamic Prayer Computation

// MARK: - Prayer ID Mapping (Widget ↔ Backend)
// Backend uses: fajr, dhuhr, asr, maghrib, isha
// Widget uses:  sabah, ogle, ikindi, aksam, yatsi

let widgetToBackendPrayerID: [String: String] = [
  "sabah":  "fajr",
  "ogle":   "dhuhr",
  "ikindi": "asr",
  "aksam":  "maghrib",
  "yatsi":  "isha",
]

let backendToWidgetPrayerID: [String: String] = [
  "fajr":    "sabah",
  "dhuhr":   "ogle",
  "asr":     "ikindi",
  "maghrib": "aksam",
  "isha":    "yatsi",
]

/// Check if a backend prayer ID is in the completed list (handles both id formats)
func isPrayerCompleted(_ widgetId: String, in completedPrayers: [String]) -> Bool {
  let backendId = widgetToBackendPrayerID[widgetId] ?? widgetId
  return completedPrayers.contains(widgetId) || completedPrayers.contains(backendId)
}

/// Check if a backend prayer ID is in the kaza list (handles both id formats)
func isPrayerKaza(_ widgetId: String, in kazaPrayers: [String]) -> Bool {
  let backendId = widgetToBackendPrayerID[widgetId] ?? widgetId
  return kazaPrayers.contains(widgetId) || kazaPrayers.contains(backendId)
}

// MARK: - Alarmlar (uygulama SalahAlarmModule.swift ile yazar)

/// Kurulu alarm saatleri (App Group); `after` anından sonraki ilk alarm.
func nextAlarmDate(after date: Date) -> Date? {
  let raw = UserDefaults(suiteName: appGroupID)?.array(forKey: "salah_alarm_dates") as? [Double] ?? []
  return raw.map { Date(timeIntervalSince1970: $0) }.filter { $0 > date }.min()
}

/// Önümüzdeki 24 saatteki alarm anları (widget timeline'ı bu anlarda yenilensin).
func alarmDates(within interval: TimeInterval, from date: Date) -> [Date] {
  let raw = UserDefaults(suiteName: appGroupID)?.array(forKey: "salah_alarm_dates") as? [Double] ?? []
  return raw.map { Date(timeIntervalSince1970: $0) }.filter { $0 > date && $0 <= date.addingTimeInterval(interval) }
}
