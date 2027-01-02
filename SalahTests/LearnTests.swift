import Foundation
import Testing
@testable import Salah

@MainActor
struct LearnTests {
  var cal: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone.current
    return c
  }
  /// 2026-11-23 Pazartesi.
  func day(_ d: Int, _ h: Int = 12, _ m: Int = 0, _ s: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m, second: s))!
  }
  func key(_ d: Int) -> String { String(format: "2026-11-%02d", d) }
  func streak(_ done: [Int], today: Int) -> LearnStreak.Result {
    LearnStreak.evaluate(completed: Set(done.map(key)), today: day(today), calendar: cal)
  }

  // MARK: Tekrar

  @Test func reviewIntervalsMatchHifz() {
    #expect(LearnReview.intervals == HifzPlan.intervals)
    let today = day(23)
    var c = LearnReview.Card(id: "tj:ghunnah:112:3", due: LearnReview.day(today), added: LearnReview.day(today))
    var hifz = HifzPlan.Card(surah: 1, verse: 1, globalId: 1, due: HifzPlan.day(today))
    for rating in [LearnReview.Rating.remembered, .remembered, .hard, .remembered, .forgot, .remembered] {
      c = LearnReview.rate(c, rating, today: today)
      let h: HifzPlan.Rating = rating == .remembered ? .remembered : rating == .hard ? .hard : .forgot
      hifz = HifzPlan.rate(hifz, h, today: today)
      #expect(c.box == hifz.box && c.due == hifz.due && c.lapses == hifz.lapses)
    }
  }

  @Test func dailyNewCardLimitAndDue() {
    let today = day(23)
    let ids = (0..<15).map { "eb:c\($0)" }
    let first = LearnReview.add([], ids: ids, today: today, limit: 10)
    #expect(first.count == 10)
    // Aynı gün ikinci ekleme sınırı aşmaz, yinelenenleri atlar.
    #expect(LearnReview.add(first, ids: ids, today: today, limit: 10).count == 10)
    // Ertesi gün kalanlar eklenir.
    #expect(LearnReview.add(first, ids: ids, today: day(24), limit: 10).count == 15)
    #expect(LearnReview.due(first, today: today).count == 10)
    #expect(LearnReview.due(first, today: day(22)).isEmpty)
  }

  // MARK: Ders

  func lesson(questions n: Int) -> LearnLesson {
    var steps: [LearnStep] = [.info(.init(id: "i", title: "t", text: "x", arabic: nil, audio: nil))]
    for i in 0..<n {
      steps.append(.choice(.init(id: "q\(i)", prompt: "p", arabic: nil, audio: nil, options: [.init(text: "a", arabic: nil), .init(text: "b", arabic: nil)], correct: 0)))
    }
    steps.append(.recite(.init(id: "r", prompt: "p", surah: 1, ayah: 1)))
    return LearnLesson(id: "l", section: .tajweed, title: "T", steps: steps)
  }

  @Test func passAtEightyPercentAndWrongIsRequeuedOnce() {
    let s = LearnLessonSession(lesson: lesson(questions: 5))
    #expect(s.queue.count == 6)  // recite atlanır
    s.advance()
    for i in 0..<5 {
      #expect(!s.canContinue)
      s.answer(i == 2 ? 1 : 0)
      #expect(s.canContinue)
      s.advance()
    }
    // Yanlış soru sona bir kez eklendi, doğru yapılması ilk deneme sonucunu değiştirmez.
    #expect(s.queue.count == 7 && !s.isFinished)
    s.answer(0)
    s.advance()
    #expect(s.isFinished)
    #expect(s.result.correct == 4 && s.result.total == 5 && s.result.passed)
  }

  @Test func failsBelowEightyAndWrongTwiceIsNotRequeuedAgain() {
    let s = LearnLessonSession(lesson: lesson(questions: 5))
    s.advance()
    for i in 0..<5 {
      s.answer(i < 2 ? 1 : 0)
      s.advance()
    }
    #expect(s.queue.count == 8)
    s.answer(1); s.advance()
    s.answer(1); s.advance()
    #expect(s.isFinished && s.queue.count == 8)
    #expect(s.result.correct == 3 && !s.result.passed)
    #expect(LearnLessonRules.passed(correct: 0, total: 0))
  }

  @Test func finishingALessonPassesIt() {
    let store = LearnProgressStore(persists: false, now: { day(23) })
    let order = ["a", "b", "c"]
    #expect(store.isUnlocked(.tajweed, "a", order: order))
    #expect(!store.isUnlocked(.tajweed, "b", order: order))
    store.complete(.tajweed, "a", result: .init(correct: 3, total: 5, duration: 10))
    // %80 şartı yok: dersi bitirmek geçmektir, en iyi puan saklanır.
    #expect(store.status(.tajweed, "a") == .passed && store.record(.tajweed, "a").bestScore == 0.6)
    store.complete(.tajweed, "a", result: .init(correct: 4, total: 5, duration: 10))
    #expect(store.status(.tajweed, "a") == .passed && store.record(.tajweed, "a").bestScore == 0.8)
    #expect(store.isUnlocked(.tajweed, "b", order: order) && !store.isUnlocked(.tajweed, "c", order: order))
    // Geçilen ders düşük skorla geri alınmaz.
    store.complete(.tajweed, "a", result: .init(correct: 1, total: 5, duration: 10))
    #expect(store.status(.tajweed, "a") == .passed)
    #expect(store.passedCount(.tajweed) == 1 && store.passedCount(.words) == 0)
  }

  // MARK: Seri

  @Test func oneMissedDayIsFrozen() {
    let r = streak([23, 25], today: 25)
    #expect(r.count == 2 && r.frozen == [key(24)] && !r.freezeAvailable)
  }

  @Test func twoMissedDaysBreakStreak() {
    #expect(streak([23, 26], today: 26).count == 1)
    #expect(streak([23, 24, 27], today: 27).count == 1)
  }

  @Test func secondMissInSameWeekBreaks() {
    // 24 dondurulur, 26 aynı hafta olduğu için seriyi bozar.
    let r = streak([23, 25, 27], today: 27)
    #expect(r.count == 1)
  }

  @Test func freezeRenewsEachWeek() {
    // Hafta A (16-22): 22 Pazar kaçırıldı; hafta B: 25 kaçırıldı. İkisi de dondurulur.
    let r = streak([20, 21, 23, 24, 26], today: 26)
    #expect(r.count == 5 && r.frozen == [key(22), key(25)])
    #expect(!r.freezeAvailable)
  }

  @Test func todayNotYetDoneKeepsStreak() {
    let r = streak([24, 25], today: 26)
    #expect(r.count == 2 && !r.completedToday && r.freezeAvailable)
    // Dün kaçırıldı, bugün henüz bitmedi: dondurma geçici uygulanır.
    let y = streak([24], today: 26)
    #expect(y.count == 1 && y.frozen == [key(25)])
    // Bugün de kaçırılırsa ertesi gün seri biter.
    #expect(streak([24], today: 27).count == 0)
    #expect(streak([], today: 26).count == 0)
  }

  // MARK: Aktif süre

  @Test func activeTimeStopsAfterIdleLimit() {
    let from = day(23, 10), last = day(23, 10, 0, 10)
    #expect(LearnActiveTime.counted(from: from, to: day(23, 10, 0, 30), lastInteraction: last) == 30)
    #expect(LearnActiveTime.counted(from: from, to: day(23, 10, 5), lastInteraction: last) == 70)
    #expect(LearnActiveTime.counted(from: day(23, 10, 3), to: day(23, 10, 5), lastInteraction: last) == 0)
  }

  @Test func activeTimeSplitsAtMidnight() {
    let from = day(23, 23, 59, 30), touch = day(24, 0, 0, 30)
    let parts = LearnActiveTime.segments(from: from, to: day(24, 0, 1), lastInteraction: touch, calendar: cal)
    #expect(parts.map(\.day) == [key(23), key(24)] && parts.map(\.seconds) == [30, 60])
  }

  @Test func clockAccumulatesAndCompletesDay() {
    var current = day(23, 10)
    let store = LearnProgressStore(persists: false, now: { current })
    store.updateSettings { $0.goalMinutes = 5 }
    let clock = LearnActiveClock(store: store, now: { current })
    clock.start()
    for _ in 0..<30 { current = current.addingTimeInterval(10); clock.touch(); clock.tick() }
    #expect(store.todayMinutes == 5 && store.completedToday && store.justCompletedToday)
    // Etkileşim yok: 60 sn sonra sayaç durur.
    for _ in 0..<30 { current = current.addingTimeInterval(10); clock.tick() }
    #expect(store.todayMinutes == 6)
    clock.stop()
    #expect(store.streak.count == 1)
    // Gün sınırı: ertesi günün saniyesi bugüne yazılmaz.
    #expect(store.activity.seconds[key(23)] ?? 0 > 300)
  }

  @Test func resetClearsEverything() {
    let store = LearnProgressStore(persists: false, now: { day(23) })
    store.finishOnboarding(level: .fluent, goalMinutes: 15)
    store.complete(.words, "x", result: .init(correct: 1, total: 1, duration: 1))
    store.resetAll()
    #expect(!store.settings.onboarded && store.lessons.isEmpty && store.settings.goalMinutes == 10)
    #expect(LearnLevel.fluent.startSection == .tajweed && LearnLevel.none.startSection == .elifba)
  }

  // MARK: Veri

  @Test func dataFilesDecode() {
    #expect(LearnCatalog.diyanet?.parts.count == 4)
    #expect(LearnCatalog.tajweed?.lessons.count == 12 && LearnCatalog.tajweed?.rules.count == 20)
    #expect(LearnCatalog.words?.prayer.count == 13 && LearnCatalog.words?.frequent.count == 300)
    #expect(LearnCatalog.attributions.count == 6 && LearnCatalog.attributions.allSatisfy { !$0.link.isEmpty })
    #expect(LearnCatalog.lessonCount(.words) == 50 && LearnCatalog.lessonCount(.recite) == 0)
  }

  @Test func decoderToleratesUnknownFields() {
    let json = #"{"parts":[{"key":"p","chapters":[{"key":"c","new":true,"lessons":[{"key":"l","groups":[{"rows":[{"tiles":[{"ar":"ب","future":[1]}]}]}]}]}]}],"zzz":1}"#
    let data = LearnCatalog.decode(DiyanetData.self, from: Data(json.utf8))
    #expect(data?.parts.first?.chapters.first?.lessons.first?.groups?.first?.rows?.first?.tiles.first?.ar == "ب")
  }

  #if DEBUG
  @Test func demoLessonHasThreeInfoAndFiveChoices() throws {
    let lesson = try #require(LearnDemo.lesson(language: "tr"))
    let infos = lesson.steps.filter { if case .info = $0 { true } else { false } }.count
    let choices = lesson.steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
    #expect(infos == 3 && choices.count == 5 && choices.allSatisfy(\.isValid) && !lesson.recordsProgress)
  }
  #endif

  // MARK: Bildirim ve bağlantı

  @Test func reminderSkipsTodayWhenDone() {
    var p = NotificationFixtures.enabled
    p.learn = LearnReminder(enabled: true, hour: 20, minute: 30)
    let now = NotificationFixtures.date(19, 5)
    let cal = NotificationFixtures.calendar
    let open = NotificationPlan.build(days: NotificationFixtures.days, preferences: p, now: now, calendar: cal, learnDoneToday: false).filter { $0.kind == .learn }
    #expect(open.count == NotificationPlan.learnDays && open.first?.date == NotificationFixtures.date(19, 20, 30))
    let done = NotificationPlan.build(days: NotificationFixtures.days, preferences: p, now: now, calendar: cal, learnDoneToday: true).filter { $0.kind == .learn }
    #expect(done.count == NotificationPlan.learnDays - 1 && done.first?.date == NotificationFixtures.date(20, 20, 30))
    #expect(!NotificationPlan.build(days: NotificationFixtures.days, preferences: p, now: now, calendar: cal).contains { $0.kind == .learn })
    p.learn.enabled = false
    #expect(!NotificationPlan.build(days: NotificationFixtures.days, preferences: p, now: now, calendar: cal, learnDoneToday: false).contains { $0.kind == .learn })
  }

  @Test func reminderPersists() {
    let json = #"{"enabled":true,"hour":7,"minute":15}"#
    let p = NotificationPreferences.read(get: { $0 == LearnReminder.key ? json : nil })
    #expect(p.learn == LearnReminder(enabled: true, hour: 7, minute: 15))
    #expect(NotificationPreferences.read(get: { _ in nil }).learn == LearnReminder())
  }

  @Test func deepLinks() {
    #expect(AppLinks.target(for: URL(string: "salah://ogren")!) == .learn(nil))
    #expect(AppLinks.target(for: URL(string: "salah://ogren/tecvid")!) == .learn(.tajweed))
    #expect(AppLinks.target(for: URL(string: "salah://ogren/dinlet")!) == .learn(.recite))
    #expect(AppLinks.target(for: URL(string: "salah://ogren/baska")!) == .learn(nil))
  }
}
