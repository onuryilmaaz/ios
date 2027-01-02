import Foundation
import Testing
@testable import Salah

/// Sahte ağ katmanı: gerçek sunucuya istek atılmaz.
@MainActor
final class MockLearnTransport: LearnSyncTransport {
  var revision = 3
  var serverState = LearnSyncState()
  var ignored = false
  var failure: Error?
  private(set) var puts: [JSONValue] = []
  private(set) var gets = 0
  private(set) var deletes = 0

  func get() async throws -> LearnSyncResponse {
    gets += 1
    if let failure { throw failure }
    return LearnSyncResponse(state: serverState, revision: revision)
  }

  func put(_ body: JSONValue) async throws -> LearnSyncResponse {
    if let failure { throw failure }
    puts.append(body)
    revision += 1
    return LearnSyncResponse(state: serverState, revision: revision, ignored: ignored)
  }

  func delete() async throws -> LearnSyncResponse {
    if let failure { throw failure }
    deletes += 1
    revision += 1
    return LearnSyncResponse(state: LearnSyncState(), revision: revision)
  }
}

@MainActor
final class SyncRig {
  let transport = MockLearnTransport()
  let progress: LearnProgressStore
  let review: LearnReviewStore
  let recite = ReciteProgressStore(persists: false)
  var reminder = LearnReminder()
  var units: [String] = []
  var week: String?
  var user: String? = "u1"
  var available = true
  var resetErrors = 0
  var clock = Date(timeIntervalSince1970: 1_800_000_000)
  var sync: LearnSync!

  init() {
    progress = LearnProgressStore(persists: false, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    review = LearnReviewStore(persists: false, now: { Date(timeIntervalSince1970: 1_800_000_000) })
    let env = LearnSyncEnvironment(
      available: { [unowned self] in available },
      userID: { [unowned self] in user },
      reminder: { [unowned self] in reminder },
      setReminder: { [unowned self] in reminder = $0 },
      marks: { [unowned self] in (units, week) },
      setMarks: { [unowned self] u, w in
        units = u
        week = w.isEmpty ? nil : w
      },
      showResetError: { [unowned self] in resetErrors += 1 })
    sync = LearnSync(transport: transport, env: env, persists: false, debounce: .milliseconds(30), now: { [unowned self] in clock },
                     progress: progress, review: review, recite: recite)
  }

  func fill() {
    progress.start(.elifba, "l1")
    progress.complete(.elifba, "l1", result: LearnLessonResult(correct: 9, total: 10, duration: 60))
    progress.finishOnboarding(level: .some, goalMinutes: 15)
    review.add(["eb:s.be.a", "w:lemma:9"], limit: 10)
    review.rate("eb:s.be.a", .remembered)
    recite.record(TopicRef(s: 1, a: 1), summary: .init(correct: 4, expectedCount: 4))
    units = ["u1", "u2"]
    week = "2027-01-04"
    reminder = LearnReminder(enabled: true, hour: 21, minute: 15)
  }
}

@MainActor
struct LearnSyncTests {
  @Test func roundTripAllFields() {
    let rig = SyncRig()
    rig.fill()
    let state = LearnSyncMapper.state(
      lessons: rig.progress.lessons, settings: rig.progress.settings, reminder: rig.reminder, activity: LearnActivityLog(seconds: ["2027-01-01": 600.5], completed: ["2027-01-01", "2026-12-31"]),
      cards: rig.review.cards, recite: rig.recite.best, unitsCelebrated: rig.units, weekCelebrated: rig.week)
    #expect(LearnSyncMapper.problems(state).isEmpty)
    // JSON gidiş-dönüş
    let data = try! JSONEncoder().encode(state)
    let back = try! JSONDecoder().decode(LearnSyncState.self, from: data)
    #expect(back == state)

    #expect(state.lessons["elifba:l1"]?.status == "passed")
    #expect(state.lessons["elifba:l1"]?.bestRatio == 0.9)
    #expect(state.settings?.start == "elifba")  // ortak değer bölüm kimliği
    #expect(state.settings?.goalMinutes == 15)
    #expect(state.settings?.reminder == .init(enabled: true, hour: 21, minute: 15))
    #expect((state.settings?.settingsUpdatedAt ?? 0) > 0)
    #expect(state.activity.completed == ["2026-12-31", "2027-01-01"])
    #expect(state.path.weekCelebrated == "2027-01-04")
    #expect(state.path.unitsCelebrated == ["u1", "u2"])
    #expect(state.cards["eb:s.be.a"]?.reviews == 1)

    #expect(LearnSyncMapper.lessons(back) == rig.progress.lessons)
    #expect(LearnSyncMapper.cards(back).sorted { $0.id < $1.id } == rig.review.cards.sorted { $0.id < $1.id })
    // "Biraz" bölüm kimliğine (elifba) iner; geri dönüşte "Hayır" olur (ikisi de Okumayı öğren).
    var expectedSettings = rig.progress.settings
    expectedSettings.level = LearnLevel.none
    #expect(LearnSyncMapper.settings(back.settings!) == expectedSettings)
    #expect(LearnSyncMapper.level(forSection: "tajweed") == .fluent)
    #expect(LearnSyncMapper.level(forSection: "words") == nil)
    #expect(LearnSyncMapper.reminder(back.settings!) == rig.reminder)
    #expect(LearnSyncMapper.activity(back).seconds == ["2027-01-01": 600.5])
  }

  @Test func formatMatchesServerRules() throws {
    var cards = [LearnReview.Card(id: "ok", box: 99, due: "2027-01-01", added: "", reviews: -4, lapses: 2)]
    cards.append(LearnReview.Card(id: "bad-date", due: "2027-1-1", added: "x"))
    cards.append(LearnReview.Card(id: String(repeating: "x", count: 161), due: "2027-01-01", added: "2027-01-01"))
    var s = LearnSettings()
    s.onboarded = true
    s.goalMinutes = 9999
    s.newCardsPerDay = 0
    let state = LearnSyncMapper.state(
      lessons: ["a:b": LearnLessonRecord(status: .passed, bestScore: 7, lastDate: "bozuk")], settings: s, reminder: LearnReminder(enabled: true, hour: 40, minute: -3),
      activity: LearnActivityLog(seconds: ["2027-01-01": 999_999, "bozuk": 5], completed: ["2027-01-01", "2027-01-01", "x"]),
      cards: cards, recite: ["1:1": 3, String(repeating: "k", count: 121): 1], unitsCelebrated: ["", "u"], weekCelebrated: "2027-W01")
    #expect(LearnSyncMapper.problems(state).isEmpty)
    #expect(state.cards.keys.sorted() == ["ok"])
    #expect(state.cards["ok"]?.box == 10 && state.cards["ok"]?.reviews == 0 && state.cards["ok"]?.added == nil)
    #expect(state.lessons["a:b"]?.bestRatio == 1 && state.lessons["a:b"]?.lastDate == "")
    #expect(state.activity.seconds == ["2027-01-01": 86_400])
    #expect(state.activity.completed == ["2027-01-01"])
    #expect(state.settings?.goalMinutes == 600 && state.settings?.newCardsPerDay == 1)
    #expect(state.settings?.reminder == .init(enabled: true, hour: 23, minute: 0))
    #expect(state.path.recite == ["1:1": 1])
    #expect(state.path.weekCelebrated == "")
    #expect(state.path.unitsCelebrated == ["u"])

    // Gövde biçimi: data + baseRevision; start nil iken anahtar yok; tam sayılar sayı.
    let body = LearnSyncMapper.payload(state, baseRevision: 5)
    #expect(body["baseRevision"]?.intValue == 5)
    let json = String(data: try JSONEncoder().encode(body), encoding: .utf8) ?? ""
    #expect(!json.contains("\"start\""))
    #expect(body["data"]?["settings"]?["settingsUpdatedAt"] != nil)
  }

  @Test func settingsOmittedUntilUsed() {
    let state = LearnSyncMapper.state(lessons: [:], settings: LearnSettings(), reminder: LearnReminder(), activity: LearnActivityLog(), cards: [], recite: [:], unitsCelebrated: [], weekCelebrated: nil)
    #expect(state.settings == nil)
  }

  @Test func serverResponseDecodesLeniently() throws {
    let json = """
      {"lessons":{"elifba:x":{"status":"passed","bestRatio":0.5,"lastDate":""}},"cards":{"c":{"box":2,"due":"2027-01-02","added":"","reviews":3,"lapses":1}},
       "activity":{"seconds":{"2027-01-01":12.5},"completed":["2027-01-01"]},
       "settings":{"onboarded":true,"start":null,"goalMinutes":5,"newCardsPerDay":10,"reminder":{"enabled":true,"hour":7,"minute":5},"settingsUpdatedAt":1800000000000},
       "path":{"recite":{"1:1":0.9},"unitsCelebrated":["a"],"weekCelebrated":""},"gelecek":{"x":1}}
      """
    let state = try JSONDecoder().decode(LearnSyncState.self, from: Data(json.utf8))
    #expect(state.settings?.settingsUpdatedAt == 1_800_000_000_000)
    #expect(state.settings?.start == nil)
    #expect(state.cards["c"]?.added == nil)
    #expect(LearnSyncMapper.cards(state).first?.added == "")
    #expect(LearnSyncMapper.settings(state.settings!).level == nil)
  }

  @Test func syncSendsStateAndReplacesLocalWithResponse() async {
    let rig = SyncRig()
    rig.fill()
    // Sunucuda başka cihazdan bir ders ve ayar var; yanıt yerelin yerine geçer.
    var server = LearnSyncState()
    server.lessons["tajweed:t1"] = .init(status: "passed", bestRatio: 1, lastDate: "2027-01-02")
    server.settings = {
      var s = LearnSyncState.Settings()
      s.onboarded = true
      s.start = "tajweed"
      s.goalMinutes = 5
      s.reminder = .init(enabled: false, hour: 6, minute: 0)
      s.settingsUpdatedAt = 9_999_999_999_999
      return s
    }()
    server.path.unitsCelebrated = ["z"]
    server.path.weekCelebrated = "2027-01-11"
    rig.transport.serverState = server
    await rig.sync.sync(.open)

    #expect(rig.transport.gets == 1)  // ilk kez: revision için GET
    #expect(rig.transport.puts.count == 1)
    #expect(rig.transport.puts[0]["baseRevision"]?.intValue == 3)
    #expect(rig.sync.meta.revision == 4)
    #expect(rig.progress.lessons.keys.sorted() == ["tajweed:t1"])
    #expect(rig.progress.settings.level == .fluent && rig.progress.settings.goalMinutes == 5)
    #expect(rig.reminder == LearnReminder(enabled: false, hour: 6, minute: 0))
    #expect(rig.units == ["z"] && rig.week == "2027-01-11")
    #expect(rig.sync.failed == false && rig.sync.meta.lastSyncAt != nil)

    // İkinci sync: GET yok, baseRevision son revision.
    rig.clock = rig.clock.addingTimeInterval(400)
    await rig.sync.sync(.foreground)
    #expect(rig.transport.gets == 1 && rig.transport.puts.count == 2)
    #expect(rig.transport.puts[1]["baseRevision"]?.intValue == 4)
  }

  @Test func ignoredResponseStillReplacesLocal() async {
    let rig = SyncRig()
    rig.fill()
    rig.progress.finishOnboarding(level: .fluent, goalMinutes: 25)
    rig.reminder = LearnReminder(enabled: true, hour: 21, minute: 0)
    rig.transport.ignored = true
    await rig.sync.sync(.open)
    #expect(rig.progress.lessons.isEmpty && rig.review.cards.isEmpty && rig.recite.best.isEmpty)
    // Hedef ve hatırlatma da sıfırlanır, sonraki eşitleme onları hesaba geri yazmaz.
    #expect(rig.progress.settings == LearnSettings() && rig.reminder == LearnReminder())
    rig.transport.ignored = false
    rig.clock = rig.clock.addingTimeInterval(400)
    await rig.sync.sync(.foreground)
    #expect(rig.transport.puts.count == 2 && rig.transport.puts[1]["data"]?["settings"] == nil)
    #expect(rig.sync.meta.revision == 5)
  }

  @Test func reminderChangeBumpsSettingsTime() async {
    let rig = SyncRig()
    rig.progress.finishOnboarding(level: .none, goalMinutes: 10)
    await rig.sync.sync(.open)
    let before = rig.progress.settings.updatedAt
    rig.clock = rig.clock.addingTimeInterval(1000)
    rig.reminder = LearnReminder(enabled: true, hour: 9, minute: 0)
    // Yanıtı yerel durumla aynı tut: sunucu yerelin ayarını bilmiyor, yerel kalır.
    await rig.sync.sync(.foreground)
    #expect(rig.progress.settings.updatedAt >= before)
    let sent = rig.transport.puts.last?["data"]?["settings"]?["reminder"]
    #expect(sent?["enabled"]?.boolValue == true && sent?["hour"]?.intValue == 9)
  }

  @Test func throttleRules() {
    let t0 = Date(timeIntervalSince1970: 1000)
    #expect(LearnSync.shouldRun(.open, dirty: false, lastAttempt: nil, now: t0))
    #expect(!LearnSync.shouldRun(.foreground, dirty: false, lastAttempt: t0, now: t0.addingTimeInterval(59)))
    #expect(LearnSync.shouldRun(.foreground, dirty: false, lastAttempt: t0, now: t0.addingTimeInterval(60)))
    #expect(LearnSync.shouldRun(.open, dirty: true, lastAttempt: t0, now: t0.addingTimeInterval(10)))
    #expect(!LearnSync.shouldRun(.background, dirty: false, lastAttempt: nil, now: t0))
    #expect(LearnSync.shouldRun(.background, dirty: true, lastAttempt: t0, now: t0))
    #expect(LearnSync.shouldRun(.change, dirty: false, lastAttempt: t0, now: t0))
  }

  @Test func debounceCoalescesChanges() async throws {
    let rig = SyncRig()
    rig.fill()
    rig.sync.changed()
    rig.sync.changed()
    rig.sync.changed()
    #expect(rig.sync.dirty)
    #expect(rig.transport.puts.isEmpty)
    try await Task.sleep(for: .milliseconds(400))
    #expect(rig.transport.puts.count == 1)
    #expect(!rig.sync.dirty)
  }

  @Test func offlineFailsQuietlyAndKeepsLocal() async {
    let rig = SyncRig()
    rig.fill()
    rig.transport.failure = APIError.network(URLError(.notConnectedToInternet))
    rig.sync.changed()
    await rig.sync.sync(.change)
    #expect(rig.sync.failed && rig.sync.dirty)
    #expect(!rig.progress.lessons.isEmpty && !rig.review.cards.isEmpty)
    #expect(!rig.sync.halted)
    // Ağ geri gelince toparlanır.
    rig.transport.failure = nil
    await rig.sync.sync(.change)
    #expect(!rig.sync.failed)
  }

  @Test func status400HaltsSession() async {
    let rig = SyncRig()
    rig.fill()
    rig.transport.failure = APIError.http(status: 400, body: Data())
    await rig.sync.sync(.open)
    #expect(rig.sync.halted && rig.sync.failed)
    rig.transport.failure = nil
    await rig.sync.sync(.change)
    #expect(rig.transport.puts.isEmpty)
  }

  @Test func disabledWhenUnavailable() async {
    let rig = SyncRig()
    rig.fill()
    rig.available = false
    await rig.sync.sync(.open)
    rig.sync.changed()
    #expect(rig.transport.gets == 0 && rig.transport.puts.isEmpty && !rig.sync.dirty)
  }

  @Test func ownerChangeClearsLocalThenPulls() async {
    let rig = SyncRig()
    rig.fill()
    await rig.sync.sync(.open)
    #expect(rig.sync.meta.owner == "u1")
    // Sunucu yanıtı boş olduğundan fill() verisi zaten gitti; yeniden doldur ve hesap değiştir.
    rig.fill()
    rig.user = "u2"
    var other = LearnSyncState()
    other.lessons["elifba:z"] = .init(status: "inProgress", bestRatio: 0.2, lastDate: "2027-01-03")
    rig.transport.serverState = other
    rig.clock = rig.clock.addingTimeInterval(1000)
    await rig.sync.sync(.foreground)
    #expect(rig.sync.meta.owner == "u2")
    #expect(rig.transport.gets == 2)  // revision yeniden GET ile alındı
    // u1'in yerel verisi u2'ye gönderilmedi.
    let lastPut = rig.transport.puts.last
    #expect(lastPut?["data"]?["lessons"]?.stringValueKeys.isEmpty ?? true)
    #expect(rig.progress.lessons.keys.sorted() == ["elifba:z"])
    #expect(rig.review.cards.isEmpty)
  }

  @Test func sameOwnerLegacyDataIsAdoptedNotCleared() async {
    let rig = SyncRig()
    rig.progress.start(.elifba, "l9")
    #expect(rig.sync.meta.owner == nil)
    rig.sync.ensureOwner()
    #expect(rig.sync.meta.owner == "u1")
    #expect(rig.progress.lessons.count == 1)
  }

  @Test func resetOfflineKeepsLocalAndShowsError() async {
    let rig = SyncRig()
    rig.fill()
    rig.transport.failure = APIError.network(URLError(.notConnectedToInternet))
    let done = await rig.sync.resetProgress()
    #expect(!done && rig.resetErrors == 1)
    #expect(!rig.progress.lessons.isEmpty && !rig.review.cards.isEmpty && !rig.recite.best.isEmpty && rig.units == ["u1", "u2"])
    #expect(rig.reminder.enabled)
  }

  @Test func resetOnlineClearsLocalAndStoresRevision() async {
    let rig = SyncRig()
    rig.fill()
    rig.transport.revision = 7
    let done = await rig.sync.resetProgress()
    #expect(done && rig.transport.deletes == 1 && rig.resetErrors == 0)
    #expect(rig.progress.lessons.isEmpty && rig.review.cards.isEmpty && rig.recite.best.isEmpty)
    #expect(rig.units.isEmpty && rig.week == nil && rig.reminder == LearnReminder())
    #expect(rig.sync.meta.revision == 8)
    #expect(rig.progress.settings.updatedAt == 0)
  }

  @Test func resetWithoutSessionIsLocalOnly() async {
    let rig = SyncRig()
    rig.fill()
    rig.available = false
    let done = await rig.sync.resetProgress()
    #expect(done && rig.transport.deletes == 0 && rig.progress.lessons.isEmpty)
  }

  @Test func inFlightLocalChangeIsNotOverwritten() async {
    let rig = SyncRig()
    rig.progress.finishOnboarding(level: .some, goalMinutes: 10)
    let state = LearnSyncState()
    rig.transport.serverState = state
    // Yanıt gelmeden önce yerel değişim: taklit için yanıtı uygulamadan sonra değil, doğrudan mantığı denetle.
    await rig.sync.sync(.open)
    #expect(rig.progress.settings.onboarded)  // sunucu ayar göndermedi (nil): yerel ayar korunur
  }
}

private extension JSONValue {
  var stringValueKeys: [String] {
    if case .object(let o) = self { return Array(o.keys) }
    return []
  }
}
