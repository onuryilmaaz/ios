import Foundation

/// Bugünkü ibadet kayıtları. RN'deki modules/tracker/tracker.store.ts ile aynı
/// davranış ve aynı cache (`@salah_tracker_cache`):
/// - Çevrimdışı eklenen kayıt `offline-` önekli geçici id alır, istek kuyruğa girer
///   (clientRef = geçici id); silme isteği kuyruktaki eklemenin yerini alır.
/// - Sunucudan liste gelince yalnız HÂLÂ kuyrukta bekleyen offline kayıtlar korunur.
@Observable
final class TrackerStore {
  static let shared = TrackerStore()

  private static let cacheKey = "@salah_tracker_cache"
  private static let offlinePrefix = "offline-"

  private struct Persisted: Codable {
    var todayLogs: [TrackerLog]
    var logsDate: String?
  }

  private struct Envelope: Codable {
    var state: Persisted
    var version: Int = 0
  }

  private(set) var todayLogs: [TrackerLog] = []
  private(set) var isLoading = false
  @ObservationIgnored private(set) var logsDate: String?

  private init() {
    if let env = LocalStore.decode(Envelope.self, Self.cacheKey) {
      todayLogs = env.state.todayLogs
      logsDate = env.state.logsDate
    }
    // Dünden kalan kayıtlar burada yan etkisiz temizlenir: set() GoalsWidgetSync üzerinden
    // TrackerStore.shared'i okur; `shared` henüz kurulurken bu kendi kendini bekleyip çöker
    // (gün değişince ilk açılış). Widget'lar öne gelişte zaten yenilenir.
    let today = localDateString()
    if logsDate != today {
      todayLogs = []
      logsDate = today
      persist()
    }
  }

  /// Diskten gelen kayıtlar dünden kaldıysa temizler.
  func ensureFreshToday() {
    let today = localDateString()
    guard logsDate != today else { return }
    set([], date: today)
  }

  func fetchTodayLogs() async {
    struct Response: Decodable {
      var success: Bool
      var data: [TrackerLog]?
    }
    isLoading = true
    defer { isLoading = false }
    // Offline: diskteki kayıtlar korunur.
    let deletes = OfflineQueue.shared.pendingTrackerDeletes()
    guard let res = try? await APIClient.shared.get("/tracker/today", as: Response.self), res.success else { return }
    let pending = OfflineQueue.shared.pendingClientRefs()
    let server = visibleServerLogs(res.data ?? [], earlierDeletes: deletes)
    let received = Set(server.compactMap(\.client_ref))
    let stillOffline = todayLogs.filter { isOffline($0.id) && pending.contains($0.id) && !received.contains($0.id) }
    set(server + stillOffline, date: localDateString())
  }

  func visibleServerLogs(_ logs: [TrackerLog], earlierDeletes: Set<String> = []) -> [TrackerLog] {
    let deletes = earlierDeletes.union(OfflineQueue.shared.pendingTrackerDeletes())
    return logs.filter { $0.type != nil && !deletes.contains($0.id) && !deletes.contains($0.client_ref ?? "") }
  }

  @discardableResult
  /// `date` (YYYY-AA-GG) verilirse kayıt o güne yazılır (geçmişe dönük giriş); bugünün listesine yalnız bugünse eklenir.
  func log(_ type: ActivityType, value: JSONValue, notes: String?, date: String? = nil) async throws -> TrackerLog? {
    struct Response: Decodable {
      var success: Bool
      var data: TrackerLog?
    }
    let now = Date()
    let today = localDateString(now)
    let targetDate = date ?? today
    let ref = Self.offlinePrefix + UUID().uuidString.lowercased()
    var body: [String: JSONValue] = [
      "activity_type": .string(type.rawValue), "value": value, "client_ref": .string(ref),
    ]
    if let notes { body["notes"] = .string(notes) }
    if let date { body["date"] = .string(date) }
    let past = targetDate != today
    do {
      let res: Response = try await APIClient.shared.post("/tracker", body: .object(body))
      guard res.success, let log = res.data else { return nil }
      if !past { set(todayLogs.filter { $0.id != log.id } + [log], date: logsDate) }
      return log
    } catch where error.isNetworkError {
      let optimistic = TrackerLog(
        id: ref, date: targetDate, activity_type: type.rawValue, value: value, notes: notes,
        created_at: ISO8601DateFormatter.withFractionalSeconds.string(from: now))
      if !past { set(todayLogs + [optimistic], date: targetDate) }
      body["date"] = .string(targetDate)
      OfflineQueue.shared.enqueue(method: "post", url: "/tracker", body: .object(body), clientRef: ref)
      return optimistic
    }
  }

  func delete(_ id: String) async throws {
    let previous = todayLogs
    set(todayLogs.filter { $0.id != id }, date: logsDate)

    if isOffline(id) {
      guard AppControlStore.shared.supports("trackerOperations") else {
        OfflineQueue.shared.remove(clientRef: id)
        return
      }
      OfflineQueue.shared.enqueue(method: "delete", url: "/tracker/by-client-ref/\(id)", body: nil, clientRef: id, replacingClientRef: true)
      await OfflineQueue.shared.flush()
      return
    }
    do {
      try await APIClient.shared.send("DELETE", "/tracker/\(id)")
    } catch where error.isNetworkError {
      OfflineQueue.shared.enqueue(method: "delete", url: "/tracker/\(id)", body: nil)
    } catch {
      set(previous, date: logsDate)
      throw error
    }
  }

  /// Çıkışta önceki kullanıcının günlük kayıtları temizlenir.
  func reset() {
    set([], date: nil)
    // set() yalnız oturum açıkken Amel widget'ını günceller; çıkışta da sıfırlanmalı.
    WidgetBridge.updateAmel(types: [], total: 0, date: localDateString())
  }

  private func isOffline(_ id: String) -> Bool { id.hasPrefix(Self.offlinePrefix) }

  private func persist() {
    LocalStore.encode(Envelope(state: Persisted(todayLogs: todayLogs, logsDate: logsDate)), for: Self.cacheKey)
  }

  private func set(_ logs: [TrackerLog], date: String?) {
    todayLogs = logs
    logsDate = date
    persist()
    GoalsWidgetSync.publish()
    // İbadet (Amel) widget'ı günün kayıtlarını gösterir.
    if AuthStore.shared.isAuthenticated {
      var seen = Set<String>()
      let types = logs.map(\.activity_type).filter { seen.insert($0).inserted }
      WidgetBridge.updateAmel(types: types, total: logs.count, date: localDateString())
    }
  }

  #if DEBUG
  /// Mağaza görseli fikstürü: bugünün örnek kayıtları (yalnız bellek).
  func preview(_ logs: [TrackerLog]) { todayLogs = logs }
  #endif
}
