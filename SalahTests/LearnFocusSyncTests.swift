import Foundation
import Testing
@testable import Salah

/// Ezber ve namaz rehberi ilerlemesinin hesaba eşitlenmesi.
struct LearnFocusSyncTests {
  private let device = [
    "memory.fatiha": "4", "memory.ihlas": "2", "memory.ihlas.done": "1", "memory.last": "fatiha", "sabah.v2": "7", "maliki.ogle": "3",
    "purity.maliki.gusul": "1", "school": "maliki", "illustration": "woman", "last.maliki": "ogle",
  ]

  @Test func newDeviceRestoresProgress() {
    let lessons = LearnFocusSync.merge(device, into: [:], today: "2027-01-01")
    #expect(lessons["focus:memory.fatiha"] == LearnLessonRecord(status: .inProgress, bestScore: 0.004, lastDate: "2027-01-01"))
    #expect(lessons["focus:memory.ihlas.done"]?.status == .passed)
    #expect(!lessons.keys.contains { $0.contains("school") || $0.contains("illustration") || $0.contains("last") })
    let state = LearnSyncMapper.state(
      lessons: lessons, settings: LearnSettings(), reminder: LearnReminder(), activity: LearnActivityLog(), cards: [], recite: [:], unitsCelebrated: [], weekCelebrated: nil)
    #expect(LearnSyncMapper.problems(state).isEmpty)
    let restored = LearnFocusSync.updates(LearnSyncMapper.lessons(state), local: [:])
    for key in ["memory.fatiha", "memory.ihlas", "memory.ihlas.done", "sabah.v2", "maliki.ogle", "purity.maliki.gusul", "memory.last"] {
      #expect(restored[key] == device[key], "\(key)")
    }
  }

  @Test func latestCourseFollowsAccount() {
    let words = ["course.words": "1798833000"], elifba = ["course.elifba": "1798833001"]
    let lessons = LearnFocusSync.merge(elifba, into: LearnFocusSync.merge(words, into: [:], today: "2027-01-01"), today: "2027-01-01")
    let restored = LearnFocusSync.updates(lessons, local: words)
    #expect(restored == elifba)
    #expect(LearnFocusSync.latestCourse(words.merging(restored) { $1 }) == .elifba)
    // Bir saniye sonrası bile yenisi sayılır.
    let later = LearnFocusSync.merge(["course.words": "1798833002"], into: lessons, today: "2027-01-01")
    #expect(LearnFocusSync.latestCourse(LearnFocusSync.updates(later, local: [:])) == .words)
    #expect(LearnFocusSync.latestCourse(["memory.fatiha": "4"]) == nil)
  }

  @Test func furthestWins() {
    let account = LearnFocusSync.merge(["memory.fatiha": "5"], into: [:], today: "2027-01-01")
    #expect(LearnFocusSync.updates(account, local: ["memory.fatiha": "2", "memory.last": "x", "school": "hanafi"]) == ["memory.fatiha": "5"])
    #expect(LearnFocusSync.updates(account, local: ["memory.fatiha": "6", "memory.last": "x", "school": "hanafi"]).isEmpty)
    let again = LearnFocusSync.merge(["memory.fatiha": "1", "memory.nas": "0", "memory.kevser.done": "0"], into: account, today: "2027-01-05")
    #expect(again == account)
    // Her adım değeri kayıpsız gidip gelir.
    for step in 1...200 {
      let one = LearnFocusSync.merge(["ogle": String(step)], into: [:], today: "2027-01-01")
      #expect(LearnFocusSync.updates(one, local: [:])["ogle"] == String(step))
    }
  }
}

@MainActor
struct LearnFocusSyncFlowTests {
  private final class Server: LearnSyncTransport {
    var state = LearnSyncState()
    var revision = 1
    var ignored = false
    func get() async throws -> LearnSyncResponse { .init(state: state, revision: revision) }
    func put(_ body: JSONValue) async throws -> LearnSyncResponse {
      struct Body: Decodable { var data: LearnSyncState }
      revision += 1
      if ignored { return .init(state: LearnSyncState(), revision: revision, ignored: true) }
      let sent = try JSONDecoder().decode(Body.self, from: JSONEncoder().encode(body)).data
      for (key, value) in sent.lessons where value.bestRatio >= (state.lessons[key]?.bestRatio ?? 0) { state.lessons[key] = value }
      return .init(state: state, revision: revision)
    }
    func delete() async throws -> LearnSyncResponse {
      state = LearnSyncState()
      revision += 1
      return .init(state: state, revision: revision)
    }
  }
  private final class Phone { var focus: [String: String] = [:]; var course: LearnSection?; init(_ f: [String: String] = [:]) { focus = f } }

  private func sync(_ phone: Phone, _ server: Server) -> LearnSync {
    LearnSync(
      transport: server,
      env: LearnSyncEnvironment(
        available: { true }, userID: { "u" }, reminder: { LearnReminder() }, setReminder: { _ in }, marks: { ([], nil) }, setMarks: { _, _ in }, showResetError: {},
        focus: { phone.focus }, setFocus: { phone.focus.merge($0) { $1 } }, clearFocus: { phone.focus = [:] }, setCourse: { phone.course = $0 }),
      persists: false, progress: LearnProgressStore(persists: false), review: LearnReviewStore(persists: false), recite: ReciteProgressStore(persists: false))
  }

  @Test func twoPhonesShareOneAccount() async {
    let server = Server()
    let first = Phone(["memory.fatiha": "4", "memory.ihlas.done": "1"]), second = Phone()
    first.course = .recite  // eski sürümden kalan, hesapta olmayan seçim
    await sync(first, server).sync(.open)
    #expect(first.course == nil)
    await sync(second, server).sync(.open)
    #expect(second.focus["memory.fatiha"] == "4" && second.focus["memory.ihlas.done"] == "1")
    second.focus["memory.fatiha"] = "6"
    await sync(second, server).sync(.open)
    await sync(first, server).sync(.open)
    #expect(first.focus["memory.fatiha"] == "6")
    first.focus["course.tajweed"] = "1798833000"
    await sync(first, server).sync(.open)
    await sync(second, server).sync(.open)
    #expect(second.course == .tajweed)
  }

  @Test func resetClearsEveryPhone() async {
    let server = Server()
    let first = Phone(["memory.fatiha": "4"]), second = Phone(["memory.fatiha": "4"])
    #expect(await sync(first, server).resetProgress())
    #expect(first.focus.isEmpty && server.state.lessons.isEmpty)
    server.ignored = true
    second.course = .words
    await sync(second, server).sync(.open)
    #expect(second.focus.isEmpty && second.course == nil)
  }
}
