import Foundation

/// iPhone -> saat durum paketi (JSON). Android Wear OS ile aynı alan adları.
/// Saat yalnız gösterir: API'ye gitmez, oturum taşımaz, telefona bir şey göndermez.
nonisolated struct WatchState: Codable, Equatable, Sendable {
  static let currentVersion = 3

  struct AppColorInfo: Codable, Equatable, Sendable {
    /// forest | navy | purple | burgundy | custom (Ramazan'da ekrandaki ton).
    var preset: String
    /// Özel renk "#RRGGBB" (preset custom değilken de yedek olarak gelir).
    var custom: String
  }

  struct Day: Codable, Equatable, Sendable {
    /// Yerel gün "YYYY-MM-DD".
    var date: String
    var imsak: String
    var gunes: String
    var ogle: String
    var ikindi: String
    var aksam: String
    var yatsi: String

    var times: PrayerTimes {
      PrayerTimes(imsak: imsak, gunes: gunes, ogle: ogle, ikindi: ikindi, aksam: aksam, yatsi: yatsi)
    }
  }

  /// Ramazan penceresi: aktifse ve bugün aralıktaysa ana ekran ve komplikasyonlar İftar / Sahur'a sayar.
  struct Ramadan: Codable, Equatable, Sendable {
    var active: Bool
    /// "YYYY-MM-DD" (yerel gün, uçlar dahil).
    var start: String
    var end: String
  }

  /// Telefonda seçili yerin kıble açısı (kuzeyden saat yönünde derece) ve yer adı.
  struct Qibla: Codable, Equatable, Sendable {
    var bearing: Double
    var place: String
  }

  var version: Int
  /// 14 dil kodundan biri.
  var language: String
  var appColor: AppColorInfo
  var district: String
  /// Vakitlerin ait olduğu saat dilimi: telefonda SEÇİLEN YERİN saat dilimi (IANA, ör. "Europe/Berlin"), cihazınki değil.
  /// Saat bu dilimle hesaplar (`PrayerZone`); yoksa (eski paket) cihaz saat dilimi.
  var timeZone: String?
  /// Bugünden itibaren en çok 31 gün.
  var days: [Day]
  /// Telefondaki Ramazan kipi; Ramazan dışında ya da eski paketlerde nil.
  var ramadan: Ramadan?
  /// Kıble açısı; hesaplanamadıysa ya da eski paketlerde nil.
  var qibla: Qibla?
  /// Telefonda çözülmüş saat biçimi 12 saat mi; eski paketlerde nil (24 saat).
  var use12h: Bool?
  /// Epoch milisaniye.
  var updatedAt: Int

  init(
    version: Int = WatchState.currentVersion, language: String, appColor: AppColorInfo, district: String,
    timeZone: String?, days: [Day], ramadan: Ramadan? = nil, qibla: Qibla? = nil, use12h: Bool? = nil, updatedAt: Int
  ) {
    self.ramadan = ramadan
    self.qibla = qibla
    self.use12h = use12h
    self.version = version
    self.language = language
    self.appColor = appColor
    self.district = district
    self.timeZone = timeZone
    self.days = days
    self.updatedAt = updatedAt
  }

  // MARK: - Kodlama

  static func encode(_ state: WatchState) -> Data? {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    return try? enc.encode(state)
  }

  static func decode(_ data: Data) -> WatchState? {
    try? JSONDecoder().decode(WatchState.self, from: data)
  }

  /// `updatedAt` hariç aynı mı (gereksiz gönderimi önlemek için).
  func sameContent(as other: WatchState) -> Bool {
    var a = self
    a.updatedAt = other.updatedAt
    return a == other
  }

  // MARK: - Okuma yardımcıları

  /// Vakit yerinin takvim günü "YYYY-MM-DD".
  static func dateKey(_ date: Date) -> String {
    let c = PrayerZone.calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  /// Verilen takvim gününün vakitleri; paket o günü kapsamıyorsa nil.
  func times(on date: Date) -> PrayerTimes? {
    let key = Self.dateKey(date)
    return days.first { $0.date == key }?.times
  }
}

/// Saat tarafındaki saf mantık (ekran ve komplikasyon ortak kullanır).
nonisolated enum WatchLogic {
  /// Satır anahtarları: imsak, gunes, ogle, ikindi, aksam, yatsi.
  static let rowKeys = ["imsak", "gunes", "ogle", "ikindi", "aksam", "yatsi"]

  /// Kanonik anahtar -> ikon anahtarı (`prayerIcon`): imsak sabahın ikonunu alır.
  static func iconKey(_ key: String) -> String {
    switch key {
    case "imsak", "sahur": "sabah"
    case "iftar": "aksam"
    default: key
    }
  }

  /// Verinin durumu. Yanlış vakit göstermemek için `ok` dışında ekran uyarır.
  enum Health: Equatable, Sendable {
    case ok
    /// Son paket 25 günden eski (vakitler hâlâ bugünü kapsıyor): küçük uyarı.
    case stale
    /// Paket bugünü kapsamıyor: vakit gösterilmez.
    case noToday
    /// Eski paket tipi; vakitler artık yerin saat dilimiyle hesaplandığından üretilmez.
    case timeZoneMismatch
  }

  static let staleDays = 25

  static func health(_ state: WatchState, now: Date) -> Health {
    if state.times(on: now) == nil { return .noToday }
    let age = now.timeIntervalSince1970 - Double(state.updatedAt) / 1000
    return age > Double(staleDays) * 86_400 ? .stale : .ok
  }

  /// Sıradaki vakit olayı: adı (kanonik anahtar), anı ve bir önceki sınır (halka ilerlemesi için).
  struct Next: Equatable, Sendable {
    var key: String
    var at: Date
    var previous: Date
    /// 0...1: önceki sınırdan sıradakine ilerleme.
    func progress(at now: Date) -> Double {
      let total = at.timeIntervalSince(previous)
      guard total > 0 else { return 0 }
      return min(1, max(0, now.timeIntervalSince(previous) / total))
    }
  }

  /// Bugün Ramazan penceresinde ve kip açık mı.
  static func isRamadan(_ state: WatchState, now: Date) -> Bool {
    guard let r = state.ramadan, r.active else { return false }
    let key = WatchState.dateKey(now)
    return key >= r.start && key <= r.end
  }

  /// Ekranın sayacı: Ramazan'da imsak-akşam arası "iftar" (akşama), akşam-imsak arası "sahur" (imsaka);
  /// aksi halde zamana göre sıradaki vakit.
  static func next(_ state: WatchState, now: Date) -> Next? {
    guard let n = nextPrayer(state, now: now) else { return nil }
    guard isRamadan(state, now: now), let today = state.times(on: now) else { return n }
    let imsak = timeOn(today.imsak, now), aksam = timeOn(today.aksam, now)
    if now >= imsak && now < aksam { return Next(key: "iftar", at: aksam, previous: imsak) }
    let cal = PrayerZone.calendar
    if now < imsak {
      // Gece yarısından sonra: bugünün imsakına; önceki sınır dünün akşamı.
      let yAksam = cal.date(byAdding: .day, value: -1, to: now).flatMap { state.times(on: $0) }?.aksam ?? today.aksam
      return Next(key: "sahur", at: imsak, previous: timeOn(yAksam, now, dayOffset: -1))
    }
    let tImsak = cal.date(byAdding: .day, value: 1, to: now).flatMap { state.times(on: $0) }?.imsak ?? today.imsak
    return Next(key: "sahur", at: timeOn(tImsak, now, dayOffset: 1), previous: aksam)
  }

  /// Zamana göre sıradaki vakit (Güneş dahil; kılınmışlığa bakılmaz). Yarının verisi yoksa bugünün saatleri kullanılır.
  static func nextPrayer(_ state: WatchState, now: Date) -> Next? {
    guard let today = state.times(on: now) else { return nil }
    let cal = PrayerZone.calendar
    let tomorrow = cal.date(byAdding: .day, value: 1, to: now).flatMap { state.times(on: $0) } ?? today
    let yesterday = cal.date(byAdding: .day, value: -1, to: now).flatMap { state.times(on: $0) } ?? today
    var previous = timeOn(yesterday.yatsi, now, dayOffset: -1)
    for key in rowKeys {
      guard let hhmm = today[key] else { continue }
      let at = timeOn(hhmm, now)
      if at > now { return Next(key: key, at: at, previous: previous) }
      previous = at
    }
    return Next(key: "imsak", at: timeOn(tomorrow.imsak, now, dayOffset: 1), previous: previous)
  }

  /// Şimdi içinde bulunulan vakit (gün çemberinde gold): son geçen sınır; imsaktan önce yatsı.
  static func currentKey(_ times: PrayerTimes, now: Date) -> String {
    var current = "yatsi"
    for key in rowKeys {
      guard let hhmm = times[key] else { continue }
      if now >= timeOn(hhmm, now) { current = key } else { break }
    }
    return current
  }

  /// Kalan dakika (aşağı yuvarlanır, vakit varken en az 1): "42 dk" metni için. Telefondaki SS:DD:SS sayacıyla
  /// tutarlı: 8:16:16 kalmışsa "8 sa 16 dk".
  static func remainingMinutes(until at: Date, from now: Date) -> Int {
    max(1, Int(at.timeIntervalSince(now) / 60))
  }

  /// `now`'dan sonraki vakit sınırları (+1 sn): zaman çizelgesi giriş noktaları.
  static func boundaries(_ state: WatchState, after now: Date, days: Int = 3, limit: Int = 40) -> [Date] {
    let cal = PrayerZone.calendar
    var out: [Date] = []
    for offset in 0..<days {
      guard let day = cal.date(byAdding: .day, value: offset, to: now), let times = state.times(on: day) else { continue }
      for key in rowKeys {
        if let hhmm = times[key] { out.append(timeOn(hhmm, day).addingTimeInterval(1)) }
      }
    }
    return Array(out.filter { $0 > now }.sorted().prefix(limit))
  }

  /// Dil kodu sağdan sola mı.
  static func isRTL(_ language: String) -> Bool { language == "ar" || language == "ur" }
}

nonisolated extension WatchState {
  /// Paketin saat dilimini bu süreçte vakit saat dilimi yapar (saat uygulaması ve komplikasyonlar paketi okuyunca çağırır).
  func applyPrayerZone() {
    PrayerZone.pin(timeZone.flatMap { $0.isEmpty ? nil : TimeZone(identifier: $0) })
  }
}
