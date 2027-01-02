import CryptoKit
import Foundation
import Observation

// MARK: - Taşıma

struct UserDataItem: Codable, Equatable, Sendable {
  var k: String
  var id: String
  var v: JSONValue
  var at: Int64
  var del: Bool
}

struct UserDataPage: Codable, Equatable, Sendable {
  var cursor: Int
  var changes: [UserDataItem]
  var more: Bool
}

protocol UserDataTransport {
  func sync(since: Int, changes: [UserDataItem]) async throws -> UserDataPage
}

/// `POST /user-data/sync`.
struct UserDataAPI: UserDataTransport {
  static func decode(_ data: Data) throws -> UserDataPage {
    struct Envelope: Decodable { var data: UserDataPage }
    do { return try JSONDecoder().decode(Envelope.self, from: data).data }
    catch { throw APIError.decoding(error) }
  }

  func sync(since: Int, changes: [UserDataItem]) async throws -> UserDataPage {
    let items = changes.map {
      JSONValue.object(["k": .string($0.k), "id": .string($0.id), "v": $0.v, "at": .number(Double($0.at)), "del": .bool($0.del)])
    }
    let body: JSONValue = .object(["since": .number(Double(since)), "changes": .array(items)])
    return try Self.decode(try await APIClient.shared.send("POST", "/user-data/sync", body: body, timeout: 30))
  }
}

struct UserDataEnvironment {
  var available: () -> Bool
  var userID: () -> String?

  static let live = UserDataEnvironment(
    available: { !DebugLaunch.isIsolated && AuthStore.shared.isAuthenticated && AppControlStore.shared.supports("userData") },
    userID: { AuthStore.shared.user?.id })
}

// MARK: - Motor

/// Hesaba bağlı veri eşitlemesi (`.orkestra/hesap-verisi.md`, Android ile aynı). Depolar yalnız `changed()` der;
/// motor her türün dışa aktarımını son eşitlenen özetlerle (gölge) karşılaştırır.
@MainActor
@Observable
final class UserDataSync {
  static let shared = UserDataSync(
    storage: .live,
    adapters: UserDataAdapters.all(storage: .live, user: { AuthStore.shared.user?.id }, reload: { UserDataSync.reload($0) }))

  nonisolated static let ownerKey = "@salah_user_data_owner_v1"
  nonisolated static let journalKey = "@salah_journal_sync_ok_v1"
  nonisolated static func stateKey(_ user: String) -> String { "@salah_user_data_v1_\(user)" }
  nonisolated static func stashKey(_ user: String) -> String { "@salah_user_data_stash_v1_\(user)" }
  nonisolated static let minInterval: TimeInterval = 60
  /// Sunucu sınırları: istekte kayıt ve gövde; tek değer.
  nonisolated static let chunk = (count: 200, bytes: 1_500_000)
  nonisolated static let valueLimit = 1_200_000

  enum Trigger { case open, foreground, change, background }

  struct Mark: Codable, Equatable {
    var h: String
    var at: Int64
  }
  struct State: Codable, Equatable {
    var cursor: Int?
    var shadow: [String: Mark] = [:]
    /// İlk eşitleme (bütün parçalar ve sayfalar) tamamlandı.
    var done = false
  }

  /// Dua defteri gönderilebilir mi (kullanıcı bilgilendirildi).
  private(set) var journalOK = false
  /// Hesaptan tasarım geldikçe artar; açık Studio listesini tazeler.
  var studioRevision = 0
  private(set) var halted = false
  private(set) var dirty = false

  @ObservationIgnored private let transport: UserDataTransport
  @ObservationIgnored private let env: UserDataEnvironment
  @ObservationIgnored private let storage: UserDataStorage
  @ObservationIgnored private let adapters: [UserDataAdapter]
  @ObservationIgnored private let debounce: Duration
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private var running = false
  @ObservationIgnored private var rerun = false
  /// Uygulama sırasında depoların kaydı `changed()` saymasın.
  @ObservationIgnored private var applying = false
  /// Çıkış ve hesap değişiminde artar: süren turun yanıtı atılır.
  @ObservationIgnored private var epoch = 0
  @ObservationIgnored private var lastAttempt: Date?
  @ObservationIgnored private var debounceTask: Task<Void, Never>?

  init(
    transport: UserDataTransport = UserDataAPI(), env: UserDataEnvironment = .live, storage: UserDataStorage,
    adapters: [UserDataAdapter], debounce: Duration = .seconds(5), now: @escaping () -> Date = Date.init
  ) {
    self.transport = transport
    self.env = env
    self.storage = storage
    self.adapters = adapters
    self.debounce = debounce
    self.now = now
    checkJournal()
  }

  /// İlk çalışmada defter boşsa izin hazır sayılır; doluysa kullanıcı onaylayana kadar gönderilmez.
  /// Yerel veri silinmeden önce de çağrılır: boşalan defter onaysız izin almasın.
  private func checkJournal() {
    if storage.get(Self.journalKey) == nil {
      let empty = adapters.first { $0.kind == "dua-journal" }?.export().isEmpty ?? true
      storage.set(empty ? "1" : "0", Self.journalKey)
      journalOK = empty
    } else {
      journalOK = storage.get(Self.journalKey) == "1"
    }
  }

  var available: Bool { env.available() }

  /// Hesaptan gelen veri yazılınca bellekteki depolar tazelenir.
  private static func reload(_ kind: String) {
    switch kind {
    case "quran-bookmark": QuranBookmarkStore.shared.reload()
    case "quran-note": QuranNoteStore.shared.reload()
    case "quran-favorites", "quran-last", "mushaf-page", "mushaf-mark": QuranReadingStore.shared.reload()
    case "hifz": HifzStore.shared.reload(); GoalsWidgetSync.publish()
    case "dua-favorite": DuaFavorites.shared.reload()
    case "topic-saved": TopicSavedStore.shared.reload()
    case "dua-journal": DuaJournalStore.shared.reload()
    case "studio":
      shared.studioRevision += 1
      StudioSync.publish()
      Task { await StudioSync.refreshAccess() }
    case "ezkar":
      EzkarProgressStore.shared.reload()
      Task { await NotificationStore.shared.reschedule() }
    case "teheccud": GoalsWidgetSync.publish()
    case "kaza-per-day": KazaStore.shared.reloadPerDay()
    default: break
    }
  }

  // MARK: Tetikleyiciler

  func changed() {
    guard !applying, available, !halted else { return }
    dirty = true
    debounceTask?.cancel()
    debounceTask = Task { [weak self, debounce] in
      try? await Task.sleep(for: debounce)
      guard !Task.isCancelled else { return }
      await self?.sync(.change)
    }
  }

  func flushForBackground() async {
    guard available, dirty else { return }
    debounceTask?.cancel()
    let task = BackgroundTask(name: "user-data-sync")
    await sync(.background)
    task.end()
  }

  func sync(_ trigger: Trigger) async {
    guard available, !halted else { return }
    switch trigger {
    case .change: break
    case .background: if !dirty { return }
    case .open, .foreground:
      if !dirty, let lastAttempt, now().timeIntervalSince(lastAttempt) < Self.minInterval { return }
    }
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
      await cycle()
    } while rerun && !halted && available && rounds < 3
  }

  /// Kullanıcı defter ekranında bilgilendirmeyi onayladı.
  func approveJournal() {
    storage.set("1", Self.journalKey)
    journalOK = true
    changed()
  }

  // MARK: Hesap değişimi

  private func quietly(_ work: () -> Void) {
    let before = applying
    applying = true
    work()
    applying = before
  }

  private func reset() {
    epoch += 1
    debounceTask?.cancel()
    dirty = false
    halted = false
    rerun = false
    lastAttempt = nil
  }

  /// Yerel veriyi sahibine saklar ve siler.
  private func stash(_ owner: String) {
    let values = adapters.filter { !$0.perUser }.reduce(into: [String: [String: JSONValue]]()) { out, a in
      let items = a.export()
      if !items.isEmpty { out[a.kind] = items }
    }
    // Önceden kalan stash (beklenmedik) korunur, yeni veri üstüne yazar.
    let merged = stashed(owner).merging(values) { $0.merging($1) { $1 } }
    if !merged.isEmpty { storage.encode(merged, Self.stashKey(owner)) }
    quietly { for a in adapters where !a.perUser { a.clear() } }
    // Sahip en son silinir: yarıda kesilirse sonraki açılış stash'i geri yükler.
    storage.set(nil, Self.ownerKey)
  }

  private func stashed(_ user: String) -> [String: [String: JSONValue]] {
    storage.decode([String: [String: JSONValue]].self, Self.stashKey(user)) ?? [:]
  }

  private func restore(_ user: String) {
    guard storage.get(Self.stashKey(user)) != nil else { return }
    let values = stashed(user)
    quietly {
      for a in adapters where !a.perUser {
        guard let items = values[a.kind]?.filter({ !a.expired($0.key) }), !items.isEmpty else { continue }
        a.apply(items.mapValues { $0 })
      }
    }
    storage.set(nil, Self.stashKey(user))
  }

  /// Girişte ve açılışta: misafir verisi hesaba katılır, hesabın saklanan verisi geri gelir (aynı kayıtta o kalır).
  func adopt(_ user: String) {
    let owner = storage.get(Self.ownerKey)
    if owner == user {
      // Çıkış yarıda kesildiyse (süreç öldü) yerel boş, stash doludur: geri yüklenmezse toplu silme sayılırdı.
      restore(user)
      return
    }
    checkJournal()
    reset()
    if let owner { stash(owner) }
    restore(user)
    storage.set(user, Self.ownerKey)
  }

  /// Çıkışta (zorunlu dahil), kullanıcı henüz oturumdayken.
  func signingOut() {
    reset()
    guard let owner = storage.get(Self.ownerKey) else { return }
    checkJournal()
    stash(owner)
  }

  /// Hesap silindi: saklanan veri, gölge ve tasarımlar da gider.
  func forget(_ user: String) {
    if storage.get(Self.ownerKey) == user { signingOut() }
    storage.set(nil, Self.stashKey(user))
    storage.set(nil, Self.stateKey(user))
    storage.set(nil, StudioSync.key(user))
  }

  // MARK: Tur

  /// Anahtarları sıralı JSON'un kısa özeti.
  static func hash(_ value: JSONValue) -> String {
    SHA256.hash(data: encoded(value)).prefix(8).map { String(format: "%02x", $0) }.joined()
  }

  private static func encoded(_ value: JSONValue) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return (try? encoder.encode(value)) ?? Data()
  }

  private func nowMs() -> Int64 { Int64((now().timeIntervalSince1970 * 1000).rounded()) }

  private func hashes() -> [String: String] {
    adapters.reduce(into: [:]) { out, a in
      for (id, v) in a.export() { out["\(a.kind)/\(id)"] = Self.hash(v) }
    }
  }

  /// Gölgeye göre gönderilecek değişiklikler; eski güne ait kayıtlar gölgeden sessizce düşer.
  private func diff(_ state: inout State) -> [UserDataItem] {
    let stamp = nowMs()
    var out: [UserDataItem] = []
    for a in adapters where a.kind != "dua-journal" || journalOK {
      let items = a.export()
      for (id, v) in items.sorted(by: { $0.key < $1.key }) where (1...160).contains(id.utf16.count) {
        let mark = state.shadow["\(a.kind)/\(id)"]
        guard mark?.h != Self.hash(v) else { continue }
        // Sunucunun almayacağı büyüklükteki kayıt bütün eşitlemeyi durdurmasın.
        guard String(decoding: Self.encoded(v), as: UTF8.self).utf16.count <= Self.valueLimit else { continue }
        let at = mark.map { max(stamp, $0.at + 1) } ?? (state.done ? stamp : a.time(id) ?? 1)
        out.append(.init(k: a.kind, id: id, v: v, at: max(0, at), del: false))
      }
      let prefix = a.kind + "/"
      for (key, mark) in state.shadow.sorted(by: { $0.key < $1.key }) where key.hasPrefix(prefix) {
        let id = String(key.dropFirst(prefix.count))
        guard items[id] == nil else { continue }
        if a.expired(id) { state.shadow[key] = nil }
        else { out.append(.init(k: a.kind, id: id, v: .null, at: max(stamp, mark.at + 1), del: true)) }
      }
    }
    return out
  }

  private static func take(_ queue: inout [UserDataItem]) -> [UserDataItem] {
    var size = 0
    var count = 0
    for item in queue.prefix(chunk.count) {
      let bytes = encoded(item.v).count + item.id.utf8.count + 100
      if count > 0 && size + bytes > chunk.bytes { break }
      size += bytes
      count += 1
    }
    let batch = Array(queue.prefix(count))
    queue.removeFirst(count)
    return batch
  }

  private func cycle() async {
    lastAttempt = now()
    guard let owner = env.userID() else { return }
    adopt(owner)
    let turn = epoch
    checkJournal()
    var state = storage.decode(State.self, Self.stateKey(owner)) ?? State()
    var since = state.cursor ?? 0
    var queue = diff(&state)
    dirty = false
    var skipped = false
    do {
      while true {
        let batch = Self.take(&queue)
        let base = hashes()
        let page = try await transport.sync(since: since, changes: batch)
        guard turn == epoch, env.userID() == owner else { return }
        if apply(page.changes, sent: batch, base: base, waiting: Set(queue.map { "\($0.k)/\($0.id)" }), state: &state) { skipped = true }
        let stuck = page.cursor <= since && batch.isEmpty
        since = page.cursor
        state.cursor = since
        storage.encode(state, Self.stateKey(owner))
        if queue.isEmpty && (!page.more || stuck) { break }
      }
      state.done = true
      storage.encode(state, Self.stateKey(owner))
      if skipped {
        dirty = true
        rerun = true
      }
    } catch let APIError.http(status, _) where status == 400 && turn == epoch {
      halted = true
      NSLog("UserDataSync: sunucu 400 döndü, bu oturumda durduruldu")
    } catch {
      // Ağ, 401, 429, 5xx: sonraki fırsatta.
      if turn == epoch { dirty = true }
    }
  }

  /// Yanıtı yazar ve gölgeyi günceller. Yerelde bu arada değişmiş kayıt ezilmez (true döner).
  private func apply(
    _ changes: [UserDataItem], sent: [UserDataItem], base: [String: String], waiting: Set<String>, state: inout State
  ) -> Bool {
    let sentByKey = Dictionary(sent.map { ("\($0.k)/\($0.id)", $0) }) { $1 }
    let returned = Set(changes.map { "\($0.k)/\($0.id)" })
    var skipped = false
    for a in adapters {
      let incoming = changes.filter { $0.k == a.kind }
      guard !incoming.isEmpty else { continue }
      let current = a.export()
      var updates: [String: JSONValue?] = [:]
      var times: [String: Int64] = [:]
      for item in incoming {
        let key = "\(a.kind)/\(item.id)"
        // Sırada gönderilmeyi bekleyen kayıt: sonucu kendi isteğinde belli olur.
        if waiting.contains(key) { continue }
        if a.expired(item.id) { state.shadow[key] = nil; continue }
        let expected = sentByKey[key].map { $0.del ? nil : Self.hash($0.v) } ?? base[key]
        if current[item.id].map(Self.hash) != expected { skipped = true; continue }
        updates.updateValue(item.del || item.v == .null ? nil : item.v, forKey: item.id)
        times[item.id] = item.at
      }
      guard !updates.isEmpty else { continue }
      quietly { a.apply(updates) }
      let after = a.export()
      for (id, at) in times {
        state.shadow["\(a.kind)/\(id)"] = after[id].map { Mark(h: Self.hash($0), at: at) }
      }
    }
    for (key, item) in sentByKey where !returned.contains(key) {
      state.shadow[key] = item.del ? nil : Mark(h: Self.hash(item.v), at: item.at)
    }
    return skipped
  }
}
