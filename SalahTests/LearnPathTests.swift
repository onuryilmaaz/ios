import Foundation
import Testing

@testable import Salah

@MainActor
struct LearnPathTests {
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
      print("YOL \(section.rawValue): ünite \(units.count), ders \(lessons.count)")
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

  @Test func reciteSetsNeedEveryVerse() {
    #expect(LearnPath.reciteSets.count == 7)
    let fatiha = LearnPath.reciteSets[0]
    #expect(fatiha.count == 7 && !LearnPath.reciteSetDone(fatiha, done: Set(fatiha.dropLast().map(\.id))) && LearnPath.reciteSetDone(fatiha, done: Set(fatiha.map(\.id))))
  }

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
}
