import Foundation

/// Diyanet vakitleri ("HH:mm") SEÇİLEN YERİN yerel saatidir; cihazın saat dilimi değil. Vakit saatini ana,
/// "bugün hangi gün" sorusunu ve vakitten çıkarılan her hesabı bu saat diliminin takvimiyle yap.
///
/// Kaynak sırası: uygulama içinde `pin` ile iliştirilen değer (uygulama seçimden bulur; Watch, bağlandığı
/// durumdan alır; testler sabitler) → App Group'taki `salah_prayer_tz` (widget uzantısı okur) → cihaz saat dilimi.
/// Hiçbiri yoksa davranış eskisiyle aynıdır (cihaz saat dilimi).
nonisolated enum PrayerZone {
  static let appGroupID = "group.com.onur6541.salah.shared"
  /// App Group anahtarı: saat dilimi kimliği ("Europe/Berlin"). Yoksa ya da geçersizse cihaz saat dilimi.
  static let storageKey = "salah_prayer_tz"

  private static let lock = NSLock()
  nonisolated(unsafe) private static var pinned: TimeZone?
  nonisolated(unsafe) private static var memo: (id: String, zone: TimeZone)?

  /// Vakitlerin ait olduğu saat dilimi.
  static var zone: TimeZone {
    lock.lock()
    defer { lock.unlock() }
    if let pinned { return pinned }
    guard let id = UserDefaults(suiteName: appGroupID)?.string(forKey: storageKey) else { return .current }
    if let memo, memo.id == id { return memo.zone }
    guard let zone = TimeZone(identifier: id) else { return .current }
    memo = (id, zone)
    return zone
  }

  /// Miladi takvim, saat dilimi yerin saat dilimi (cihaz Hicri/Budist olsa da tarih anahtarları Miladi).
  static var calendar: Calendar { calendar(in: zone) }

  static func calendar(in zone: TimeZone) -> Calendar {
    var c = deviceCalendar
    c.timeZone = zone
    return c
  }

  /// Cihaz saat diliminde Miladi takvim; dil/bölge ve haftanın ilk günü kullanıcınınki.
  static var deviceCalendar: Calendar { gregorian(like: .current) }

  static func gregorian(like user: Calendar) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.locale = user.locale
    c.timeZone = user.timeZone
    c.firstWeekday = user.firstWeekday
    c.minimumDaysInFirstWeek = user.minimumDaysInFirstWeek
    return c
  }

  /// Bu süreçte saat dilimini sabitler; nil sabitlemeyi kaldırır (App Group değerine ya da cihaza döner).
  static func pin(_ zone: TimeZone?) {
    lock.lock()
    pinned = zone
    lock.unlock()
  }

  /// Uygulama: seçimden bulunan saat dilimini bu süreçte sabitler ve widget uzantısı için App Group'a yazar.
  static func publish(_ zone: TimeZone, toAppGroup: Bool = true) {
    pin(zone)
    if toAppGroup { UserDefaults(suiteName: appGroupID)?.set(zone.identifier, forKey: storageKey) }
  }

  /// Günün anahtarı "yyyy-MM-dd" (yerin saat diliminde).
  static func dayKey(_ date: Date = Date()) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  // MARK: - Namaz günü sınırı (imsak)

  /// İmsak bilinmiyorken namaz gününün başladığı dakika (04:00; sunucunun eski sürümler için kuralı).
  static let fallbackRollover = 4 * 60
  private static let imsakKey = "salah_imsak_days"
  nonisolated(unsafe) private static var imsakDays: [String: String]?

  /// Uygulama: seçili yerin gün → imsak tablosu ("yyyy-MM-dd": "HH:mm"). Boş tablo 04:00 kuralına döner.
  static func setImsaks(_ days: [String: String], persist: Bool = true) {
    lock.lock()
    imsakDays = days
    lock.unlock()
    if persist { UserDefaults.standard.set(days, forKey: imsakKey) }
  }

  /// Daha önce bir tablo yazıldı mı.
  static var hasImsaks: Bool { !imsakTable.isEmpty }

  private static var imsakTable: [String: String] {
    lock.lock()
    defer { lock.unlock() }
    if let imsakDays { return imsakDays }
    let stored = UserDefaults.standard.dictionary(forKey: imsakKey) as? [String: String] ?? [:]
    imsakDays = stored
    return stored
  }

  /// O günün imsakı; tabloda yoksa en yakın önceki (yoksa ilk) günün.
  static func imsak(on day: String) -> String? {
    let table = imsakTable
    if let exact = table[day] { return exact }
    return (table.keys.filter { $0 < day }.max() ?? table.keys.min()).flatMap { table[$0] }
  }

  /// Namaz gününün başladığı dakika. İmsak gece yarısından önceye düşüyorsa (yüksek enlem) gün 00:00'da başlar.
  static func rolloverMinutes(imsak: String?) -> Int {
    let p = (imsak ?? "").split(separator: ":").compactMap { Int($0) }
    guard p.count >= 2 else { return fallbackRollover }
    let minutes = p[0] * 60 + p[1]
    return minutes < 12 * 60 ? minutes : 0
  }

  /// "HH:mm" → (saat, dakika).
  static func clock(_ hhmm: String) -> (hour: Int, minute: Int) {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    return (p.first ?? 0, p.count > 1 ? p[1] : 0)
  }
}

/// Namaz günü ("yyyy-MM-dd"): imsakta başlar, imsaktan önce hâlâ önceki gündür. Kayıtlar bu tarihle damgalanır ve
/// sunucuya bildirilir. Gün ve imsak seçilen yerindir; imsak bilinmiyorsa sınır 04:00'tür.
/// - Parameter imsak: `now` gününün imsakı (widget kendi verisinden verir); verilmezse uygulamanın tablosundan.
nonisolated func islamicDateString(_ now: Date = Date(), imsak: String? = nil) -> String {
  let cal = PrayerZone.calendar
  let c = cal.dateComponents([.hour, .minute], from: now)
  let rollover = PrayerZone.rolloverMinutes(imsak: imsak ?? PrayerZone.imsak(on: PrayerZone.dayKey(now)))
  guard (c.hour ?? 0) * 60 + (c.minute ?? 0) < rollover else { return PrayerZone.dayKey(now) }
  return PrayerZone.dayKey(cal.date(byAdding: .day, value: -1, to: now) ?? now)
}

/// Widget'ın gönderemediği "Kıldım" (`salah_pending_prayers`, virgülle ayrılmış): "id:kaza:gün:hesap".
/// Eski biçim ("fajr", "fajr:kaza") gün ve hesap olmadan okunur.
nonisolated struct WidgetPendingPrayer: Equatable, Sendable {
  var id: String
  var kaza: Bool
  var date: String?
  var owner: String?

  var encoded: String { "\(id):\(kaza ? "kaza" : ""):\(date ?? ""):\(owner ?? "")" }

  static func decode(_ raw: String) -> [WidgetPendingPrayer] {
    raw.split(separator: ",").compactMap { entry in
      let p = entry.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
      guard let id = p.first, ["fajr", "dhuhr", "asr", "maghrib", "isha"].contains(id) else { return nil }
      func field(_ i: Int) -> String? { p.count > i && !p[i].isEmpty ? p[i] : nil }
      return WidgetPendingPrayer(id: id, kaza: field(1) == "kaza", date: field(2), owner: field(3))
    }
  }
}
