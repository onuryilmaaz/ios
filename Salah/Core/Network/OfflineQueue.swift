import Foundation
import Network

/// Çevrimdışı mutation kuyruğu. RN'deki services/offlineQueue.service.ts ile
/// aynı anahtar ve kayıt biçimi (`@salah_offline_queue`): RN'de bekleyen
/// kayıtlar güncellemeden sonra buradan gönderilir.
///
/// FIFO oynatılır; "işaretle → geri al" gibi ardışık işlemler sırayla gitmeli.
@Observable
final class OfflineQueue {
  static let shared: OfflineQueue = {
    let queue = OfflineQueue(
      read: { LocalStore.decode([Item].self, key) ?? [] },
      write: { LocalStore.encode($0, for: key) },
      send: { item in
        try await APIClient.shared.send(item.method.uppercased(), item.url, body: item.requestBody)
      },
      canFlush: { !DebugLaunch.isIsolated && AuthStore.shared.isAuthenticated },
      // Oturum yüklenmeden gelen işaret (widget, alarm, arka plan) kaybolmasın: saklı kullanıcı geçerlidir.
      account: { AuthStore.shared.user?.id ?? LocalStore.decode(AuthUser.self, TokenStore.storedUserKey)?.id },
      readStamps: { LocalStore.decode([String: Date].self, stampKey) ?? [:] },
      writeStamps: { LocalStore.encode($0, for: stampKey) }
    )
    queue.onSent = { DayCache.shared.apply($0) }
    return queue
  }()

  struct Item: Codable, Equatable {
    var id: String
    var method: String
    var url: String
    var body: JSONValue?
    var clientRef: String?
    var queuedAt: String
    /// Kaydı yapan hesap. Eski sürümün kayıtlarında yok (`adoptLegacy`).
    var owner: String?

    var requestBody: JSONValue? {
      // Eski sürümden taşınan ibadet kayıtlarında kimlik yalnız kuyrukta bulunur.
      guard method.lowercased() == "post", url == "/tracker",
            let clientRef, case .object(var payload) = body else { return body }
      if payload["client_ref"] == nil { payload["client_ref"] = .string(clientRef) }
      return .object(payload)
    }
  }

  enum Submission<T> {
    case sent(T)
    case queued
  }

  private static let key = "@salah_offline_queue"
  private static let stampKey = "@salah_last_sync_v1"
  /// Hesap başına.
  /// Oturum yenilenemedi, zaman aşımı, hız sınırı ya da sunucu geçici olarak yok: kayıt düşmez, sonra gönderilir.
  private static let transient: Set<Int> = [401, 408, 429, 502, 503, 504]
  private static let maxSize = 2000

  private var items: [Item] = []
  private var stamps: [String: Date] = [:]
  /// `submit` ile gönderimi süren kayıtlar: `flush` onları göndermez.
  private var inFlight: Set<String> = []
  /// Aynı kayda (gün + vakit) giden son doğrudan istek: sonraki, o bitmeden yola çıkmaz.
  @ObservationIgnored private var tails: [String: (id: String, task: AsyncStream<Void>)] = [:]
  private(set) var isFlushing = false
  /// Başarılı gönderim sonrası (store'lar sunucudan tazelenir).
  @ObservationIgnored var onFlushed: ((Int) -> Void)?
  /// `flush`'ın gönderdiği her kayıt (gün önbelleği güncellenir; `submit` sonucunu çağıran store yazar).
  @ObservationIgnored var onSent: ((Item) -> Void)?

  @ObservationIgnored private let readItems: @MainActor () -> [Item]
  @ObservationIgnored private let writeItems: @MainActor ([Item]) -> Void
  @ObservationIgnored private let send: @MainActor (Item) async throws -> Void
  @ObservationIgnored private let canFlush: @MainActor () -> Bool
  @ObservationIgnored private let account: @MainActor () -> String?
  @ObservationIgnored private let writeStamps: @MainActor ([String: Date]) -> Void

  /// Testlerde yalnız bellekte depo ve sahte gönderici kullanılır.
  init(
    read: @escaping @MainActor () -> [Item],
    write: @escaping @MainActor ([Item]) -> Void,
    send: @escaping @MainActor (Item) async throws -> Void,
    canFlush: @escaping @MainActor () -> Bool = { true },
    account: @escaping @MainActor () -> String? = { "test" },
    readStamps: @MainActor () -> [String: Date] = { [:] },
    writeStamps: @escaping @MainActor ([String: Date]) -> Void = { _ in }
  ) {
    readItems = read
    writeItems = write
    self.send = send
    self.canFlush = canFlush
    self.account = account
    self.writeStamps = writeStamps
    items = read()
    stamps = readStamps()
  }

  /// Etkin hesabın bekleyen kayıt sayısı (gönderimi süren sayılmaz).
  var pendingCount: Int {
    guard let owner = account() else { return 0 }
    return items.count { $0.owner == owner && !inFlight.contains($0.id) }
  }

  /// Kuyruğun hesabı (await'ten önce alınır).
  var accountID: String? { account() }

  var lastSyncedAt: Date? { account().flatMap { stamps[$0] } }

  func markSynced(_ owner: String? = nil) {
    guard let owner = owner ?? account() else { return }
    stamps[owner] = Date()
    writeStamps(stamps)
  }

  /// Etkin hesabın kayıtları, gönderilecekleri sırayla.
  func pendingItems() -> [Item] {
    guard let owner = account() else { return [] }
    return read().filter { $0.owner == owner }
  }

  func hasPending(prefix: String) -> Bool {
    pendingItems().contains { $0.url.hasPrefix(prefix) }
  }

  /// - Parameter owner: await sonrasında kaydı baştaki hesaba yazmak için; verilmezse etkin hesap.
  func enqueue(method: String, url: String, body: JSONValue?, clientRef: String? = nil, replacingClientRef: Bool = false,
               owner: String? = nil) {
    guard let owner = owner ?? account() else { return }
    append(method: method, url: url, body: body, clientRef: clientRef, replacingClientRef: replacingClientRef, owner: owner)
  }

  /// Önce kuyruğa yazar (istek sırasında uygulama kapansa da kaybolmasın), sonra `direct` ile gönderir.
  /// Daha eski bekleyen kayıt varsa sırayı bozmamak için yalnız sıraya koyar.
  @discardableResult
  func submit<T>(method: String, url: String, body: JSONValue?, clientRef: String? = nil,
                 direct: @MainActor () async throws -> T) async throws -> Submission<T> {
    guard let owner = account() else { return .sent(try await direct()) }
    let blocked = isFlushing || read().contains { $0.owner == owner && !inFlight.contains($0.id) }
    let item = append(method: method, url: url, body: body, clientRef: clientRef, replacingClientRef: false, owner: owner)
    if blocked {
      Task { await flush() }
      return .queued
    }
    inFlight.insert(item.id)
    let target = Self.target(url: url, body: body).map { "\(owner)|\($0)" }
    let previous = target.flatMap { tails[$0]?.task }
    let (finished, finish) = AsyncStream<Void>.makeStream()
    if let target { tails[target] = (item.id, finished) }
    defer {
      inFlight.remove(item.id)
      if let target, tails[target]?.id == item.id { tails[target] = nil }
      finish.finish()
      if read().contains(where: { $0.owner == owner && $0.id != item.id }) { Task { await flush() } }
    }
    if let previous {
      for await _ in previous {}
      try Task.checkCancellation()
      // Öndeki istek gidemediyse ya da hesap değiştiyse bu da sırada bekler.
      let queue = read()
      guard account() == owner, let mine = queue.firstIndex(where: { $0.id == item.id }),
        !queue[..<mine].contains(where: { $0.owner == owner && !inFlight.contains($0.id) })
      else { return .queued }
    }
    do {
      let value = try await direct()
      drop(item.id)
      markSynced(owner)
      return .sent(value)
    } catch is CancellationError {
      throw CancellationError()
    } catch where error.isNetworkError || (error as? APIError)?.status.map(Self.transient.contains) == true {
      return .queued
    } catch {
      drop(item.id)
      throw error
    }
  }

  /// Namaz işareti ve geri alması aynı kayda yazar; sıraları sonucu belirler.
  private static func target(url: String, body: JSONValue?) -> String? {
    guard case .object(let fields)? = body, case .string(let prayer)? = fields["prayer_time"] else { return nil }
    guard case .string(let date)? = fields["date"] else { return "\(url)|\(prayer)" }
    return "\(url)|\(prayer)|\(date)"
  }

  /// Eski sürüm çıkışta kuyruğu sildiği için sahipsiz kayıtlar o an oturumu açık hesabındır.
  func adoptLegacy(_ owner: String) {
    var queue = read()
    guard queue.contains(where: { $0.owner == nil }) else { return }
    for i in queue.indices where queue[i].owner == nil { queue[i].owner = owner }
    write(queue)
  }

  /// Kuyrukta HÂLÂ bekleyen kayıtların clientRef'leri: hangi iyimser (offline)
  /// kaydın gerçekten sunucuya gitmediğini bilmenin tek güvenilir yolu.
  func pendingClientRefs() -> Set<String> {
    Set(pendingItems().compactMap(\.clientRef))
  }

  func pendingTrackerDeletes() -> Set<String> {
    Set(pendingItems().compactMap { item in
      guard item.method.lowercased() == "delete", item.url.hasPrefix("/tracker/") else { return nil }
      return item.url.split(separator: "/").last.map(String.init)
    })
  }

  /// Sunucuya hiç gitmemiş offline kaydı iptal eder.
  func remove(clientRef: String) {
    guard let owner = account() else { return }
    write(read().filter { $0.owner != owner || $0.clientRef != clientRef })
  }

  /// Yalnız kalıcı hesap silmede; çıkışta kayıtlar korunur.
  func clear(_ owner: String) {
    write(read().filter { $0.owner != owner })
    stamps[owner] = nil
    writeStamps(stamps)
  }

  /// Henüz gönderilmemiş isteğin gövdesini günceller (offline kayıt düzenleme).
  @discardableResult
  func update(clientRef: String, _ transform: (JSONValue?) -> JSONValue?) -> Bool {
    guard let owner = account() else { return false }
    var queue = read()
    guard let i = queue.firstIndex(where: { $0.owner == owner && $0.clientRef == clientRef }) else { return false }
    queue[i].body = transform(queue[i].body)
    write(queue)
    return true
  }

  /// - Başarılı → düşer. Kalıcı 4xx → düşer, devam.
  /// - Oturum/izin, timeout, hız sınırı, 5xx ve ağ hatası → kayıt korunur.
  @discardableResult
  func flush() async -> Int {
    guard canFlush() else { return 0 }
    guard !isFlushing else { return 0 }
    guard let owner = account(), read().contains(where: { $0.owner == owner }) else { return 0 }
    isFlushing = true
    defer { isFlushing = false }

    var synced = 0
    while canFlush(), account() == owner, let item = read().first(where: { $0.owner == owner }), !inFlight.contains(item.id) {
      do {
        try await send(item)
        synced += 1
        onSent?(item)
      } catch {
        // Bu sırada iptalle değiştirilen isteği yeniden deneme.
        if !read().contains(where: { $0.id == item.id }) { continue }
        if error.isNetworkError || account() != owner { break }
        // Refresh servisi 503 döndüğünde asıl istek hâlâ 401 olabilir.
        // Yetki, zaman aşımı ve hız sınırı hataları da yeniden denenmelidir.
        guard Self.isPermanentRejection(error) else { break }
      }
      // await sırasında ekleme/silme/düzenleme yapılmış olabilir. Yalnız
      // gönderilen kaydı güncel depodan çıkar; eski kopya yenileri ezmesin.
      drop(item.id)
    }
    if synced > 0 {
      markSynced(owner)
      onFlushed?(synced)
    }
    return synced
  }

  /// Yeniden denense de kabul edilmeyecek istek (kayıt düşer). Misafir aktarımı da aynı kuralı kullanır.
  static func isPermanentRejection(_ error: any Error) -> Bool {
    guard let status = (error as? APIError)?.status else { return false }
    return (400..<500).contains(status) && ![401, 403, 408, 429].contains(status)
  }

  @discardableResult
  private func append(method: String, url: String, body: JSONValue?, clientRef: String?, replacingClientRef: Bool,
                      owner: String) -> Item {
    let item = Item(
      id: "q_\(Int(Date().timeIntervalSince1970 * 1000))_\(String(UUID().uuidString.prefix(6)).lowercased())",
      method: method,
      url: url,
      body: body,
      clientRef: clientRef,
      queuedAt: ISO8601DateFormatter.withFractionalSeconds.string(from: Date()),
      owner: owner
    )
    var queue = read().filter { !replacingClientRef || $0.owner != owner || $0.clientRef != clientRef }
    queue.append(item)
    var excess = queue.count { $0.owner == owner } - Self.maxSize
    if excess > 0 {
      queue.removeAll {
        guard excess > 0, $0.owner == owner else { return false }
        excess -= 1
        return true
      }
    }
    write(queue)
    return item
  }

  private func drop(_ id: String) {
    write(read().filter { $0.id != id })
  }

  private func read() -> [Item] {
    readItems()
  }

  private func write(_ items: [Item]) {
    writeItems(items)
    self.items = items
  }
}

/// Bağlantı gelince kuyruğu boşaltır.
@Observable
final class NetworkMonitor {
  static let shared = NetworkMonitor()

  private(set) var isOnline = true
  @ObservationIgnored private let monitor = NWPathMonitor()

  private init() {
    #if DEBUG
    // `-SalahDebugNoNetwork YES`: çevrimdışı görünümü denemek için.
    if UserDefaults.standard.bool(forKey: "SalahDebugNoNetwork") { isOnline = false; return }
    #endif
    monitor.pathUpdateHandler = { path in
      let online = path.status == .satisfied
      Task { @MainActor in
        let cameOnline = online && !NetworkMonitor.shared.isOnline
        NetworkMonitor.shared.isOnline = online
        if cameOnline { await SyncStatus.shared.syncNow() }
      }
    }
    monitor.start(queue: DispatchQueue(label: "salah.network"))
  }
}

extension ISO8601DateFormatter {
  nonisolated(unsafe) static let withFractionalSeconds: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
}
