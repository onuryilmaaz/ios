import Foundation

/// Girişli kullanıcının gördüğü günler (çevrimdışı gösterim için), hesap başına en yeni 90 gün.
/// Çıkışta silinmez; yalnız sahibi okur.
final class DayCache {
  struct Day: Codable, Equatable {
    var prayers: [String]?
    var logs: [TrackerLog]?
  }

  static let shared = DayCache()
  static let maxDays = 90

  private let key: String
  private var owners: [String: [String: Day]]

  init(key: String = "@salah_day_cache_v1") {
    self.key = key
    owners = LocalStore.decode([String: [String: Day]].self, key) ?? [:]
  }

  func day(_ date: String, owner: String) -> Day? { owners[owner]?[date] }

  func setPrayers(_ prayers: [String], day: String, owner: String) {
    change(day, owner) { $0.prayers = prayers }
  }

  func setLogs(_ logs: [TrackerLog], day: String, owner: String) {
    change(day, owner) { $0.logs = logs }
  }

  /// Yalnız indirilmiş bir liste varsa günceller.
  func updateLogs(day: String, owner: String, _ transform: ([TrackerLog]) -> [TrackerLog]) {
    guard let logs = self.day(day, owner: owner)?.logs else { return }
    setLogs(transform(logs), day: day, owner: owner)
  }

  /// Tek vakit; o gün henüz indirilmediyse de yazılır, sunucu yanıtı sonra listeyi yeniler.
  func mark(_ prayer: String, done: Bool, day: String, owner: String) {
    var prayers = self.day(day, owner: owner)?.prayers ?? []
    prayers.removeAll { $0 == prayer }
    if done { prayers.append(prayer) }
    setPrayers(prayers, day: day, owner: owner)
  }

  func removeLog(_ id: String, owner: String) {
    guard var days = owners[owner] else { return }
    for date in days.keys { days[date]?.logs?.removeAll { $0.id == id || $0.client_ref == id } }
    owners[owner] = days
    save()
  }

  /// Kuyruktan gönderilen kayıt. İbadet eklemesi gün saklanmamış olsa da yazılır: gün tekrar çevrimdışı
  /// açılınca kaybolmuş görünmesin.
  func apply(_ item: OfflineQueue.Item) {
    guard let owner = item.owner else { return }
    if item.method.lowercased() == "delete", item.url.hasPrefix("/tracker/"), let id = item.url.split(separator: "/").last {
      return removeLog(String(id), owner: owner)
    }
    guard let date = DayMerge.date(item) else { return }
    if item.url == "/tracker" {
      setLogs(DayMerge.logs(day(date, owner: owner)?.logs ?? [], day: date, pending: [item]), day: date, owner: owner)
    } else if let prayers = day(date, owner: owner)?.prayers {
      setPrayers(DayMerge.prayers(prayers, day: date, pending: [item]), day: date, owner: owner)
    }
  }

  func clear(_ owner: String) {
    owners[owner] = nil
    save()
  }

  private func change(_ date: String, _ owner: String, _ transform: (inout Day) -> Void) {
    var days = owners[owner] ?? [:]
    var value = days[date] ?? Day()
    transform(&value)
    days[date] = value
    for old in days.keys.sorted().dropLast(Self.maxDays) { days[old] = nil }
    owners[owner] = days
    save()
  }

  private func save() { LocalStore.encode(owners, for: key) }
}

/// Saklanan ya da sunucudan gelen güne, kuyrukta bekleyen işlemleri sırayla uygular.
enum DayMerge {
  /// Kaydın ait olduğu gün; tarihsiz eski kayıtlarda kuyruğa alındığı namaz günü.
  static func date(_ item: OfflineQueue.Item) -> String? {
    if let date = item.body?["date"]?.stringValue { return date }
    return ISO8601DateFormatter.withFractionalSeconds.date(from: item.queuedAt).map { islamicDateString($0) }
  }

  static func prayers(_ base: [String], day: String, pending: [OfflineQueue.Item]) -> [String] {
    var result = base
    for item in pending where item.url == "/prayer/track" && date(item) == day {
      guard let prayer = item.body?["prayer_time"]?.stringValue else { continue }
      switch item.method.lowercased() {
      case "post": if !result.contains(prayer) { result.append(prayer) }
      case "delete": result.removeAll { $0 == prayer }
      default: break
      }
    }
    return result
  }

  static func logs(_ base: [TrackerLog], day: String, pending: [OfflineQueue.Item]) -> [TrackerLog] {
    var result = base
    var deleted = Set<String>()
    for item in pending {
      let method = item.method.lowercased()
      if method == "delete", item.url.hasPrefix("/tracker/"), let id = item.url.split(separator: "/").last {
        deleted.insert(String(id))
      } else if method == "post", item.url == "/tracker", let ref = item.clientRef, date(item) == day,
        let type = item.body?["activity_type"]?.stringValue,
        !result.contains(where: { $0.id == ref || $0.client_ref == ref })
      {
        var log = TrackerLog(id: ref, date: day, activity_type: type, value: item.body?["value"] ?? .object([:]),
          notes: item.body?["notes"]?.stringValue, created_at: item.queuedAt)
        log.client_ref = ref
        result.append(log)
      }
    }
    return result.filter { $0.type != nil && !deleted.contains($0.id) && !deleted.contains($0.client_ref ?? "") }
  }
}
