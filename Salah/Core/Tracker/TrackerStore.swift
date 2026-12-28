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
    guard let owner=AuthStore.shared.user?.id else { return }
    isLoading = true
    defer { isLoading = false }
    // Offline: diskteki kayıtlar korunur.
    let deletes = OfflineQueue.shared.pendingTrackerDeletes()
    guard let res = try? await APIClient.shared.get("/tracker/today?date=\(localDateString())", as: Response.self), res.success, AuthStore.shared.user?.id == owner else { return }
    OfflineQueue.shared.markSynced(owner)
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
    ensureFreshToday()
    let now = Date()
    let today = localDateString(now)
    let targetDate = date ?? today
    let ref = Self.offlinePrefix + UUID().uuidString.lowercased()
    guard let owner=AuthStore.shared.user?.id else {
      let log=TrackerLog(id:ref,date:targetDate,activity_type:type.rawValue,value:value,notes:notes,
        created_at:ISO8601DateFormatter.withFractionalSeconds.string(from:now))
      GuestJournal.shared.add(log)
      return log
    }
    var body: [String: JSONValue] = [
      "activity_type": .string(type.rawValue), "value": value, "client_ref": .string(ref),
    ]
    if let notes { body["notes"] = .string(notes) }
    let past = targetDate != today
    // Tarih her zaman yazılır: kuyrukta bekleyen kayıt başka gün gönderilebilir.
    body["date"] = .string(targetDate)
    let request = JSONValue.object(body)
    let outcome = try await OfflineQueue.shared.submit(method: "post", url: "/tracker", body: request, clientRef: ref) {
      try await APIClient.shared.post("/tracker", body: request, as: Response.self)
    }
    guard AuthStore.shared.user?.id == owner else { return nil }
    switch outcome {
    case .sent(let res):
      guard res.success, let log = res.data else { return nil }
      DayCache.shared.updateLogs(day: targetDate, owner: owner) { $0.filter { $0.id != log.id } + [log] }
      if !past { set(todayLogs.filter { $0.id != log.id } + [log], date: logsDate) }
      return log
    case .queued:
      let optimistic = TrackerLog(
        id: ref, date: targetDate, activity_type: type.rawValue, value: value, notes: notes,
        created_at: ISO8601DateFormatter.withFractionalSeconds.string(from: now))
      if !past { set(todayLogs + [optimistic], date: targetDate) }
      return optimistic
    }
  }

  func delete(_ id: String) async throws {
    guard let owner=AuthStore.shared.user?.id else {
      GuestJournal.shared.remove(id)
      FastStore.shared.recordDeleted([id])
      return
    }
    let previous = todayLogs
    // Oruç işareti de kalkar; kuyruktayken kayıt geçici kimliğiyle saklanmıştır.
    let ids = [id, previous.first { $0.id == id }?.client_ref].compactMap { $0 }
    set(todayLogs.filter { $0.id != id }, date: logsDate)

    if isOffline(id) {
      DayCache.shared.removeLog(id, owner: owner)
      guard AppControlStore.shared.supports("trackerOperations") else {
        OfflineQueue.shared.remove(clientRef: id)
        FastStore.shared.recordDeleted(ids)
        return
      }
      OfflineQueue.shared.enqueue(method: "delete", url: "/tracker/by-client-ref/\(id)", body: nil, clientRef: id, replacingClientRef: true)
      await OfflineQueue.shared.flush()
      FastStore.shared.recordDeleted(ids)
      return
    }
    do {
      try await OfflineQueue.shared.submit(method: "delete", url: "/tracker/\(id)", body: nil) {
        try await APIClient.shared.send("DELETE", "/tracker/\(id)")
      }
      DayCache.shared.removeLog(id, owner: owner)
      FastStore.shared.recordDeleted(ids)
    } catch {
      guard AuthStore.shared.user?.id == owner else { return }
      if !(error is CancellationError) { set(previous, date: logsDate) }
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

// Entries are claimed on sign-in before any request. A failed upload stays with its owner.
@Observable
final class GuestJournal {
  struct Entry: Codable {
    var log: TrackerLog
    var prayer: String?
    var kaza = false
    var owner: String?
  }
  static let shared = GuestJournal()
  private let key: String
  private var entries: [Entry] { didSet { LocalStore.encode(entries, for:key) } }
  private var syncing = Set<String>()
  init(key:String = "tracker.guest.v1") {
    self.key = key
    entries = LocalStore.decode([Entry].self,key) ?? []
  }
  func logs(_ day:String) -> [TrackerLog] {
    entries.filter { $0.owner == nil && $0.prayer == nil && $0.log.date == day }.map(\.log)
  }
  func add(_ log:TrackerLog) { entries.append(Entry(log:log)) }
  func remove(_ id:String) { entries.removeAll { $0.owner == nil && $0.log.id == id } }
  func prayers(_ day:String) -> GamificationStore.Stats {
    let items = entries.filter { $0.owner == nil && $0.log.date == day }
    var result = GamificationStore.Stats()
    result.today_prayers = items.compactMap(\.prayer)
    result.kaza_prayers = items.filter(\.kaza).compactMap(\.prayer)
    return result
  }
  func mark(_ prayer:String, day:String, done:Bool, kaza:Bool = false) {
    if let index = entries.firstIndex(where: { $0.owner == nil && $0.log.date == day && $0.prayer == prayer }) {
      if !done { entries.remove(at:index) }
    } else if done {
      let log = TrackerLog(id:UUID().uuidString,date:day,activity_type:"prayer",value:.object([:]),notes:nil,created_at:nil)
      entries.append(Entry(log:log,prayer:prayer,kaza:kaza))
    }
  }
  func claim(_ id:String) {
    guard entries.contains(where:{ $0.owner == nil }) else { return }
    entries = entries.map { var item=$0; if item.owner == nil { item.owner=id }; return item }
  }
  func pending(_ id:String) -> [Entry] { entries.filter { $0.owner == id } }
  /// Yalnız kalıcı hesap silmede.
  func clear(_ owner:String) { entries.removeAll { $0.owner == owner } }
  func sync(_ id:String) async {
    guard !DebugLaunch.isIsolated, syncing.insert(id).inserted else { return }
    defer { syncing.remove(id) }
    var changed = false
    for entry in pending(id) {
      guard AuthStore.shared.user?.id == id, !Task.isCancelled else { return }
      let log = entry.log
      do {
        if let prayer = entry.prayer {
          try await APIClient.shared.send("POST","/prayer/track",body:["date":.string(log.date),"prayer_time":.string(prayer),"is_kaza":.bool(entry.kaza)])
        } else {
          var body:[String:JSONValue] = ["date":.string(log.date),"client_ref":.string(log.id),"activity_type":.string(log.activity_type),"value":log.value]
          if let notes=log.notes { body["notes"] = .string(notes) }
          try await APIClient.shared.send("POST","/tracker",body:.object(body))
        }
      } catch {
        // Kalıcı 4xx (ör. "zaten kaydettiniz") düşer; diğer her hatada kayıt kalır ve aktarım durur.
        if !OfflineQueue.isPermanentRejection(error) { break }
      }
      entries.removeAll { $0.owner == id && $0.log.id == log.id }
      changed = true
    }
    if changed && AuthStore.shared.user?.id == id {
      await TrackerStore.shared.fetchTodayLogs()
      if AuthStore.shared.user?.id == id { await GamificationStore.shared.fetchStats(force:true) }
    }
  }
}
