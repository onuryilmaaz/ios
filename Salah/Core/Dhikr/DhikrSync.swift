import Foundation
import Observation
import UIKit

/// Günlük sayı satırı (bu cihazın o günkü mutlak sayısı).
struct DhikrSyncDay: Equatable, Sendable {
  var day: String
  var itemId: String
  var count: Int
}

/// Sunucudaki gün toplamı (`count`: tüm cihazlar, `own`: bu kurulum).
struct DhikrSyncServerDay: Decodable, Equatable, Sendable {
  var day: String
  var itemId: String
  var count: Int
  var own: Int
}

struct DhikrSyncResponse: Equatable, Sendable {
  var serverTime: Int
  var customs: [DhikrShared.CustomItem]
  var days: [DhikrSyncServerDay]
}

/// `POST /dhikr/sync` istek gövdesi ve yanıt çözümü.
enum DhikrSyncMapper {
  static let maxCustoms = 100
  static let maxDays = 400

  static func body(installId: String, customs: [DhikrShared.CustomItem], days: [DhikrSyncDay], since: Int) -> JSONValue {
    // Sunucu sınırları (ad 1-60, not 0-200): tek taşan kayıt tüm eşlemeyi 400'e düşürmesin.
    let cs = customs.sorted { $0.updatedAt > $1.updatedAt }.prefix(maxCustoms).map { c -> JSONValue in
      let name = String(c.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
      return .object([
        "id": .string(c.id), "name": .string(name.isEmpty ? "-" : name),
        "note": .string(String(c.note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))),
        "updatedAt": .number(Double(c.updatedAt)), "deleted": .bool(c.deleted),
      ])
    }
    let ds = days.filter { $0.count >= 0 }.prefix(maxDays).map { d -> JSONValue in
      .object(["day": .string(d.day), "itemId": .string(d.itemId), "count": .number(Double(d.count))])
    }
    return .object([
      "installId": .string(installId), "customs": .array(Array(cs)), "days": .array(Array(ds)), "since": .number(Double(since)),
    ])
  }

  private struct Raw: Decodable {
    var serverTime: Int?
    var customs: [DhikrShared.CustomItem]?
    var days: [DhikrSyncServerDay]?

    enum CodingKeys: String, CodingKey { case serverTime, customs, days }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      if let v = try? c.decodeIfPresent(Int.self, forKey: .serverTime) {
        serverTime = v
      } else if let s = try? c.decodeIfPresent(String.self, forKey: .serverTime) {
        serverTime = Int(s)
      }
      customs = try c.decodeIfPresent([DhikrShared.CustomItem].self, forKey: .customs)
      days = try c.decodeIfPresent([DhikrSyncServerDay].self, forKey: .days)
    }
  }

  private struct Envelope: Decodable { var data: Raw }

  static func response(_ data: Data) throws -> DhikrSyncResponse {
    let dec = JSONDecoder()
    let raw: Raw
    if let r = try? dec.decode(Raw.self, from: data), r.serverTime != nil { raw = r } else { raw = try dec.decode(Envelope.self, from: data).data }
    guard let time = raw.serverTime else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "serverTime")) }
    return DhikrSyncResponse(serverTime: time, customs: raw.customs ?? [], days: raw.days ?? [])
  }

  /// Diğer cihazların payı: gün -> zikir -> max(0, toplam - bu kurulum).
  static func others(_ days: [DhikrSyncServerDay]) -> [String: [String: Int]] {
    var out: [String: [String: Int]] = [:]
    for d in days {
      let n = max(0, d.count - d.own)
      if n > 0 { out[d.day, default: [:]][d.itemId] = n }
    }
    return out
  }
}

protocol DhikrSyncTransport {
  func sync(_ body: JSONValue) async throws -> DhikrSyncResponse
}

struct DhikrSyncAPI: DhikrSyncTransport {
  func sync(_ body: JSONValue) async throws -> DhikrSyncResponse {
    let data = try await APIClient.shared.send("POST", "/dhikr/sync", body: body, timeout: 20)
    do { return try DhikrSyncMapper.response(data) } catch { throw APIError.decoding(error) }
  }
}

struct DhikrSyncEnvironment {
  var available: () -> Bool
  var userID: () -> String?
  var installId: () -> String

  static let live = DhikrSyncEnvironment(
    available: { !DebugLaunch.isIsolated && AuthStore.shared.isAuthenticated },
    userID: { AuthStore.shared.user?.id },
    installId: { PresenceStore.shared.installId })
}

/// Zikir eşlemesi: kendi zikirler ve günlük sayılar hesaba kaydedilir (anlık sayaç ve tesbihat cihazda kalır).
/// Yalnız oturum açıkken çalışır; hata ve ağsızlık sessizdir, sonraki fırsatta yeniden denenir.
@MainActor
@Observable
final class DhikrSync {
  static let shared = DhikrSync()
  static let metaKey = "@salah_dhikr_sync_v1"
  nonisolated static let minInterval: TimeInterval = 300

  enum Trigger { case open, foreground, change, background }

  struct Meta: Codable, Equatable {
    var owner: String?
    /// Son başarılı eşlemede alınan `serverTime`.
    var since = 0
    /// gün -> zikir -> diğer cihazların payı.
    var others: [String: [String: Int]] = [:]
  }

  private(set) var meta: Meta
  private(set) var dirty = false
  private(set) var halted = false

  @ObservationIgnored private let transport: DhikrSyncTransport
  @ObservationIgnored private let env: DhikrSyncEnvironment
  @ObservationIgnored private let persists: Bool
  @ObservationIgnored private let debounce: Duration
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private var running = false
  @ObservationIgnored private var rerun = false
  @ObservationIgnored private var lastAttempt: Date?
  @ObservationIgnored private var debounceTask: Task<Void, Never>?

  init(
    transport: DhikrSyncTransport = DhikrSyncAPI(), env: DhikrSyncEnvironment = .live, persists: Bool = true,
    debounce: Duration = .seconds(2), now: @escaping () -> Date = Date.init
  ) {
    self.transport = transport
    self.env = env
    self.persists = persists
    self.debounce = debounce
    self.now = now
    meta = persists ? (LocalStore.decode(Meta.self, Self.metaKey) ?? Meta()) : Meta()
  }

  /// "Bugün" göstergesine eklenen, diğer cihazların o günkü toplamı.
  func othersToday(_ day: String) -> Int { meta.others[day]?.values.reduce(0, +) ?? 0 }

  nonisolated static func shouldRun(_ trigger: Trigger, dirty: Bool, lastAttempt: Date?, now: Date) -> Bool {
    switch trigger {
    case .change, .open: return true
    case .background: return dirty
    case .foreground:
      guard let lastAttempt else { return true }
      return dirty || now.timeIntervalSince(lastAttempt) >= minInterval
    }
  }

  /// Kendi zikri eklendi/düzenlendi/silindi: 2 sn gecikmeyle eşle.
  func changed() {
    guard env.available(), !halted else { return }
    dirty = true
    debounceTask?.cancel()
    debounceTask = Task { [weak self, debounce] in
      try? await Task.sleep(for: debounce)
      guard !Task.isCancelled else { return }
      await self?.sync(.change)
    }
  }

  /// Arka plana geçerken: bir kez (sayımlar widget'tan da değişebilir).
  func flushForBackground() async {
    guard env.available() else { return }
    debounceTask?.cancel()
    let app = UIApplication.shared
    var id = UIBackgroundTaskIdentifier.invalid
    id = app.beginBackgroundTask(withName: "dhikr-sync") { app.endBackgroundTask(id) }
    dirty = true
    await sync(.background)
    if id != .invalid { app.endBackgroundTask(id) }
  }

  /// Çıkış: `since` sıfırlanır, başkasının payı silinir; kendi zikirler cihazda kalır.
  func reset() {
    debounceTask?.cancel()
    meta = Meta()
    dirty = false
    halted = false
    saveMeta()
  }

  func sync(_ trigger: Trigger, store: DhikrStore? = nil) async {
    guard env.available(), !halted else { return }
    guard Self.shouldRun(trigger, dirty: dirty, lastAttempt: lastAttempt, now: now()) else { return }
    if running {
      rerun = true
      return
    }
    running = true
    defer { running = false }
    var rounds = 0
    repeat {
      rerun = false
      rounds += 1
      await cycle(store ?? .shared)
    } while rerun && !halted && rounds < 3
  }

  private func saveMeta() {
    if persists { LocalStore.encode(meta, for: Self.metaKey) }
  }

  private func cycle(_ store: DhikrStore) async {
    lastAttempt = now()
    if let current = env.userID(), meta.owner != current {
      meta = Meta(owner: current)
    }
    let snap = store.syncSnapshot()
    let body = DhikrSyncMapper.body(installId: env.installId(), customs: snap.customs, days: snap.days, since: meta.since)
    do {
      let res = try await transport.sync(body)
      store.applyRemoteCustoms(res.customs)
      meta.since = res.serverTime
      meta.others = DhikrSyncMapper.others(res.days)
      dirty = false
      saveMeta()
    } catch let APIError.http(status, _) where status == 400 {
      halted = true
    } catch {
      // Sessiz: ağ yok, 401, 503; sonraki fırsatta yeniden denenir.
    }
  }
}
