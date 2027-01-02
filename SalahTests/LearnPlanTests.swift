import Foundation
import Testing

@testable import Salah

@MainActor
struct LearnPlanTests {
  private let data = LearnPlanData.bundled

  private var units: [LearnPathUnit] {
    [LearnSection.elifba, .tajweed, .words].flatMap { LearnPath.units($0, catalog: LearnCatalogStore.loadBundled()) }
  }
  private var plan: LearnPlan { LearnPlan.resolve(data, units: units) }

  private func keys(_ stages: [LearnPlanStage]) -> Set<String> { Set(stages.flatMap(\.lessons).map(\.id)) }

  private func unit(_ id: String, _ section: LearnSection, _ lessons: [String]) -> LearnPathUnit {
    LearnPathUnit(
      id: id, section: section, title: id, lessonIDs: lessons,
      nodes: lessons.map { LearnPathNode(id: "\(section.rawValue):\($0)", kind: .lesson($0), title: $0, icon: .word) })
  }

  // MARK: Çözüm

  @Test func everyCatalogLessonAppearsExactlyOnce() {
    let plan = plan
    #expect(plan.stages.map(\.id) == ["letters", "vowels", "joining", "surahs", "tajweed", "fluent"])
    #expect(plan.stages.map(\.number) == [1, 2, 3, 4, 5, 6])
    let placed = (plan.stages.flatMap(\.lessons) + plan.about.flatMap(\.lessons)).map(\.id)
    let catalog = units.flatMap { unit in unit.lessonIDs.map { "\(unit.section.rawValue):\($0)" } }
    #expect(placed.count == Set(placed).count)
    #expect(Set(placed) == Set(catalog) && placed.count == catalog.count)
    #expect(plan.about.map(\.id) == ["elifba:on-soz", "elifba:giris", "elifba:son-soz"])
    #expect(plan.stage("surahs")?.units.first?.recite == TopicRef(s: 1, a: 1, to: 7))
  }

  @Test func unknownUnitsAndLessonsGoToCatchAllStage() {
    var list = units
    list.append(unit("elifba:yeni", .elifba, ["yeni/a"]))
    list.append(unit("tajweed:yeni", .tajweed, ["yeni/b"]))
    list.append(unit("words:s999", .words, ["w_prayer_s999_1"]))
    list.append(unit("words:frequent9", .words, ["w_freq_99"]))
    // Planda ders ders yazılmış ünitenin yeni dersi.
    let kesra = list.firstIndex { $0.id == "elifba:kesra" }!
    list[kesra] = unit("elifba:kesra", .elifba, ["kesra/kesra", "kesra/uygulama", "kesra/yeni"])
    let plan = LearnPlan.resolve(data, units: list)
    func last(_ stage: String) -> String? { plan.stage(stage)?.units.last?.id }
    #expect(plan.stage("joining")!.lessons.map(\.id).contains("elifba:yeni/a"))
    #expect(plan.stage("joining")!.lessons.map(\.id).contains("elifba:kesra/yeni"))
    #expect(!plan.stage("vowels")!.lessons.map(\.id).contains("elifba:kesra/yeni"))
    #expect(last("tajweed") == "tajweed:yeni" && last("surahs") == "words:s999" && last("fluent") == "words:frequent9")
    // Katalogda olmayan ünite atlanır.
    let without = LearnPlan.resolve(data, units: units.filter { $0.id != "words:fatiha" })
    #expect(without.stage("surahs")?.units.first?.id == "words:s112")
  }

  @Test func closedSectionRemovesGroupsButKeepsNumbers() {
    let plan = LearnPlan.resolve(data, units: units) { $0 != .words }
    #expect(plan.stages.map(\.id) == ["letters", "vowels", "joining", "tajweed", "fluent"])
    #expect(plan.stages.map(\.number) == [1, 2, 3, 5, 6])
    #expect(plan.stage("fluent")!.lessons.allSatisfy { $0.section == .tajweed })
    #expect(plan.current(start: "surahs", passed: [])?.id == "tajweed")
    #expect(plan.number(of: "surahs") == 4)
  }

  // MARK: Geçerli aşama

  @Test func currentStageStartsAtStartAndSkipsFinished() {
    let plan = plan
    func state(_ start: String, _ passed: Set<String>) -> LearnPlanState { .init(plan: plan, start: start, passed: passed) }
    let fresh = state("surahs", [])
    #expect(fresh.current?.id == "surahs")
    #expect(fresh.nextLesson?.id == "words:w_prayer_fatiha_1")
    #expect(fresh.nextUnit?.id == "words:fatiha")
    #expect(fresh.known.map(\.id) == ["letters", "vowels", "joining"])
    #expect(fresh.later.map(\.id) == ["tajweed", "fluent"])
    let advanced = state("surahs", keys([plan.stage("surahs")!, plan.stage("tajweed")!]))
    #expect(advanced.current?.id == "fluent" && advanced.later.isEmpty)
    #expect(advanced.finishedIDs == ["surahs", "tajweed"])
    // Başlangıçtan önceki bitmemiş aşama geçerli olmaz.
    let done = state("fluent", keys([plan.stage("fluent")!]))
    #expect(done.current == nil && done.nextLesson == nil && done.later.isEmpty)
    #expect(done.known.map(\.id) == plan.stages.map(\.id))
    // Bilinmeyen başlangıç ilk aşama sayılır.
    #expect(state("?", []).current?.id == "letters")
  }

  // MARK: Yerleştirme

  @Test func everyAnswerCombinationGivesAStage() {
    let p = data.placement
    func start(_ level: LearnLevel, _ tajweed: LearnLevel? = nil) -> String { LearnPlan.startStage(level: level, tajweed: tajweed, placement: p) }
    for tajweed in [nil, LearnLevel.none, .some, .fluent] {
      #expect(start(.none, tajweed) == "letters")
      #expect(start(.some, tajweed) == "vowels")
    }
    #expect(start(.fluent, LearnLevel.none) == "surahs")
    #expect(start(.fluent, .some) == "tajweed")
    #expect(start(.fluent, .fluent) == "fluent")
    #expect(LearnPlan.checkKind("letters", placement: p) == nil)
    #expect(LearnPlan.checkKind("vowels", placement: p) == .letters)
    #expect(LearnPlan.checkKind("surahs", placement: p) == .words)
    #expect(LearnPlan.checkKind("tajweed", placement: p) == .words)
    #expect(LearnPlan.checkKind("fluent", placement: p) == .rules)
    #expect(!LearnPlan.passesCheck(correct: 3, placement: p) && LearnPlan.passesCheck(correct: 4, placement: p))
    #expect(LearnPlan.previous(of: "tajweed", order: plan.order) == "surahs")
    #expect(p.letters.count == 5 && p.words.count == 5 && p.rules.count == 5)
    #expect(p.rules.allSatisfy { $0.ar.count == 3 && $0.options.indices.contains($0.answer) })
  }

  @Test func optionTextFollowsLanguage() {
    let letter = data.placement.letters[0].options[0]
    #expect(letter.text(language: "tr") == "Be")
    #expect(letter.text(language: "ar") == "باء")
    #expect(letter.text(language: "ur") == "بے")
    #expect(letter.text(language: "de") == "Ba")
    let word = data.placement.words[0].options[0]
    #expect(word.text(language: "ur") == word.latin && word.text(language: "tr") == word.tr)
  }

  @Test func ruleOptionsHaveNames() throws {
    let tajweed = try #require(LearnCatalog.tajweed)
    for id in Set(data.placement.rules.flatMap(\.options)) { #expect(tajweed.rules[id]?.name != nil, "\(id)") }
  }

  // MARK: Geçiş

  @Test func migrationUsesLatestPassedLessonThenLevel() {
    let plan = plan
    #expect(plan.migratedStart(lessons: [:], level: LearnLevel.none) == "letters")
    #expect(plan.migratedStart(lessons: [:], level: .some) == "vowels")
    #expect(plan.migratedStart(lessons: [:], level: .fluent) == "surahs")
    #expect(plan.migratedStart(lessons: [:], level: nil) == "letters")
    func record(_ day: String, _ status: LearnLessonStatus = .passed) -> LearnLessonRecord { .init(status: status, bestScore: 1, lastDate: day) }
    let lesson = { (id: String) in plan.stage(id)!.lessons[0].id }
    var lessons = [lesson("tajweed"): record("2026-12-01"), lesson("vowels"): record("2026-12-05"), lesson("fluent"): record("2026-12-09", .inProgress)]
    #expect(plan.migratedStart(lessons: lessons, level: .fluent) == "vowels")
    lessons[lesson("surahs")] = record("2026-12-05")
    #expect(plan.migratedStart(lessons: lessons, level: nil) == "surahs")
  }

  // MARK: Derin bağlantı

  @Test func deepLinksFollowCurrentStage() {
    let plan = plan
    #expect(plan.routes(for: .elifba, current: plan.stage("joining")).isEmpty)
    #expect(plan.routes(for: .elifba, current: plan.stage("surahs")) == [.stage("letters")])
    #expect(plan.routes(for: .elifba, current: nil) == [.stage("letters")])
    #expect(plan.routes(for: .tajweed, current: nil) == [.stage("tajweed")])
    #expect(plan.routes(for: .words, current: nil) == [.stage("surahs")])
    #expect(plan.routes(for: .recite, current: nil) == [.section(.recite)])
  }

  // MARK: Sure metni

  @Test func heroStatesAndWindow() {
    #expect(LearnPlan.heroStates(lemmas: ["a", "b", "c", nil], passed: ["a"], next: ["a", "b"]) == [.read, .next, .rest, .rest])
    var states = Array(repeating: LearnPlan.HeroWord.read, count: 60)
    states[40] = .next
    let window = LearnPlan.heroWindow(states, limit: 20)
    #expect(window.count == 20 && window.contains(40))
    #expect(LearnPlan.heroWindow(Array(states.prefix(5)), limit: 20) == 0..<5)
  }

  // MARK: Kayıt ve eşitleme

  @Test func newestPlanChoiceWinsInSync() {
    let old = ["plan.vowels": "1798833000"], new = ["plan.surahs": "1798833001"]
    let lessons = LearnFocusSync.merge(new, into: LearnFocusSync.merge(old, into: [:], today: "2027-01-02"), today: "2027-01-02")
    #expect(lessons["focus:plan.surahs"] != nil)
    let restored = LearnFocusSync.updates(lessons, local: old)
    #expect(restored == new)
    #expect(LearnFocusSync.latestPlan(old.merging(restored) { $1 }) == "surahs")
    // Aynı aşama yeniden seçilince yine en yenisi olur.
    let again = LearnFocusSync.merge(["plan.vowels": "1798833002"], into: lessons, today: "2027-01-03")
    #expect(LearnFocusSync.latestPlan(LearnFocusSync.updates(again, local: [:])) == "vowels")
    // Plan kaydı mezhep ve kurs çıkarımına karışmaz.
    let onlyPlan = LearnFocusSync.updates(lessons, local: [:])
    #expect(onlyPlan["school"] == nil && onlyPlan["memory.last"] == nil)
    #expect(LearnFocusSync.latestCourse(onlyPlan) == nil)
    let state = LearnSyncMapper.state(
      lessons: lessons, settings: LearnSettings(), reminder: LearnReminder(), activity: LearnActivityLog(), cards: [], recite: [:],
      unitsCelebrated: ["stage:letters"], weekCelebrated: nil)
    #expect(LearnSyncMapper.problems(state).isEmpty)
  }

  @Test func guestChoiceMovesToAccountOnlyIfNewer() {
    #expect(LearnPlanStore.guest("surahs|1798833000")?.stage == "surahs")
    #expect(LearnPlanStore.guest(nil) == nil && LearnPlanStore.guest("surahs") == nil)
    #expect(LearnPlanStore.adoption(guest: "surahs|100", local: [:]) == ["plan.surahs": "100"])
    #expect(LearnPlanStore.adoption(guest: "surahs|100", local: ["plan.surahs": "200"]).isEmpty)
    let local = ["plan.fluent": "200"]
    let merged = local.merging(LearnPlanStore.adoption(guest: "surahs|100", local: local)) { $1 }
    #expect(LearnFocusSync.latestPlan(merged) == "fluent")
  }

  // MARK: Geçme ölçütü

  @Test func finishingBelowEightyPercentStillCounts() {
    let plan = plan
    let store = LearnProgressStore(persists: false)
    let lessons = plan.stage("letters")!.lessons
    for lesson in lessons { store.complete(lesson.section, lesson.lessonID, result: .init(correct: 1, total: 5, duration: 10)) }
    let passed = Set(store.lessons.filter { $0.value.status == .passed }.keys)
    #expect(plan.stage("letters")!.isFinished(passed))
    #expect(plan.current(start: "letters", passed: passed)?.id == "vowels")
  }

  @Test func unitTitlesAreCleanInEveryLanguage() {
    for language in AppLanguage.allCases {
      let list = LearnPlan.resolve(data, units: units, language: language.rawValue).stages.flatMap(\.units).filter { $0.section != .words }
      for unit in list {
        for title in [unit.title] + unit.lessons.map(\.title) { #expect(title.first?.isNumber == false, "\(language): \(title)") }
      }
      #expect(Set(list.map(\.title)).count == list.count)
    }
  }
}
