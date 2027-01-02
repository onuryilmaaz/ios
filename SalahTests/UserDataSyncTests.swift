import Foundation
import Testing
@testable import Salah

/// Bellekte depo: testler gerçek LocalStore'a (simülatörde açık gerçek hesaba) dokunmaz.
private final class Memory {
  var values: [String: String] = [:]
  var storage: UserDataStorage {
    UserDataStorage(
      get: { self.values[$0] },
      set: { self.values[$1] = $0 },
      entries: { head in
        self.values.reduce(into: [:]) { if $1.key.hasPrefix(head) { $0[String($1.key.dropFirst(head.count))] = $1.value } }
      })
  }
}

/// Sözleşmedeki sunucu: yeni `at` kazanır, eşitlikte sunucu; kendi yazdığı geri dönmez, kaybeden döner.
@MainActor
private final class Server: UserDataTransport {
  var accounts: [String: [String: (item: UserDataItem, rev: Int)]] = [:]
  var revs: [String: Int] = [:]
  var user = "u1"
  var pageSize = 500
  var failure: Error?
  private(set) var requests: [[UserDataItem]] = []
  var during: (() -> Void)?

  func sync(since: Int, changes: [UserDataItem]) async throws -> UserDataPage {
    requests.append(changes)
    if let failure { throw failure }
    let user = self.user
    var data = accounts[user] ?? [:]
    var rev = revs[user] ?? 0
    var own = Set<String>()
    var lost: [UserDataItem] = []
    for c in changes {
      let key = c.k + "/" + c.id
      if let old = data[key], c.at <= old.item.at { lost.append(old.item); continue }
      rev += 1
      data[key] = (c, rev)
      own.insert(key)
    }
    accounts[user] = data
    revs[user] = rev
    let newer = data.values.filter { $0.rev > since }.sorted { $0.rev < $1.rev }
    let page = newer.prefix(pageSize)
    let more = newer.count > page.count
    var out = page.map(\.item).filter { !own.contains($0.k + "/" + $0.id) }
    out += lost.filter { l in !out.contains { $0.k == l.k && $0.id == l.id } }
    during?()
    during = nil
    return UserDataPage(cursor: more ? page.last!.rev : rev, changes: out, more: more)
  }

  func live(_ user: String = "u1") -> Int { (accounts[user] ?? [:]).values.filter { !$0.item.del }.count }
}

@MainActor
private final class Device {
  let memory: Memory
  var user: String?
  var available = true
  var day = "2027-01-01"
  var clock: Date
  var reloads: [String] = []
  var adapters: [UserDataAdapter] = []
  var sync: UserDataSync!
  let server: Server

  init(_ server: Server, user: String? = "u1", clock: TimeInterval = 1_800_000_000, memory: Memory = Memory()) {
    self.memory = memory
    self.server = server
    self.user = user
    self.clock = Date(timeIntervalSince1970: clock)
    adapters = UserDataAdapters.all(
      storage: memory.storage, user: { [unowned self] in self.user }, today: { [unowned self] in day },
      reload: { [unowned self] in reloads.append($0) })
    sync = UserDataSync(
      transport: server,
      env: UserDataEnvironment(available: { [unowned self] in available && self.user != nil }, userID: { [unowned self] in self.user }),
      storage: memory.storage, adapters: adapters, debounce: .seconds(60), now: { [unowned self] in self.clock })
  }

  func run() async {
    clock += 1
    server.user = user ?? ""
    await sync.sync(.change)
  }

  func export(_ kind: String) -> [String: JSONValue] { adapters.first { $0.kind == kind }!.export() }
  func put(_ kind: String, _ id: String, _ value: JSONValue?) {
    adapters.first { $0.kind == kind }!.apply([id: value])
  }
  var snapshot: [String: [String: JSONValue]] {
    adapters.reduce(into: [:]) { if !$1.export().isEmpty { $0[$1.kind] = $1.export() } }
  }

  func signOut() {
    sync.signingOut()
    user = nil
  }
  func signIn(_ id: String) {
    user = id
    sync.adopt(id)
  }

  /// Her türden bir kayıt, depoların kendi biçimiyle.
  func fill() {
    let m = memory.storage
    m.encode([QuranBookmarkStore.Bookmark(surah: 2, verse: 255, createdAt: 1_700_000_000_000.7)], "QURAN_BOOKMARKS_V1")
    m.encode([QuranNoteStore.Note(id: "n1", surah: 1, verse: 1, text: "not", createdAt: 1_700_000_000_000.2, updatedAt: 1_700_000_000_100.9)], "QURAN_NOTES_V1")
    m.encode([36, 18], "QURAN_FAVORITE_SURAHS")
    m.encode(QuranReadingStore.LastRead(surahId: 2, surahName: "Bakara", verseNumber: 5, updatedAt: 1_700_000_000_000.5), "QURAN_LAST_READ")
    m.set("77", "QURAN_MUSHAF_PAGE")
    m.encode(QuranReadingStore.Mark(page: 77, line: 3), "QURAN_MUSHAF_MARK")
    m.encode(MushafReadLog.Saved(date: day, pages: [3, 4]), MushafReadLog.key)
    m.encode([HifzPlan.Card(surah: 67, verse: 1, globalId: 5242, box: 2, due: "2027-01-03", reviews: 4, lapses: 1)], "@salah_hifz_v1")
    m.encode(["morning-1"], "DUA_FAVORITES")
    m.encode(["2:153:153"], TopicSavedStore.key)
    m.encode([DuaJournalEntry(id: "j1", title: "Anne", text: "dua", reminder: .init(hour: 8, minute: 5, days: [1, 5]), updatedAt: 1_700_000_000.123456)], "@salah_dua_journal_v1")
    var design = StudioDesign(id: "d1", name: "Benim")
    design.image = "aGVsbG8="
    design.canvas = StudioCanvas()
    if let user { m.encode(StudioBook(items: [design], until: Date(timeIntervalSince1970: 1_900_000_000)), StudioSync.key(user)) }
    m.encode(EzkarProgressStore.State(date: day, morning: ["a": 3], evening: ["b:c": 1]), EzkarProgressStore.key)
    m.set("true", "@salah_fitre_paid_1447")
    m.encode(["2027-01-01"], GoalsWidgetSync.teheccudDaysKey)
    m.set("4", "@salah_kaza_per_day_v1")
    m.set("1", UserDataSync.journalKey)
  }
}

@MainActor
struct UserDataSyncTests {
  private func approved(_ server: Server, clock: TimeInterval = 1_800_000_000) -> Device {
    let device = Device(server, clock: clock)
    device.memory.values[UserDataSync.journalKey] = "1"
    return device
  }

  @Test func everyKindRoundTripsAndStaysStable() async {
    let server = Server()
    let a = Device(server)
    a.fill()
    let b = approved(server)
    await a.run()
    await b.run()
    #expect(Set(a.snapshot.keys) == Set(a.adapters.map(\.kind)))
    #expect(b.snapshot == a.snapshot)
    #expect(b.reloads.contains("dua-journal") && b.reloads.contains("studio"))
    // Depo biçimi değişmedi: mevcut türlerle okunur.
    #expect(b.memory.storage.decode([QuranBookmarkStore.Bookmark].self, "QURAN_BOOKMARKS_V1")?.first?.createdAt == 1_700_000_000_001)
    #expect(b.memory.storage.decode([DuaJournalEntry].self, "@salah_dua_journal_v1")?.first?.reminder?.days == [1, 5])
    #expect(b.memory.storage.decode(StudioBook.self, StudioSync.key("u1"))?.until == .distantPast)
    // Eşit tekrar tur: hiç değişiklik yok.
    for device in [a, b, a] {
      await device.run()
      #expect(server.requests.last?.isEmpty == true)
    }
  }

  @Test func addChangeDeleteTravelBetweenDevices() async {
    let server = Server()
    let a = approved(server), b = approved(server)
    a.put("quran-bookmark", "2:1", .object(["createdAt": .number(5)]))
    b.put("dua-favorite", "x", .bool(true))
    await a.run(); await b.run(); await a.run()
    #expect(a.snapshot == b.snapshot && server.live() == 2)
    b.put("quran-bookmark", "2:1", .object(["createdAt": .number(9)]))
    await b.run(); await a.run()
    #expect(a.export("quran-bookmark")["2:1"] == .object(["createdAt": .number(9)]))
    a.put("quran-bookmark", "2:1", nil)
    await a.run(); await b.run()
    #expect(b.export("quran-bookmark").isEmpty && server.live() == 1)
  }

  @Test func accountWinsOnFirstSyncAndLocalExtrasJoin() async {
    let server = Server()
    let a = approved(server), b = approved(server)
    a.memory.values["QURAN_MUSHAF_PAGE"] = "10"
    a.memory.values["DUA_FAVORITES"] = #"["a"]"#
    await a.run()
    b.memory.values["QURAN_MUSHAF_PAGE"] = "99"
    b.memory.values["DUA_FAVORITES"] = #"["b"]"#
    await b.run(); await a.run()
    #expect(b.memory.values["QURAN_MUSHAF_PAGE"] == "10")
    #expect(Set(a.export("dua-favorite").keys) == ["a", "b"])
    #expect(a.snapshot == b.snapshot)
  }

  @Test func localChangeDuringRequestIsNotOverwritten() async {
    let server = Server()
    let a = approved(server), b = approved(server)
    a.put("quran-bookmark", "1:1", .object(["createdAt": .number(1)]))
    await a.run(); await b.run()
    b.put("quran-bookmark", "1:1", .object(["createdAt": .number(2)]))
    await b.run()
    a.clock = b.clock + 10
    server.during = { a.put("quran-bookmark", "1:1", .object(["createdAt": .number(3)])) }
    await a.run()
    #expect(a.export("quran-bookmark")["1:1"] == .object(["createdAt": .number(3)]))
    await b.run()
    #expect(b.export("quran-bookmark")["1:1"] == .object(["createdAt": .number(3)]))
  }

  /// Bekleyen (sonraki parçadaki) yerel değişikliğe ilk yanıtta gelen değer uygulanmaz; kaybeden kayıt sunucu değeriyle gölgeye girer.
  @Test func waitingAndLosingRecords() async {
    let server = Server()
    let a = approved(server), b = approved(server)
    a.put("kaza-per-day", "n", .object(["n": .number(3)]))
    await a.run()
    // Sayaç en son sırada: ikinci parçada.
    b.memory.storage.encode((0..<200).map { "f\($0)" }, "DUA_FAVORITES")
    b.memory.values["@salah_kaza_per_day_v1"] = "7"
    var between: String?
    server.during = { server.during = nil; between = b.memory.values["@salah_kaza_per_day_v1"] }
    await b.run()
    #expect(between == "7" && server.requests.count == 3)
    // İlk eşitlemede hesaptaki kazanır.
    #expect(b.memory.values["@salah_kaza_per_day_v1"] == "3")
    await b.run()
    #expect(server.requests.last?.isEmpty == true)
  }

  @Test func interruptedSignOutRestoresStashInsteadOfDeleting() async {
    let server = Server()
    let a = approved(server)
    a.signIn("u1")
    a.fill()
    await a.run()
    let mine = a.snapshot
    let count = server.live()
    // Süreç çıkışın ortasında öldü: stash yazıldı, yerel silindi, sahip duruyor.
    a.memory.storage.encode(a.snapshot.filter { $0.key != "studio" }, UserDataSync.stashKey("u1"))
    for adapter in a.adapters where !adapter.perUser { adapter.clear() }
    await a.run()
    #expect(a.snapshot == mine && server.live() == count)
    #expect(server.requests.last?.isEmpty == true)
    #expect(a.memory.values[UserDataSync.stashKey("u1")] == nil)
  }

  @Test func paginationAndChunking() async {
    let server = Server()
    server.pageSize = 70
    let a = approved(server), b = approved(server)
    a.memory.storage.encode((0..<450).map { "f\($0)" }, "DUA_FAVORITES")
    await a.run()
    #expect(server.requests.map(\.count).filter { $0 > 0 } == [200, 200, 50])
    await b.run()
    #expect(b.export("dua-favorite").count == 450)

    // Gövde sınırı: 600 KB'lık üç kayıt iki isteğe bölünür; 1,2 MB'ı aşan hiç gönderilmez.
    let big = Server()
    let c = approved(big)
    let text = String(repeating: "a", count: 600_000)
    let designs = (0..<3).map { StudioDesign(id: "d\($0)", name: "n", note: text) }
      + [StudioDesign(id: "huge", name: "n", note: text + text + text)]
    c.memory.storage.encode(StudioBook(items: designs), StudioSync.key("u1"))
    await c.run()
    #expect(big.requests.map(\.count) == [2, 1])
    #expect(big.live() == 3)
    await c.run()
    #expect(big.requests.last?.isEmpty == true && c.export("studio").count == 4)
  }

  @Test func dayAndMonthRolloverSendNoDeletes() async {
    let server = Server()
    let a = approved(server)
    a.fill()
    await a.run()
    a.day = "2027-02-02"
    await a.run()
    #expect(server.requests.last?.isEmpty == true)
    // Depo yeni güne geçip eski kaydı silse de silme gitmez.
    a.memory.storage.encode(MushafReadLog.Saved(date: a.day, pages: []), MushafReadLog.key)
    a.memory.storage.encode(EzkarProgressStore.State(date: a.day), EzkarProgressStore.key)
    a.memory.storage.encode([String](), GoalsWidgetSync.teheccudDaysKey)
    await a.run()
    #expect(server.requests.last?.isEmpty == true)
    // Gelen eski gün kaydı yok sayılır.
    let b = approved(server)
    b.day = a.day
    await b.run()
    #expect(b.export("mushaf-read").isEmpty && b.export("ezkar").isEmpty && b.export("teheccud").isEmpty)
    // Aynı gün içindeki silme gider.
    b.put("ezkar", "\(b.day):morning:z", .number(2))
    await b.run()
    b.put("ezkar", "\(b.day):morning:z", nil)
    await b.run()
    #expect(server.requests.last?.first?.del == true)
  }

  @Test func signOutStashesAndNeverLeaksToAnotherAccount() async {
    let server = Server()
    let a = approved(server)
    a.signIn("u1")
    a.fill()
    await a.run()
    let mine = a.snapshot
    // Gönderilemeyen değişiklik çıkışta kaybolmaz.
    a.put("dua-favorite", "offline", .bool(true))
    a.signOut()
    #expect(a.snapshot.isEmpty)
    #expect(a.memory.values[UserDataSync.ownerKey] == nil && a.memory.values[StudioSync.key("u1")] != nil)

    a.signIn("u2")
    await a.run()
    #expect(a.snapshot.isEmpty && server.live("u2") == 0)
    a.signOut()

    // Misafir verisi hesaba katılır; aynı kayıtta saklanan kalır.
    a.put("quran-favorites", "list", .object(["ids": .array([.number(1)])]))
    a.put("dua-favorite", "guest", .bool(true))
    a.signIn("u1")
    #expect(a.export("quran-favorites") == mine["quran-favorites"])
    #expect(Set(a.export("dua-favorite").keys) == ["morning-1", "offline", "guest"])
    #expect(a.memory.values[UserDataSync.stashKey("u1")] == nil)
    await a.run()
    let sent = Set((server.requests.last ?? []).map { "\($0.k)/\($0.id)" })
    #expect(sent == ["dua-favorite/offline", "dua-favorite/guest"])
  }

  @Test func unexpectedOwnerIsStashedFirstAndDeletionRemovesEverything() async {
    let server = Server()
    let a = approved(server)
    a.put("dua-favorite", "mine", .bool(true))
    await a.run()
    #expect(a.memory.values[UserDataSync.ownerKey] == "u1")
    a.user = "u2"
    await a.run()
    #expect(a.export("dua-favorite").isEmpty && server.live("u2") == 0)
    #expect(a.memory.values[UserDataSync.stashKey("u1")] != nil)

    a.fill()
    a.signOut()
    a.sync.forget("u2")
    for key in [UserDataSync.stashKey("u2"), UserDataSync.stateKey("u2"), StudioSync.key("u2"), "DUA_FAVORITES"] {
      #expect(a.memory.values[key] == nil, "\(key)")
    }
    #expect(a.memory.values[UserDataSync.stashKey("u1")] != nil)
  }

  @Test func journalWaitsForApproval() async {
    let server = Server()
    let memory = Memory()
    memory.storage.encode([DuaJournalEntry(id: "old", title: "eski", text: "", updatedAt: 1)], "@salah_dua_journal_v1")
    let a = Device(server, memory: memory)
    #expect(memory.values[UserDataSync.journalKey] == "0")
    await a.run()
    #expect(!a.sync.journalOK && server.live() == 0)
    // Gelen kayıt uygulanır, yerel eski kayıt yine gitmez.
    let b = approved(server)
    b.put("dua-journal", "new", .object(["title": .string("yeni"), "text": .string(""), "updatedAt": .number(5)]))
    await b.run(); await a.run()
    #expect(a.export("dua-journal").count == 2 && server.live() == 1)
    // Onaysızken silme sayılmaz.
    a.put("dua-journal", "new", nil)
    await a.run()
    #expect(server.requests.last?.isEmpty == true)
    a.sync.approveJournal()
    await a.run()
    #expect(Set((server.requests.last ?? []).map { "\($0.id):\($0.del)" }) == ["old:false", "new:true"])

    // Çıkışla boşalan defter onaysız izin almaz.
    let other = Memory()
    other.storage.encode([DuaJournalEntry(id: "old", title: "eski", text: "", updatedAt: 1)], "@salah_dua_journal_v1")
    let d = Device(server, memory: other)
    d.signIn("u1")
    d.signOut()
    d.signIn("u2")
    await d.run()
    #expect(d.export("dua-journal").isEmpty && !d.sync.journalOK && other.values[UserDataSync.journalKey] == "0")

    // Boş defterle başlayan için onay gerekmez.
    let c = Device(server)
    await c.run()
    #expect(c.sync.journalOK)
  }

  @Test func noRequestWithoutFeatureAnd400Halts() async {
    let server = Server()
    let a = approved(server)
    a.fill()
    a.available = false
    a.sync.changed()
    await a.run()
    await a.sync.flushForBackground()
    #expect(server.requests.isEmpty)

    a.available = true
    server.failure = APIError.http(status: 503, body: Data())
    await a.run()
    #expect(!a.sync.halted && a.memory.values[UserDataSync.stateKey("u1")] == nil)
    server.failure = APIError.http(status: 400, body: Data())
    await a.run()
    #expect(a.sync.halted)
    let count = server.requests.count
    await a.run()
    #expect(server.requests.count == count)
  }

  @Test func interruptedFirstSyncStillLetsAccountWin() async {
    let server = Server()
    let a = approved(server), b = approved(server)
    a.memory.values["QURAN_MUSHAF_PAGE"] = "10"
    await a.run()
    b.memory.storage.encode((0..<250).map { "f\($0)" }, "DUA_FAVORITES")
    b.memory.values["QURAN_MUSHAF_PAGE"] = "99"
    // İlk parça gider, ikincisi ağ hatası alır: ilk eşitleme tamamlanmış sayılmaz.
    server.during = { server.failure = APIError.http(status: 503, body: Data()) }
    await b.run()
    #expect(b.memory.storage.decode(UserDataSync.State.self, UserDataSync.stateKey("u1"))?.done == false)
    server.failure = nil
    await b.run()
    #expect(b.memory.values["QURAN_MUSHAF_PAGE"] == "10" && server.live() == 251)
  }

  /// Android'in yazdığı biçim (boş `styles`, yazılmayan boş alanlar, tam sayı ölçüler) iOS'ta eksiksiz açılır ve geri gönderilmez.
  @Test func readsAndroidShapedStudioDesign() async throws {
    let json = #"""
      {"id":"and","name":"Android","theme":"night","blocks":["prayer","timer"],"align":"center","serif":false,"plus":true,"note":"",
       "scale":100,"opacity":45,"icons":true,"ink":"","source":"","size":1,"styles":{"timer":{"scale":120,"space":100}},
       "canvas":{"v":2,"bg":{"palette":"night","pattern":"star","dim":45},
        "layouts":{"medium":[{"id":"e1","data":"timer","view":"ring","x":0,"y":0.1,"w":0.5,"h":0.8,"bold":false}]}}}
      """#
    let server = Server()
    let device = approved(server)
    _ = try await server.sync(since: 0, changes: [
      .init(k: "studio", id: "and", v: try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), at: 5, del: false),
    ])
    await device.run()
    let design = try #require(device.memory.storage.decode(StudioBook.self, StudioSync.key("u1"))?.items.first)
    #expect(design.id == "and" && design.plus && design.styles?["timer"]?.scale == 120)
    let element = try #require(design.canvas?.layouts["medium"]?.first)
    #expect(design.canvas?.bg.pattern == "star" && element.view == "ring" && element.h == 0.8)
    await device.run()
    #expect(server.requests.last?.isEmpty == true)
  }

  @Test func decodesServerEnvelopeAndHashIsStable() throws {
    let data = Data(#"{"success":true,"data":{"cursor":7,"more":false,"changes":[{"k":"fitre","id":"1447","v":null,"at":1800000000000,"del":true}]}}"#.utf8)
    let page = try UserDataAPI.decode(data)
    #expect(page.cursor == 7 && page.changes.first?.v == .null && page.changes.first?.at == 1_800_000_000_000)
    #expect(UserDataSync.hash(.object(["a": .number(1), "b": .bool(true)])) == UserDataSync.hash(.object(["b": .bool(true), "a": .number(1)])))
    #expect(UserDataSync.hash(.string("x")).count == 16)
  }
}
