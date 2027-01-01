import Foundation
import Testing
@testable import Salah

/// Okuma kursu (sözleşme: .orkestra/okuma-kursu.md). Paketteki veriyle; ağ yok.
@MainActor
struct LearnReadingTests {
  var lessons: [LearnWordsPlan.Lesson] { LearnWordsPlan.lessons }

  func infos(_ s: Int, _ a: Int) -> [LearnWordInfo] {
    LearnWordSource.words(s: s, a: a, data: LearnCatalog.quranWords, language: "tr") ?? []
  }

  /// Sağlayıcının yaptığı gibi, paketteki veriyle kurar.
  func build(_ index: Int, language: String, due: [String] = []) -> LearnLesson? {
    let lessons = lessons, plan = lessons[index]
    let recall = LearnToday.recall(index: index, lessons: lessons, due: due)
    let previous = Array(lessons[..<index].reversed().flatMap { $0.words.reversed() }.prefix(LearnWordsProvider.poolSize)).map(\.key)
    var words: [LearnWordKey: LearnWordInfo] = [:]
    for key in plan.words.map(\.key) + previous + recall.map(\.key) { words[key] = infos(key.s, key.a).first { $0.position == key.w } }
    let parts = LearnWordsPlan.readingParts(plan, in: lessons, data: LearnCatalog.words)
    var verses: [LearnWordsData.Ref: [LearnWordInfo]] = [:]
    for ref in parts.map(\.ref) + plan.words.map({ LearnWordsData.Ref(s: $0.s, a: $0.a, w: nil) }) { verses[ref] = infos(ref.s, ref.a) }
    return LearnWordsBuilder.lesson(
      plan, infos: words, previous: previous, recall: recall, verses: verses, parts: parts, language: language, surahName: { "S\($0)" })
  }

  func choices(_ lesson: LearnLesson) -> [LearnChoiceStep] {
    lesson.steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
  }

  /// Ekranda görünen bütün metinler (Arapça dahil).
  func texts(_ step: LearnStep) -> [String] {
    switch step {
    case .info(let i): [i.title, i.text, i.reading].compactMap { $0 }
    case .choice(let c): [c.prompt, c.tip].compactMap { $0 } + c.options.compactMap(\.text)
    case .verseWords(let v): [v.title] + v.words.compactMap(\.reading)
    case .spell(let s): s.syllables.compactMap(\.reading) + [s.word.reading].compactMap { $0 }
    case .match(let m): m.words.compactMap(\.reading)
    case .listenRepeat(let r): [r.prompt] + [r.verse?.translation].compactMap { $0 }
    default: []
    }
  }

  @Test func readingDataCoversPrayerAndFrequentWords() {
    #expect(LearnWordReading.all.count > 3000)
    for lesson in lessons {
      for word in lesson.words { #expect(LearnWordReading.all[LearnWordReading.key(word.key)] != nil, "\(word.key.cardID)") }
    }
  }

  @Test func everyPrayerWordIsReadInSomeLesson() throws {
    let data = try #require(LearnCatalog.words)
    for group in data.prayer {
      var read = Set<String>()
      for lesson in lessons {
        guard case .prayer(let g, _, _) = lesson.kind, g == group.id else { continue }
        let parts = LearnWordsPlan.readingParts(lesson, in: lessons, data: data)
        #expect(!parts.isEmpty, "\(lesson.id)")
        for part in parts {
          #expect(part.total == infos(part.s, part.a).count)
          #expect(!part.isPartial || part.total > LearnWordsPlan.longVerse)
          for w in part.from...part.to { read.insert("\(part.s):\(part.a):\(w)") }
        }
      }
      for ref in group.ayahs {
        for info in infos(ref.s, ref.a) { #expect(read.contains("\(ref.s):\(ref.a):\(info.position)"), "\(group.id) \(ref.a):\(info.position)") }
      }
    }
    // Fâtiha 3 yeni lemma içermese de okunur.
    #expect(lessons.prefix(3).flatMap { LearnWordsPlan.readingParts($0, in: lessons, data: data) }.contains { $0.a == 3 })
    // Âyetü'l-Kürsî parçaları boşluksuz ve çakışmasız.
    let kursi = lessons.filter { $0.id.contains("ayat_kursi") }.flatMap { LearnWordsPlan.readingParts($0, in: lessons, data: data) }
    #expect(kursi.first?.from == 1 && kursi.last?.to == 50 && zip(kursi, kursi.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
  }

  @Test func lessonIDsAreUnchanged() {
    #expect(lessons.count == 50)
    #expect(lessons.prefix(4).map(\.id) == ["w_prayer_fatiha_1", "w_prayer_fatiha_2", "w_prayer_fatiha_3", "w_prayer_s112_1"])
    #expect(lessons.filter { $0.id.hasPrefix("w_freq_") }.map(\.id) == (1...23).map { "w_freq_\($0)" })
  }

  @Test(arguments: ["tr", "en", "ar"])
  func everyLessonBuildsWithoutMeaning(_ language: String) throws {
    let meanings = Set(["tr", "en"].flatMap { code in
      lessons.flatMap { $0.words }.compactMap { word in
        LearnWordSource.words(s: word.s, a: word.a, data: LearnCatalog.quranWords, language: code)?.first { $0.position == word.w }?.meaning
      }
    })
    // Okunuş ve hece yazıları kısa bir anlamla ("bu", "ki") aynı olabilir.
    let readings = Set(LearnWordReading.all.values.flatMap { $0.r + ($0.h ?? []).flatMap { $0.dropFirst() } })
    for index in lessons.indices {
      let lesson = try #require(build(index, language: language), "\(lessons[index].id)")
      #expect(lesson.id == lessons[index].id && !lesson.steps.isEmpty && lesson.steps.allSatisfy(\.isPlayable), "\(lesson.id)")
      #expect(Set(lesson.steps.map(\.id)).count == lesson.steps.count, "\(lesson.id)")
      #expect(lesson.steps.allSatisfy { lesson.stages[$0.id] != nil })
      let questions = choices(lesson)
      // Arapça arayüzde soru yalnız dinle-seç: sesi olmayan kelime sorulamaz.
      let askable = lessons[index].words.filter { word in
        language != "ar" || infos(word.s, word.a).first { $0.position == word.w }?.audio != nil
      }
      #expect(questions.filter(\.scored).count == askable.count, "\(lesson.id)")
      for q in questions {
        #expect(q.options.count == 4 && Set(q.options.map(LearnChoices.key)).count == 4, "\(q.id)")
        // Cevaptan önce ses yok (okunuş sorusu).
        if q.audio == nil { #expect(!q.autoplay && q.options.allSatisfy(\.latin)) }
      }
      for step in lesson.steps {
        for text in texts(step) where !readings.contains(text) { #expect(!meanings.contains(text), "\(step.id) [\(text)]") }
        if case .info(let i) = step { #expect(i.verse == nil) }
        if case .listenRepeat(let r) = step { #expect(r.verse?.translation == nil) }
      }
      if language == "ar" {
        for step in lesson.steps {
          switch step {
          case .choice(let c): #expect(c.audio != nil && c.tip == nil && c.options.allSatisfy { $0.text == nil }, "\(c.id)")
          case .verseWords(let v): #expect(v.words.allSatisfy { $0.reading == nil })
          case .spell(let s): #expect(s.word.reading == nil && s.syllables.allSatisfy { $0.reading == nil })
          case .match(let m): #expect(m.words.allSatisfy { $0.reading == nil && $0.audio != nil })
          case .info(let i): #expect(i.reading == nil)
          default: break
          }
        }
      }
    }
  }

  @Test func stepsFollowStagesAndRules() throws {
    for index in lessons.indices {
      let lesson = try #require(build(index, language: "tr"))
      let isPrayer = lesson.coverageGroup != nil
      let order = lesson.steps.compactMap { lesson.stages[$0.id] }.map { LearnStage.allCases.firstIndex(of: $0)! }
      #expect(order == order.sorted(), "\(lesson.id)")
      #expect(lesson.steps.contains { lesson.stages[$0.id] == .recall } == (index > 0))
      var spells = 0, reads = 0
      for step in lesson.steps {
        switch step {
        case .spell(let s):
          spells += 1
          #expect(!s.syllables.isEmpty)
        case .match(let m):
          #expect(m.words.count == 4 && Set(m.words.map(\.arabic)).count == 4 && Set(m.words.compactMap(\.reading)).count == 4, "\(m.id)")
          #expect(m.order.sorted() == [0, 1, 2, 3])
        case .order(let o):
          #expect(isPrayer && (3...7).contains(o.words.count) && o.bank.sorted() == Array(o.words.indices))
          #expect(o.bank.map { o.words[$0] } != o.words)
        case .verseWords: #expect(isPrayer)
        case .listenRepeat: reads += 1
        default: break
        }
      }
      #expect(spells <= (isPrayer ? 3 : 4) && reads <= (isPrayer ? 3 : 1), "\(lesson.id)")
    }
    // Uzun ayetin parçasında kâri sesi ve karşılaştırma yok.
    let kursi = try #require(build(lessons.firstIndex { $0.id == "w_prayer_ayat_kursi_2" }!, language: "tr"))
    let part = try #require(kursi.steps.compactMap { step -> LearnListenRepeatStep? in if case .listenRepeat(let r) = step { r } else { nil } }.first)
    #expect(!part.canCheck && !part.wordAudios.isEmpty && part.verse?.showsAudio == false)
  }

  @Test func orderAcceptsSameWordsInterchangeably() {
    let step = LearnOrderStep(id: "o", ref: TopicRef(s: 1, a: 1), words: ["a", "b", "a"], bank: [2, 1, 0])
    #expect(step.accepts(0, at: 0) && step.accepts(2, at: 0) && !step.accepts(1, at: 0) && step.accepts(1, at: 1) && !step.accepts(0, at: 3))
  }

  @Test func recallTakesDueCardsFirst() {
    #expect(LearnToday.recall(index: 0, lessons: lessons, due: ["w:114:1:1"]).isEmpty)
    let due = LearnToday.recall(index: 1, lessons: lessons, due: ["tj:a:1:1", "w:114:1:1", "w:113:1:1"])
    #expect(due.count == 4 && due.map(\.due) == [true, true, false, false])
    #expect(due[0].key == LearnWordKey(s: 114, a: 1, w: 1) && due[2].key == lessons[0].words[0].key)
    // Bu dersin kelimesi hatırlanmaz.
    #expect(!LearnToday.recall(index: 1, lessons: lessons, due: [lessons[1].words[0].key.cardID]).contains { $0.key == lessons[1].words[0].key })
  }

  @Test func recallIsNotScoredAndNotRequeued() throws {
    let card = lessons[0].words[0].key.cardID
    let lesson = try #require(build(1, language: "tr", due: [card]))
    let session = LearnLessonSession(lesson: lesson)
    let count = session.queue.count
    guard case .choice(let first)? = session.current else { Issue.record("ilk adım soru değil"); return }
    #expect(!first.scored && first.reviewCardID == card && !session.canContinue)
    session.answer((first.correct + 1) % 4)
    #expect(session.queue.count == count && session.correct == 0 && session.firstTry.isEmpty)
    #expect(session.total == lessons[1].words.count)
    #expect(session.stageProgress.map(\.stage) == [.recall, .learn, .read])
  }

  @Test func dueCardIsRatedOnlyOnce() {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    let store = LearnReviewStore(persists: false, now: { now })
    store.add(["w:1:1:1"], limit: 10)
    store.rateIfDue("w:1:1:1", .remembered)
    store.rateIfDue("w:1:1:1", .forgot)
    #expect(store.cards.first?.reviews == 1 && store.cards.first?.box == 1)
    now = now.addingTimeInterval(3 * 86_400)
    store.rateIfDue("w:1:1:1", .forgot)
    #expect(store.cards.first?.reviews == 2 && store.cards.first?.box == 0)
  }

  @Test func activitiesNeedCompletion() {
    let step = LearnOrderStep(id: "o", ref: TopicRef(s: 1, a: 1), words: ["a", "b"], bank: [1, 0])
    let session = LearnLessonSession(lesson: LearnLesson(id: "l", section: .words, title: "t", steps: [.order(step)]))
    #expect(!session.canContinue && session.total == 0 && session.stageProgress.isEmpty)
    session.completeStep()
    #expect(session.canContinue)
  }

  @Test func todayCardFollowsCurrentCourse() {
    let all = LearnSection.allCases
    #expect(LearnToday.showsToday(preferred: nil, recommended: nil, available: all))
    #expect(LearnToday.showsToday(preferred: .words, recommended: .elifba, available: all))
    #expect(!LearnToday.showsToday(preferred: nil, recommended: .elifba, available: all))
    #expect(!LearnToday.showsToday(preferred: .tajweed, recommended: nil, available: all))
    #expect(!LearnToday.showsToday(preferred: .words, recommended: nil, available: [.elifba]))
  }
}
