import Foundation
import Testing
@testable import Salah

@MainActor
struct OfflineQueueTests {
  private final class Fixture {
    var items: [OfflineQueue.Item] = []
    var sent: [OfflineQueue.Item] = []
    var failure: (any Error)?
    var continuation: CheckedContinuation<Void, Never>?
    var pauseNext = false

    func queue() -> OfflineQueue {
      OfflineQueue(read: { self.items }, write: { self.items = $0 }, send: { item in
        self.sent.append(item)
        if self.pauseNext {
          self.pauseNext = false
          await withCheckedContinuation { self.continuation = $0 }
        }
        if let failure = self.failure { throw failure }
      })
    }

    func waitForSend() async throws {
      for _ in 0..<1000 {
        if continuation != nil { return }
        await Task.yield()
      }
      throw Failure.didNotSuspend
    }

    func resume() {
      continuation?.resume()
      continuation = nil
    }
  }

  @Test func clearDropsOnlyThatAccount() {
    let f = Fixture()
    let q = f.queue()
    q.enqueue(method: "post", url: "/mine", body: nil)
    q.enqueue(method: "post", url: "/theirs", body: nil, owner: "other")
    #expect(q.pendingCount == 1)
    q.clear("test")
    #expect(q.pendingCount == 0)
    #expect(f.items.map(\.url) == ["/theirs"])
  }

  private func accountQueue(_ f: Fixture, _ account: @escaping @MainActor () -> String?) -> OfflineQueue {
    OfflineQueue(read: { f.items }, write: { f.items = $0 }, send: { item in
      f.sent.append(item)
      if let failure = f.failure { throw failure }
    }, account: account)
  }

  @Test func accountsAreSeparatedAndSurviveSignOut() async {
    let f = Fixture()
    var user: String? = "A"
    let q = accountQueue(f) { user }
    q.enqueue(method: "post", url: "/a", body: nil, clientRef: "ref-a")
    user = nil
    #expect(q.pendingCount == 0)
    #expect(await q.flush() == 0)
    user = "B"
    #expect(q.pendingCount == 0)
    #expect(q.pendingClientRefs().isEmpty)
    q.remove(clientRef: "ref-a")
    #expect(!q.update(clientRef: "ref-a") { $0 })
    q.enqueue(method: "post", url: "/b", body: nil, clientRef: "ref-a", replacingClientRef: true)
    #expect(await q.flush() == 1)
    #expect(f.sent.map(\.url) == ["/b"])
    #expect(f.items.map(\.url) == ["/a"])
    user = "A"
    #expect(q.pendingCount == 1)
    #expect(await q.flush() == 1)
    #expect(f.sent.map(\.url) == ["/b", "/a"])
    #expect(q.lastSyncedAt != nil)
  }

  @Test func adoptLegacyClaimsOnlyOwnerlessItems() {
    let f = Fixture()
    f.items = [
      .init(id: "1", method: "post", url: "/old", body: nil, queuedAt: ""),
      .init(id: "2", method: "post", url: "/other", body: nil, queuedAt: "", owner: "B"),
    ]
    let q = accountQueue(f) { "A" }
    #expect(q.pendingCount == 0)
    q.adoptLegacy("A")
    #expect(q.pendingCount == 1)
    #expect(f.items.map(\.owner) == ["A", "B"])
  }

  @Test func limitIsPerAccount() {
    let f = Fixture()
    f.items = [.init(id: "b", method: "post", url: "/b", body: nil, queuedAt: "", owner: "B")]
      + (0..<2000).map { .init(id: "\($0)", method: "post", url: "/\($0)", body: nil, queuedAt: "", owner: "test") }
    let q = f.queue()
    q.enqueue(method: "post", url: "/new", body: nil)
    #expect(q.pendingCount == 2000)
    #expect(f.items.first?.url == "/b")
    #expect(f.items[1].url == "/1")
    #expect(f.items.last?.url == "/new")
  }

  @Test func submitHandlesAllFourOutcomes() async throws {
    let f = Fixture()
    let q = f.queue()
    let sent = try await q.submit(method: "post", url: "/ok", body: nil) {
      #expect(f.items.map(\.url) == ["/ok"])
      #expect(q.pendingCount == 0)
      return 7
    }
    guard case .sent(7) = sent else { Issue.record("sent"); return }
    #expect(f.items.isEmpty)

    let offline = try await q.submit(method: "post", url: "/offline", body: nil) { () -> Int in
      throw APIError.network(URLError(.notConnectedToInternet))
    }
    guard case .queued = offline else { Issue.record("queued"); return }
    #expect(q.pendingCount == 1)
    q.clear("test")

    await #expect(throws: APIError.self) {
      try await q.submit(method: "post", url: "/bad", body: nil) { () -> Int in throw APIError.http(status: 400, body: Data()) }
    }
    #expect(f.items.isEmpty)

    await #expect(throws: CancellationError.self) {
      try await q.submit(method: "post", url: "/cancelled", body: nil) { () -> Int in throw CancellationError() }
    }
    #expect(f.items.map(\.url) == ["/cancelled"])
  }

  @Test func submitBehindPendingItemKeepsOrder() async throws {
    let f = Fixture()
    let q = f.queue()
    q.enqueue(method: "post", url: "/mark", body: nil)
    var direct = false
    let outcome = try await q.submit(method: "delete", url: "/undo", body: nil) { direct = true }
    guard case .queued = outcome else { Issue.record("queued"); return }
    for _ in 0..<1000 where !f.items.isEmpty { await Task.yield() }
    #expect(!direct)
    #expect(f.sent.map(\.url) == ["/mark", "/undo"])
  }

  @Test func flushDuringSubmitNeverSendsTwice() async throws {
    let f = Fixture()
    let q = f.queue()
    let submit = Task {
      try await q.submit(method: "post", url: "/slow", body: nil) {
        await withCheckedContinuation { f.continuation = $0 }
      }
    }
    try await f.waitForSend()
    q.enqueue(method: "post", url: "/next", body: nil)
    #expect(q.pendingCount == 1)
    #expect(await q.flush() == 0)
    #expect(f.sent.isEmpty)
    f.resume()
    _ = try await submit.value
    for _ in 0..<1000 where !f.items.isEmpty { await Task.yield() }
    #expect(f.sent.map(\.url) == ["/next"])
  }

  private func mark(_ prayer: String) -> JSONValue { ["prayer_time": .string(prayer), "date": "2026-12-20"] }

  @Test func undoWaitsForTheMarkStillInFlight() async throws {
    let f = Fixture()
    let q = f.queue()
    var order: [String] = []
    let first = Task {
      try await q.submit(method: "post", url: "/prayer/track", body: mark("fajr")) {
        await withCheckedContinuation { f.continuation = $0 }
        order.append("mark")
      }
    }
    try await f.waitForSend()
    let undo = Task { try await q.submit(method: "delete", url: "/prayer/track", body: mark("fajr")) { order.append("undo") } }
    // Başka vakit beklemez.
    _ = try await q.submit(method: "post", url: "/prayer/track", body: mark("dhuhr")) { order.append("other") }
    for _ in 0..<50 { await Task.yield() }
    #expect(order == ["other"])
    f.resume()
    _ = try await first.value
    guard case .sent = try await undo.value else { Issue.record("sent"); return }
    #expect(order == ["other", "mark", "undo"])
    #expect(f.items.isEmpty)
    #expect(f.sent.isEmpty)
  }

  @Test func undoStaysQueuedWhenTheMarkCouldNotBeSent() async throws {
    let f = Fixture()
    // Bağlantı geri alma sonuçlanana kadar yok: arka plandaki gönderim araya girip sırayı değiştiremesin.
    f.failure = URLError(.notConnectedToInternet)
    let q = f.queue()
    let first = Task {
      try await q.submit(method: "post", url: "/prayer/track", body: mark("fajr")) { () async throws -> Int in
        await withCheckedContinuation { f.continuation = $0 }
        throw URLError(.notConnectedToInternet)
      }
    }
    try await f.waitForSend()
    var direct = false
    let undo = Task { try await q.submit(method: "delete", url: "/prayer/track", body: mark("fajr")) { direct = true } }
    for _ in 0..<50 { await Task.yield() }
    f.resume()
    _ = try await first.value
    guard case .queued = try await undo.value else { Issue.record("queued"); return }
    #expect(!direct)
    #expect(f.items.map(\.method) == ["post", "delete"])
    f.failure = nil
    for _ in 0..<1000 where !f.items.isEmpty {
      await q.flush()
      await Task.yield()
    }
    #expect(f.items.isEmpty)
    #expect(f.sent.suffix(2).map(\.method) == ["post", "delete"])
  }

  @Test func adminPanelIsOfferedOnlyForMfaErrors() {
    let mfa = APIError.http(status: 403, body: Data(#"{"success":false,"code":"MFA_REQUIRED"}"#.utf8))
    #expect(AdminAPI.needsPanel(mfa))
    #expect(!AdminAPI.needsPanel(APIError.http(status: 403, body: Data(#"{"success":false}"#.utf8))))
    #expect(!AdminAPI.needsPanel(APIError.http(status: 500, body: Data())))
  }

  @Test func dayMergeAppliesPendingOperations() {
    func item(_ method: String, _ url: String, _ body: JSONValue?, _ ref: String? = nil) -> OfflineQueue.Item {
      .init(id: UUID().uuidString, method: method, url: url, body: body, clientRef: ref, queuedAt: "2026-12-20T10:00:00.000Z")
    }
    let day = "2026-12-20"
    func prayer(_ method: String, _ id: String, _ date: String = "2026-12-20") -> OfflineQueue.Item {
      item(method, "/prayer/track", ["prayer_time": .string(id), "date": .string(date)])
    }
    let pending = [
      prayer("post", "asr"), prayer("delete", "fajr"), prayer("post", "isha", "2026-12-19"),
      prayer("post", "dhuhr"), prayer("delete", "dhuhr"),
    ]
    #expect(DayMerge.prayers(["fajr"], day: day, pending: pending) == ["asr"])

    func log(_ id: String, ref: String? = nil) -> TrackerLog {
      var log = TrackerLog(id: id, date: day, activity_type: "dua", value: .object([:]), notes: nil, created_at: nil)
      log.client_ref = ref
      return log
    }
    let body: JSONValue = ["activity_type": "dua", "date": .string(day), "value": .object([:])]
    let logs = DayMerge.logs(
      [log("1"), log("2", ref: "offline-sent"), log("3", ref: "offline-gone")], day: day,
      pending: [
        item("post", "/tracker", body, "offline-sent"), item("post", "/tracker", body, "offline-new"),
        item("delete", "/tracker/1", nil), item("delete", "/tracker/by-client-ref/offline-gone", nil, "offline-gone"),
      ])
    #expect(logs.map(\.id) == ["2", "offline-new"])
  }

  @Test func dayCacheKeepsNewestDaysPerOwner() {
    let key = UUID().uuidString
    defer { LocalStore.remove(key) }
    let cache = DayCache(key: key)
    for i in 0..<95 { cache.setPrayers(["fajr"], day: String(format: "2026-%03d", i), owner: "A") }
    #expect(cache.day("2026-004", owner: "A") == nil)
    #expect(DayCache(key: key).day("2026-005", owner: "A")?.prayers == ["fajr"])
    #expect(cache.day("2026-094", owner: "B") == nil)
    cache.apply(.init(id: "q", method: "delete", url: "/prayer/track",
      body: ["prayer_time": "fajr", "date": "2026-094"], queuedAt: "", owner: "A"))
    #expect(cache.day("2026-094", owner: "A")?.prayers == [])
    cache.clear("A")
    #expect(cache.day("2026-094", owner: "A") == nil)
  }

  @Test func sentTrackerEntryIsCachedEvenForAnUnloadedDay() {
    let key = UUID().uuidString
    defer { LocalStore.remove(key) }
    let cache = DayCache(key: key)
    cache.apply(.init(id: "q", method: "post", url: "/tracker",
      body: ["activity_type": "dua", "date": "2026-12-20", "value": .object([:])],
      clientRef: "offline-1", queuedAt: "", owner: "A"))
    #expect(cache.day("2026-12-20", owner: "A")?.logs?.map(\.id) == ["offline-1"])
    cache.mark("asr", done: true, day: "2026-12-20", owner: "A")
    cache.mark("asr", done: true, day: "2026-12-20", owner: "A")
    #expect(cache.day("2026-12-20", owner: "A")?.prayers == ["asr"])
    cache.mark("asr", done: false, day: "2026-12-20", owner: "A")
    #expect(cache.day("2026-12-20", owner: "A")?.prayers == [])
  }

  @Test func onSentFiresOnlyForSuccessfulFlush() async throws {
    let f = Fixture()
    let q = f.queue()
    var sent: [String] = []
    q.onSent = { sent.append($0.url) }
    try await q.submit(method: "post", url: "/direct", body: nil) {}
    q.enqueue(method: "post", url: "/queued", body: nil)
    f.failure = APIError.http(status: 400, body: Data())
    await q.flush()
    q.enqueue(method: "post", url: "/ok", body: nil)
    f.failure = nil
    await q.flush()
    #expect(sent == ["/ok"])
  }

  private enum Failure: Error { case didNotSuspend, unexpected }

  @Test func submitKeepsItemOnTransientServerError() async throws {
    let fixture = Fixture()
    fixture.failure = APIError.http(status: 503, body: Data())
    let queue = fixture.queue()
    let outcome = try await queue.submit(method: "post", url: "/a", body: nil) { () async throws -> Int in
      throw APIError.http(status: 503, body: Data())
    }
    guard case .queued = outcome else { Issue.record("kayıt kuyrukta kalmalı"); return }
    #expect(fixture.items.map(\.url) == ["/a"])
  }

  @Test func decodesAndReplaysRNPersistedQueueInOrder() async throws {
    let fixture = Fixture()
    let raw = #"[{"id":"q_1_abc","method":"post","url":"/gamification/track","body":{"prayerId":"dhuhr","date":"2026-10-17"},"queuedAt":"2026-10-17T09:00:00.000Z"},{"id":"q_2_xyz","method":"delete","url":"/tracker/42","clientRef":"offline-42","queuedAt":"2026-10-17T09:01:00.000Z"}]"#
    fixture.items = try JSONDecoder().decode([OfflineQueue.Item].self, from: Data(raw.utf8))
    let queue = fixture.queue()
    queue.adoptLegacy("test")
    #expect(queue.pendingCount == 2)
    #expect(queue.pendingClientRefs() == ["offline-42"])
    #expect(await queue.flush() == 2)
    #expect(fixture.sent.map(\.id) == ["q_1_abc", "q_2_xyz"])
    #expect(fixture.sent[0].body?["date"]?.stringValue == "2026-10-17")
    #expect(fixture.sent[1].body == nil)
    #expect(queue.pendingCount == 0)
  }

  @Test func newEntryDuringSendSurvivesAndIsSentNext() async throws {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    fixture.pauseNext = true
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    queue.enqueue(method: "delete", url: "/second", body: nil, clientRef: "new")
    #expect(queue.pendingCount == 2)
    fixture.resume()
    #expect(await flush.value == 2)
    #expect(fixture.sent.map(\.url) == ["/first", "/second"])
    #expect(queue.pendingCount == 0)
  }

  @Test func trackerCancellationSurvivesALostCreationResponse() async throws {
    let ref = "offline-1700000000000-aabbcc"
    let cancel = "/tracker/by-client-ref/\(ref)"
    var items: [OfflineQueue.Item] = []
    let fixture = Fixture()
    let queue = OfflineQueue(read: { items }, write: { items = $0 }, send: { item in
      fixture.sent.append(item)
      if item.method == "post" {
        await withCheckedContinuation { fixture.continuation = $0 }
        throw URLError(.timedOut)
      }
    })
    queue.enqueue(method: "post", url: "/tracker", body: ["date": .string("2026-12-14")], clientRef: ref)
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    queue.enqueue(method: "delete", url: cancel, body: nil, clientRef: ref, replacingClientRef: true)
    #expect(queue.pendingTrackerDeletes() == [ref])
    fixture.resume()
    #expect(await flush.value == 1)
    #expect(fixture.sent.map(\.url) == ["/tracker", cancel])
    #expect(fixture.sent.first?.requestBody?["client_ref"] == .string(ref))
    #expect(items.isEmpty)
  }

  @Test func removedWaitingEntryIsNeverReintroduced() async throws {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    queue.enqueue(method: "post", url: "/cancelled", body: nil, clientRef: "cancel")
    fixture.pauseNext = true
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    queue.remove(clientRef: "cancel")
    fixture.resume()
    #expect(await flush.value == 1)
    #expect(fixture.sent.map(\.url) == ["/first"])
    #expect(fixture.items.isEmpty)
  }

  @Test func editedWaitingEntryUsesLatestBody() async throws {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    queue.enqueue(method: "post", url: "/tracker", body: ["notes": "before"], clientRef: "edit")
    fixture.pauseNext = true
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    #expect(queue.update(clientRef: "edit") { _ in ["notes": "after"] })
    fixture.resume()
    #expect(await flush.value == 2)
    #expect(fixture.sent.last?.body?["notes"]?.stringValue == "after")
  }

  @Test func overlappingFlushDoesNotDuplicateRequests() async throws {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    fixture.pauseNext = true
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    #expect(queue.isFlushing)
    #expect(await queue.flush() == 0)
    fixture.resume()
    #expect(await flush.value == 1)
    #expect(fixture.sent.count == 1)
    #expect(!queue.isFlushing)
  }

  @Test func networkFailurePreservesConcurrentEntryAndSurvivesReload() async throws {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    fixture.pauseNext = true
    fixture.failure = APIError.network(URLError(.notConnectedToInternet))
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    queue.enqueue(method: "post", url: "/new", body: nil)
    fixture.resume()
    #expect(await flush.value == 0)
    #expect(queue.pendingCount == 2)
    #expect(!queue.isFlushing)
    fixture.failure = nil
    fixture.sent = []
    let relaunched = fixture.queue()
    #expect(await relaunched.flush() == 2)
    #expect(fixture.sent.map(\.url) == ["/first", "/new"])
  }

  @Test func serverAndUnexpectedFailuresKeepRequestsForRetry() async {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    for error in [APIError.http(status: 503, body: Data()) as any Error, Failure.unexpected] {
      fixture.failure = error
      #expect(await queue.flush() == 0)
      #expect(queue.pendingCount == 1)
      #expect(!queue.isFlushing)
    }
    fixture.failure = nil
    #expect(await queue.flush() == 1)
  }

  @Test func permanentClientFailureDropsOnlyFailedEntryAndContinues() async {
    let fixture = Fixture()
    var sent: [String] = []
    let queue = OfflineQueue(read: { fixture.items }, write: { fixture.items = $0 }, send: { item in
      sent.append(item.url)
      if item.url == "/invalid" { throw APIError.http(status: 400, body: Data()) }
    })
    queue.enqueue(method: "post", url: "/invalid", body: nil)
    queue.enqueue(method: "post", url: "/valid", body: nil)
    var callbackCount: Int?
    queue.onFlushed = { callbackCount = $0 }
    #expect(await queue.flush() == 1)
    #expect(sent == ["/invalid", "/valid"])
    #expect(callbackCount == 1)
    #expect(queue.pendingCount == 0)
  }

  @Test(arguments: [401, 403, 408, 429])
  func recoverableClientFailurePreservesQueue(status: Int) async {
    let fixture = Fixture()
    let queue = fixture.queue()
    queue.enqueue(method: "post", url: "/first", body: nil)
    queue.enqueue(method: "delete", url: "/second", body: nil)
    fixture.failure = APIError.http(status: status, body: Data())
    #expect(await queue.flush() == 0)
    #expect(queue.pendingCount == 2)
    #expect(fixture.sent.map(\.url) == ["/first"])
    fixture.failure = nil
    #expect(await queue.flush() == 2)
  }

  @Test func sessionBecomingUnavailableStopsBeforeNextRequest() async throws {
    let fixture = Fixture()
    var ready = true
    let queue = OfflineQueue(read: { fixture.items }, write: { fixture.items = $0 }, send: { item in
      fixture.sent.append(item)
      await withCheckedContinuation { fixture.continuation = $0 }
    }, canFlush: { ready })
    queue.enqueue(method: "post", url: "/first", body: nil)
    queue.enqueue(method: "post", url: "/second", body: nil)
    let flush = Task { await queue.flush() }
    try await fixture.waitForSend()
    ready = false
    fixture.resume()
    #expect(await flush.value == 1)
    #expect(fixture.sent.map(\.url) == ["/first"])
    #expect(fixture.items.map(\.url) == ["/second"])
    #expect(queue.pendingCount == 1)
  }

  @Test func isolatedQueueDoesNotSendOrRemoveAnything() async {
    let fixture = Fixture()
    var called = false
    let queue = OfflineQueue(read: { fixture.items }, write: { fixture.items = $0 }, send: { _ in called = true }, canFlush: { false })
    queue.enqueue(method: "post", url: "/tracker", body: nil)
    #expect(await queue.flush() == 0)
    #expect(!called)
    #expect(queue.pendingCount == 1)
  }
}
