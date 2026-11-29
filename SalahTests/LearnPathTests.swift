import Foundation
import Testing

@testable import Salah

private func statusMap(_ passed: Set<String>, progress: Set<String> = []) -> (String) -> LearnLessonStatus {
  { passed.contains($0) ? .passed : progress.contains($0) ? .inProgress : .notStarted }
}

@MainActor
struct LearnPathTests {
  // MARK: Düğüm durumu

  @Test func nodeStatesFollowSequentialLock() {
    let order = ["a", "b", "c", "d"]
    let none = LearnPath.lessonStates(order: order, status: statusMap([]))
    #expect(none == ["a": .current, "b": .locked, "c": .locked, "d": .locked])
    let some = LearnPath.lessonStates(order: order, status: statusMap(["a"], progress: ["b"]))
    #expect(some == ["a": .done, "b": .current, "c": .locked, "d": .locked])
    let all = LearnPath.lessonStates(order: order, status: statusMap(Set(order)))
    #expect(all.values.allSatisfy { $0 == .done })
  }

  @Test func unlockedButNotCurrentIsOpen() {
    let states = LearnPath.lessonStates(order: ["a", "b", "c", "d"], status: statusMap(["a", "c"]))
    #expect(states == ["a": .done, "b": .current, "c": .done, "d": .open])
  }

  @Test func reciteStatesHaveNoLocks() {
    let states = LearnPath.reciteStates(targets: ["x", "y", "z"], done: ["x"])
    #expect(states == ["x": .done, "y": .current, "z": .open])
  }

  @Test func reviewNodeLockedUntilALessonIsDone() {
    let unit = LearnPathUnit(id: "u", section: .elifba, title: "U", lessonIDs: ["a", "b"], nodes: [])
    #expect(LearnPath.reviewState(unit, states: ["a": .current, "b": .locked]) == .locked)
    #expect(LearnPath.reviewState(unit, states: ["a": .done, "b": .current]) == .open)
    #expect(!LearnPath.unitDone(unit, states: ["a": .done, "b": .current]))
    #expect(LearnPath.unitDone(unit, states: ["a": .done, "b": .done]))
  }

  // MARK: Ünite gruplama

  @Test func unitsCoverEveryLessonOnceForEachSection() {
    for section in [LearnSection.elifba, .tajweed, .words] {
      let units = LearnPath.units(section)
      #expect(!units.isEmpty, "\(section) üniteleri boş")
      let lessons = units.flatMap(\.lessonIDs)
      let order = LearnProviders.shared.provider(for: section)?.lessonOrder ?? []
      #expect(lessons == order, "\(section) ders sırası ünitelerle aynı olmalı")
      let nodeIDs = units.flatMap(\.nodes).map(\.id)
      #expect(Set(nodeIDs).count == nodeIDs.count, "\(section) düğüm kimlikleri tekil olmalı")
      for unit in units {
        #expect(unit.hasReview && unit.nodes.last?.isReview == true)
        #expect(unit.nodes.count == unit.lessonIDs.count + 1)
      }
      print("YOL \(section.rawValue): ünite \(units.count), düğüm \(LearnPath.nodeCount(units)), ders \(lessons.count)")
    }
  }

  @Test func diyanetUnitsMatchChapters() {
    #expect(LearnPath.units(.elifba).count == LearnDiyanetPlan.chapters(.elifba).count)
    #expect(LearnPath.units(.tajweed).count == LearnDiyanetPlan.chapters(.tajweed).count)
  }

  @Test func wordUnitsGroupPrayerSurahsAndFiveFrequentLessons() {
    let units = LearnPath.units(.words)
    let frequent = units.filter { $0.id.hasPrefix("words:frequent") }
    #expect(!frequent.isEmpty)
    #expect(frequent.allSatisfy { $0.lessonIDs.count <= LearnPath.frequentUnitSize })
    #expect(frequent.dropLast().allSatisfy { $0.lessonIDs.count == LearnPath.frequentUnitSize })
    let prayer = units.filter { !$0.id.hasPrefix("words:frequent") }
    #expect(prayer.count == Set(prayer.map(\.id)).count)
  }

  @Test func reciteUnitHasPresetsAndPickNode() {
    let units = LearnPath.units(.recite)
    #expect(units.count == 1)
    #expect(units[0].nodes.count == 8)
    #expect(units[0].nodes.last?.kind == .pick)
    #expect(!units[0].hasReview)
    print("YOL recite: ünite 1, düğüm \(units[0].nodes.count)")
  }

  // MARK: Dinlet eşiği

  @Test func reciteCompletionThreshold() {
    var summary = ReciteAlign.Summary()
    summary.expectedCount = 5
    summary.correct = 3
    summary.close = 1
    #expect(ReciteProgressStore.isDone(ratio: ReciteProgressStore.ratio(summary)))
    summary.close = 0
    #expect(!ReciteProgressStore.isDone(ratio: ReciteProgressStore.ratio(summary)))
    #expect(ReciteProgressStore.ratio(ReciteAlign.Summary()) == 0)
  }

  @Test func reciteProgressKeepsBestAndPersistsOnlyWhenAsked() {
    let store = ReciteProgressStore(persists: false)
    let target = TopicRef(s: 1, a: 1)
    var low = ReciteAlign.Summary()
    low.expectedCount = 10
    low.correct = 5
    var high = low
    high.correct = 9
    store.record(target, summary: low)
    #expect(store.doneIDs.isEmpty)
    store.record(target, summary: high)
    #expect(store.doneIDs == [target.id])
    store.record(target, summary: low)
    #expect(store.doneIDs == [target.id])
  }

  // MARK: Ünite tekrarı

  @Test func unitReviewPicksDueCardsFirstThenOthers() {
    let unit = LearnPathUnit(id: "u", section: .elifba, title: "U", lessonIDs: [], nodes: [], cardPrefixes: ["eb:c1/"], cardIDs: ["w:1:1:1"])
    let today = Date()
    let past = LearnReview.day(today, plus: -2)
    let future = LearnReview.day(today, plus: 5)
    let deck = [
      LearnReview.Card(id: "eb:c1/l/0", due: future, added: past),
      LearnReview.Card(id: "eb:c1/l/1", due: past, added: past),
      LearnReview.Card(id: "eb:c2/l/0", due: past, added: past),
      LearnReview.Card(id: "w:1:1:1", due: LearnReview.day(today, plus: 1), added: past),
    ]
    let ids = LearnPath.reviewCardIDs(unit: unit, deck: deck, today: today)
    #expect(ids == ["eb:c1/l/1", "w:1:1:1", "eb:c1/l/0"])
    #expect(LearnPath.reviewCardIDs(unit: unit, deck: deck, today: today, limit: 1) == ["eb:c1/l/1"])
    #expect(LearnPath.reviewCardIDs(unit: unit, deck: [], today: today).isEmpty)
  }

  @Test func practiceLessonComesFromOpenLessons() {
    let unit = LearnPathUnit(id: "u", section: .elifba, title: "U", lessonIDs: ["a", "b", "c"], nodes: [])
    let states: [String: LearnNodeState] = ["a": .done, "b": .current, "c": .locked]
    #expect(LearnPath.practiceLessonID(unit: unit, states: states, pick: { _ in 0 }) == "a")
    #expect(LearnPath.practiceLessonID(unit: unit, states: states, pick: { $0 - 1 }) == "a")
    #expect(LearnPath.practiceLessonID(unit: unit, states: ["a": .current, "b": .locked, "c": .locked], pick: { _ in 0 }) == "a")
    #expect(LearnPath.practiceLessonID(unit: unit, states: ["a": .locked, "b": .locked, "c": .locked], pick: { _ in 0 }) == nil)
  }

  // MARK: Zikzak

  @Test func zigzagPositionsAndRTLMirror() {
    let amp = 104.0
    #expect(LearnPath.xOffset(index: 0, amplitude: amp, rtl: false) == 0)
    #expect(LearnPath.xOffset(index: 2, amplitude: amp, rtl: false) == amp)
    #expect(LearnPath.reciteSets.count == 7)
    let fatiha = LearnPath.reciteSets[0]
    #expect(fatiha.count == 7 && !LearnPath.reciteSetDone(fatiha, done: Set(fatiha.dropLast().map(\.id))) && LearnPath.reciteSetDone(fatiha, done: Set(fatiha.map(\.id))))
    #expect(LearnPath.xOffset(index: 6, amplitude: amp, rtl: false) == -amp)
    #expect(LearnPath.xOffset(index: 8, amplitude: amp, rtl: false) == 0)
    for i in 0..<16 {
      #expect(LearnPath.xOffset(index: i, amplitude: amp, rtl: true) == -LearnPath.xOffset(index: i, amplitude: amp, rtl: false))
      #expect(abs(LearnPath.xOffset(index: i, amplitude: amp, rtl: false)) <= amp)
    }
  }

  // MARK: Haftalık kutlama

  private var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }

  private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

  @Test func weeklyNeedsAllSevenDaysIncludingFreeze() {
    let sunday = date(2026, 11, 29)
    let days = LearnWeekly.days(of: sunday, calendar: cal)
    #expect(days.first == "2026-11-23" && days.last == "2026-11-29" && days.count == 7)
    #expect(!LearnWeekly.isComplete(completed: Set(days.dropLast()), frozen: [], today: sunday, calendar: cal))
    #expect(LearnWeekly.isComplete(completed: Set(days), frozen: [], today: sunday, calendar: cal))
    #expect(LearnWeekly.isComplete(completed: Set(days.filter { $0 != "2026-11-25" }), frozen: ["2026-11-25"], today: sunday, calendar: cal))
  }

  @Test func weeklyCelebratesOncePerWeek() {
    let sunday = date(2026, 11, 29)
    let done = Set(LearnWeekly.days(of: sunday, calendar: cal))
    #expect(LearnWeekly.shouldCelebrate(completed: done, frozen: [], today: sunday, lastCelebrated: nil, calendar: cal))
    let key = LearnWeekly.weekKey(sunday, calendar: cal)
    #expect(key == "2026-11-23")
    #expect(!LearnWeekly.shouldCelebrate(completed: done, frozen: [], today: sunday, lastCelebrated: key, calendar: cal))
    let nextWeek = date(2026, 12, 2)
    #expect(!LearnWeekly.shouldCelebrate(completed: done, frozen: [], today: nextWeek, lastCelebrated: key, calendar: cal))
  }
}
