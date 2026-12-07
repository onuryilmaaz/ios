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

  /// Kullanıcı takvimi, saat dilimi yerin saat dilimi.
  static var calendar: Calendar { calendar(in: zone) }

  static func calendar(in zone: TimeZone) -> Calendar {
    var c = Calendar.current
    c.timeZone = zone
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

  /// "HH:mm" → (saat, dakika).
  static func clock(_ hhmm: String) -> (hour: Int, minute: Int) {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    return (p.first ?? 0, p.count > 1 ? p[1] : 0)
  }
}
