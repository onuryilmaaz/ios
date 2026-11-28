import Foundation
import Testing
@testable import Salah

/// Kur'an Öğren Faz 2: Tecvid ve Kelimeler (ders listesi, çeldirici, tapInVerse, adım üretimi). Ağ yok.
@MainActor
struct LearnPhase2Tests {
  // MARK: Kelimeler ders listesi

  @Test func wordsLessonCountIsFixed() {
    let lessons = LearnWordsPlan.lessons
    // 13 namaz grubu (8'erli yeni lemma dersleri) = 27, sık kelimeler (namazdakiler atlanır, 10'arlı) = 23.
    let prayer = lessons.filter { if case .prayer = $0.kind { true } else { false } }
    let frequent = lessons.filter { if case .frequent = $0.kind { true } else { false } }
    #expect(prayer.count == 27 && frequent.count == 23 && lessons.count == 50)
    #expect(LearnCatalog.lessonCount(.words) == 50)
    #expect(Set(lessons.map(\.id)).count == lessons.count)
    #expect(lessons.first?.id == "w_prayer_fatiha_1" && lessons.last?.id == "w_freq_23")
    #expect(prayer.last?.id == "w_prayer_ayat_kursi_4")
  }

  @Test func lemmasAreTaughtOnlyOnce() {
    let lessons = LearnWordsPlan.lessons
    let lemmas = lessons.flatMap { $0.words.map(\.lemma) }
    #expect(Set(lemmas).count == lemmas.count)
    #expect(lessons.allSatisfy { lesson in
      switch lesson.kind {
      case .prayer: lesson.words.count <= LearnWordsPlan.prayerLessonSize
      case .frequent: lesson.words.count <= LearnWordsPlan.frequentLessonSize
      }
    })
    // Fâtiha'nın 29 kelimesinden 23 farklı lemma: 8 + 8 + 7.
    #expect(lessons.prefix(3).map(\.words.count) == [8, 8, 7])
    // Namaz derslerinde öğretilen lemma sık kelimelerde tekrar yok; sıra rank sırasıdır.
    let frequent = lessons.filter { if case .frequent = $0.kind { true } else { false } }.flatMap(\.words)
    #expect(frequent.count == 224)
    let ranks = Dictionary(uniqueKeysWithValues: (LearnCatalog.words?.frequent ?? []).map { ($0.lemma, $0.rank) })
    #expect(frequent.compactMap { ranks[$0.lemma] } == frequent.compactMap { ranks[$0.lemma] }.sorted())
  }

  @Test func prayerLessonTitleAndCoverage() {
    let lessons = LearnWordsPlan.lessons
    let name: (Int) -> String = { "S\($0)" }
    #expect(LearnWordsBuilder.title(lessons[0], surahName: name).hasSuffix("1/3"))
    #expect(LearnWordsBuilder.title(lessons.first { $0.id == "w_prayer_s114_1" }!, surahName: name) == "S114")
    let first = lessons[0]
    let known = Set(first.words.map(\.lemma))
    let covered = LearnWordsPlan.coverage(group: "fatiha", passedLemmas: known) ?? 0
    #expect(covered > 0 && covered < 1)
    #expect(LearnWordsPlan.coverage(group: "fatiha", passedLemmas: []) == 0)
    let all = Set(lessons.flatMap { $0.words.map(\.lemma) })
    #expect(LearnWordsPlan.coverage(group: "fatiha", passedLemmas: all) == 1)
    #expect(LearnWordsPlan.coverage(group: "yok", passedLemmas: all) == nil)
    let passed = LearnWordsPlan.passedLemmas(lessons) { $0 == first.id ? .passed : .notStarted }
    #expect(passed == known)
  }

  // MARK: Çeldirici

  @Test func distractorsAreDistinctAndExcludeCorrect() {
    let right = LearnChoiceOption(text: "evet", arabic: nil)
    let pool = ["evet", "Evet", "hayır", "belki", "asla", "her zaman"].map { LearnChoiceOption(text: $0, arabic: nil) }
    let picks = LearnChoices.distractors(correct: right, primary: pool, seed: "x")
    #expect(picks.count == 3 && !picks.contains(right) && Set(picks.map(LearnChoices.key)).count == 3)
    // "Evet" doğrunun büyük harfli eşi: çeldirici olamaz.
    #expect(!picks.contains { $0.text?.lowercased() == "evet" })
    let step = LearnChoices.make(id: "q", prompt: "p", right: right, primary: pool)
    #expect(step?.options.count == 4 && step?.isValid == true)
    #expect(step.map { $0.options[$0.correct] } == right)
    #expect(Set((step?.options ?? []).map(LearnChoices.key)).count == 4)
    // Aynı kimlik aynı sırayı üretir.
    #expect(LearnChoices.make(id: "q", prompt: "p", right: right, primary: pool) == step)
    // Havuz yetmezse ikinci havuz kullanılır; hiç çeldirici yoksa soru üretilmez.
    let tight = LearnChoices.make(id: "t", prompt: "p", right: right, primary: [pool[2]], secondary: [pool[3], pool[4]])
    #expect(tight?.options.count == 4)
    #expect(LearnChoices.make(id: "n", prompt: "p", right: right, primary: [right]) == nil)
  }

  // MARK: Kelime dersi adımları

  func fakeInfos(_ plan: LearnWordsPlan.Lesson, audio: Bool = true) -> [LearnWordKey: LearnWordInfo] {
    var out: [LearnWordKey: LearnWordInfo] = [:]
    for (i, word) in plan.words.enumerated() {
      out[word.key] = LearnWordInfo(
        position: word.w, arabic: "كلمة\(i)", transliteration: "kelime\(i)", meaning: "anlam \(i)",
        audio: audio ? "https://audio.qurancdn.com/wbw/\(i).mp3" : nil)
    }
    return out
  }

  @Test func prayerLessonStepsAskEveryWordTwice() {
    let plan = LearnWordsPlan.lessons[0]
    let infos = fakeInfos(plan)
    let verses: [LearnWordsData.Ref: (words: [LearnWordInfo], translation: String?)] = Dictionary(
      uniqueKeysWithValues: plan.ayahs.map { ($0, (words: [infos[plan.words[0].key]!], translation: "meal")) })
    let lesson = LearnWordsBuilder.lesson(plan, infos: infos, verses: verses, surahName: { "Fâtiha \($0)" })
    #expect(lesson != nil)
    let steps = lesson?.steps ?? []
    let infoWords = steps.filter { if case .info(let i) = $0 { i.arabicSize > 30 } else { false } }
    #expect(infoWords.count == plan.words.count)
    let choices = steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
    #expect(choices.count == plan.words.count * 2 && choices.allSatisfy(\.isValid))
    #expect(choices.filter { $0.autoplay }.count == plan.words.count)
    // Her kelime hem anlam hem ses sorusunda var.
    for word in plan.words {
      let tag = "\(word.w)-\(word.s)-\(word.a)"
      #expect(choices.contains { $0.id.hasSuffix("qm.\(tag)") } && choices.contains { $0.id.hasSuffix("qa.\(tag)") })
    }
    // Ardışık iki soru aynı kelimeden olmaz.
    let tags = choices.map { String($0.id.split(separator: ".").last ?? "") }
    #expect(zip(tags, tags.dropFirst()).allSatisfy { $0 != $1 })
    // Son adım ayet (kelimeler ayrı kutu, yeni kelimeler işaretli, meal).
    if case .info(let last)? = steps.last, let verse = last.verse {
      #expect(verse.chips && verse.translation == "meal" && !verse.marked.isEmpty)
    } else {
      Issue.record("son adım ayet değil")
    }
    #expect(lesson?.reviewCardIDs == plan.words.map { $0.key.cardID })
    #expect(lesson?.reviewCardIDs.allSatisfy { LearnWordKey(cardID: $0) != nil } == true)
  }

  @Test func shortLessonBorrowsDistractorsFromPreviousLessons() {
    let lessons = LearnWordsPlan.lessons
    var plan = lessons[2]
    plan.words = Array(plan.words.prefix(2))
    var infos = fakeInfos(plan)
    let earlier = lessons[0].words.prefix(4)
    for (i, word) in earlier.enumerated() {
      infos[word.key] = LearnWordInfo(position: word.w, arabic: "قديم\(i)", transliteration: nil, meaning: "eski \(i)", audio: "https://x/\(i).mp3")
    }
    let lesson = LearnWordsBuilder.lesson(plan, infos: infos, previous: earlier.map(\.key), surahName: { "\($0)" })
    let choices = (lesson?.steps ?? []).compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
    #expect(choices.count == 4 && choices.allSatisfy { $0.options.count == 4 })
    #expect(choices.allSatisfy { Set($0.options.map(LearnChoices.key)).count == 4 })
  }

  @Test func lessonWithoutAudioSkipsHearQuestions() {
    let plan = LearnWordsPlan.lessons[0]
    let lesson = LearnWordsBuilder.lesson(plan, infos: fakeInfos(plan, audio: false), surahName: { "\($0)" })
    let choices = (lesson?.steps ?? []).compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
    #expect(choices.count == plan.words.count && LearnWordsBuilder.lesson(plan, infos: [:], surahName: { "\($0)" }) == nil)
  }

  @Test func wordReviewCardAndRoot() {
    let info = LearnWordInfo(position: 1, arabic: "بِسْمِ", transliteration: "bis'mi", meaning: "adıyla", audio: "https://audio.qurancdn.com/wbw/001_001_001.mp3")
    let card = LearnWordsBuilder.reviewCard(id: "w:1:1:1", info: info)
    #expect(card?.arabic == "بِسْمِ" && card?.answer == "adıyla" && card?.audio != nil)
    #expect(LearnWordKey(cardID: "w:1:1:1") == LearnWordKey(s: 1, a: 1, w: 1) && LearnWordKey(cardID: "tj:a:1:1") == nil)
    #expect(LearnWordsBuilder.spacedRoot("س.م.ي") == "س م ي" && LearnWordsBuilder.spacedRoot(nil) == nil)
  }

  // MARK: Tecvid: kelime-sınıf eşlemesi

  /// 2:255'ten parça (quran.com `uthmani_tajweed`): sınıf etiketi boşluğu aşıyor (`ةٌ و`).
  static let html = "ٱللَّهُ ل<tajweed class=madda_obligatory>َآ</tajweed> إِلَ<tajweed class=madda_normal>ـٰ</tajweed>هَ إِلَّا هُوَ <tajweed class=ham_wasl>ٱ</tajweed>لْحَىُّ سِنَ<tajweed class=idgham_ghunnah>ةٌ و</tajweed>َلَا نَوْمٌ <span class=end>٢٥٥</span>"

  @Test func wordsSplitBySpaceWithClasses() {
    let words = LearnVerseWords.split(TajweedParser.parse(Self.html))
    #expect(words.count == 9)
    #expect(!words.contains { $0.text.contains("٢٥٥") })
    // Etiket kelimenin ortasında: o kelime sınıfı taşır, bitişik kelimeler taşımaz.
    #expect(LearnVerseWords.targets(words, "madda_normal") == [2])
    #expect(LearnVerseWords.targets(words, "madda_obligatory") == [1])
    #expect(LearnVerseWords.targets(words, "ham_wasl") == [5])
    // `ةٌ و` iki kelimeye yayılır: ikisi de idgam sınıfında sayılır.
    #expect(LearnVerseWords.targets(words, "idgham_ghunnah") == [6, 7])
    #expect(LearnVerseWords.targets(words, "qalaqah").isEmpty)
    // Kelime metni orijinalle aynı harfleri korur.
    #expect(words.map(\.text).joined(separator: " ") == TajweedParser.parse(Self.html).filter { $0.rule != "end" }.map(\.text).joined().trimmingCharacters(in: .whitespaces))
    // Vurgusuz kelimede renk yok, vurguluda yalnız seçilen sınıf kalır.
    let colored = LearnVerseWords.segments(of: words[6], keep: ["idgham_ghunnah"])
    let plain = LearnVerseWords.segments(of: words[6], keep: [])
    #expect(colored.contains { $0.rule == "idgham_ghunnah" } && plain.allSatisfy { $0.rule == nil })
  }

  // MARK: Tecvid ders adımları

  /// Her ayet için derse ait bütün sınıflardan birer kelime içeren sahte tecvid metni.
  func fakeVerses(_ data: LearnTajweedData) -> [LearnTajweedBuilder.Key: [TajweedSegment]] {
    let classes = Array(Set(data.colorClassMap?.values.map { $0 } ?? [])).sorted()
    var html = "بِسْمِ"
    for cls in classes { html += " ك<tajweed class=\(cls)>ـَ</tajweed>لِمَة" }
    html += " <span class=end>١</span>"
    var out: [LearnTajweedBuilder.Key: [TajweedSegment]] = [:]
    for lesson in data.lessons {
      for key in LearnTajweedBuilder.verseKeys(lesson) { out[key] = TajweedParser.parse(html) }
    }
    return out
  }

  func build(_ lesson: LearnTajweedData.Lesson, _ data: LearnTajweedData) -> LearnLesson? {
    LearnTajweedBuilder.lesson(lesson, data: data, verses: fakeVerses(data), surahName: { "S\($0)" }, language: "tr")
  }

  @Test func everyTajweedLessonProducesSteps() throws {
    let data = try #require(LearnCatalog.tajweed)
    for lesson in data.lessons {
      let built = try #require(build(lesson, data), "ders adım üretmedi: \(lesson.id)")
      let steps = built.steps
      let infos = steps.filter { if case .info = $0 { true } else { false } }.count
      let recs = steps.filter { if case .listenRepeat = $0 { true } else { false } }.count
      let taps = steps.filter { if case .tapInVerse = $0 { true } else { false } }.count
      let choices = steps.filter { if case .choice = $0 { true } else { false } }.count
      // Kural bilgileri + 6 örnek; 2. ve 5. örnek ayrıca kaydet-karşılaştır; 4 test; renkli derslerde 2 işaretli soru.
      #expect(infos == (lesson.rules?.count ?? 0) + 6, "\(lesson.id)")
      #expect(recs == 2, "\(lesson.id)")
      #expect(taps + choices >= 4 + 0 && built.steps.allSatisfy(\.isPlayable), "\(lesson.id)")
      #expect(built.reviewCardIDs.count == 6 && built.reviewCardIDs.allSatisfy { $0.hasPrefix("tj:\(lesson.id):") }, "\(lesson.id)")
    }
  }

  @Test func colourlessRulesFallToChoice() throws {
    let data = try #require(LearnCatalog.tajweed)
    func kinds(_ id: String) throws -> (tap: Int, choice: Int) {
      let lesson = try #require(data.lessons.first { $0.id == id })
      let built = try #require(build(lesson, data))
      let tests = built.steps.filter { $0.id.contains(".t") && !$0.id.contains(".rule") }
      return (tests.filter { if case .tapInVerse = $0 { true } else { false } }.count, tests.filter { if case .choice = $0 { true } else { false } }.count)
    }
    // Lafzatullah, izhar: renk sınıfı yok, dört test de seçenek.
    #expect(try kinds("tajweed_lafzatullah") == (0, 4))
    #expect(try kinds("tajweed_izhar") == (0, 4))
    // Gunne: dört test de kelimeye dokunma.
    #expect(try kinds("tajweed_ghunnah") == (4, 0))
    // Lâm dersi: kameriyye (sınıfsız) seçenek, diğerleri dokunma.
    let lam = try kinds("tajweed_lam_wasl")
    #expect(lam.tap == 3 && lam.choice == 1)
  }

  @Test func lafzatullahChoiceHasHeavyAndLight() throws {
    let data = try #require(LearnCatalog.tajweed)
    let lesson = try #require(data.lessons.first { $0.id == "tajweed_lafzatullah" })
    let built = try #require(build(lesson, data))
    let questions = built.steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
    #expect(questions.count == 4 && questions.allSatisfy { $0.options.count == 2 && $0.verse != nil })
    // Testlerin rule alanı sırayla tefhim, tarqiq, tefhim, tarqiq.
    #expect(questions.map(\.correct) == (lesson.tests ?? []).map { LearnTajweedBuilder.subKind($0.rule ?? "") == "tarqiq" ? 1 : 0 })
  }

  @Test func ruleChoicesAreDistinctAndUsePreviousRules() throws {
    let data = try #require(LearnCatalog.tajweed)
    for lesson in data.lessons {
      let built = try #require(build(lesson, data))
      for case .choice(let step) in built.steps {
        #expect(step.isValid, "\(step.id)")
        #expect(Set(step.options.map(LearnChoices.key)).count == step.options.count, "\(step.id)")
      }
      // "İşaretli yer" soruları: 2 tane, işaretli sınıf çeldiricilerde aynı renkte kural olarak yok.
      let marked = built.steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step, c.id.contains(".m") { c } else { nil } }
      let colored = !(lesson.colorClasses ?? []).isEmpty
      #expect(marked.count == (colored ? 2 : 0), "\(lesson.id)")
      for question in marked {
        let verse = try #require(question.verse)
        #expect(verse.highlight.count == 1 && !LearnVerseWords.targets(verse.words, verse.highlight.first ?? "").isEmpty)
        #expect(question.options.count >= 2)
      }
    }
    // Madd dersinde muttasıl ve munfasıl aynı renkte: biri doğruysa öbürü çeldirici olmaz.
    let madd = try #require(data.lessons.first { $0.id == "tajweed_madd_types" })
    let builtMadd = try #require(build(madd, data))
    let q = builtMadd.steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step, c.id.contains(".m") { c } else { nil } }
    let muttasil = data.rules["madd_muttasil"]?.name?["tr"], munfasil = data.rules["madd_munfasil"]?.name?["tr"]
    for question in q where question.options[question.correct].text == muttasil { #expect(!question.options.contains { $0.text == munfasil }) }
  }

  @Test func tapInVerseChecksWordsFromHtml() throws {
    let data = try #require(LearnCatalog.tajweed)
    let lesson = try #require(data.lessons.first { $0.id == "tajweed_madd_tabii" })
    var verses = fakeVerses(data)
    for k in LearnTajweedBuilder.verseKeys(lesson) { verses[k] = TajweedParser.parse(Self.html) }
    let built = try #require(LearnTajweedBuilder.lesson(lesson, data: data, verses: verses, surahName: { "\($0)" }, language: "tr"))
    let taps = built.steps.compactMap { step -> LearnTapInVerseStep? in if case .tapInVerse(let t) = step { t } else { nil } }
    #expect(taps.count == 4)
    for tap in taps {
      #expect(tap.targets == [2] && tap.verse.highlight == ["madda_normal"] && tap.isValid)
    }
    // Oturum: doğru kelime ilk denemede doğru, yanlış kelime sona bir kez eklenir.
    let session = LearnLessonSession(lesson: LearnLesson(id: "x", section: .tajweed, title: "x", steps: [.tapInVerse(taps[0])]))
    #expect(session.total == 1 && !session.canContinue)
    #expect(session.answer(0) == false && session.answeredRight == false && session.canContinue)
    #expect(session.answer(2) == false)  // cevaplanmış soruya tekrar cevap yok
    session.advance()
    #expect(session.queue.count == 2 && !session.isFinished)
    #expect(session.answer(2) && session.answeredRight == true)
    session.advance()
    #expect(session.isFinished && session.result.correct == 0 && session.result.total == 1)
  }

  @Test func tajweedReviewCard() throws {
    let data = try #require(LearnCatalog.tajweed)
    let lesson = try #require(data.lessons.first { $0.id == "tajweed_idgham" })
    let example = try #require(lesson.examples?.first)
    let id = LearnTajweedBuilder.cardID(lesson.id, example)
    #expect(id == "tj:tajweed_idgham:\(example.s):\(example.a)")
    let verses = fakeVerses(data)
    let card = try #require(LearnTajweedBuilder.reviewCard(id: id, data: data, verses: verses, language: "tr"))
    #expect(card.answer == data.rules["idgham_ghunnah"]?.name?["tr"] && card.verse?.highlight == ["idgham_ghunnah"])
    #expect(LearnTajweedBuilder.reviewCard(id: "tj:yok:1:1", data: data, verses: verses) == nil)
    #expect(LearnTajweedBuilder.reviewCard(id: id, data: data, verses: [:]) == nil)
  }

  @Test func tajweedRuleNamesExistInEveryLanguage() throws {
    let data = try #require(LearnCatalog.tajweed)
    for (id, rule) in data.rules {
      for lang in AppLanguage.allCases { #expect(rule.name?[lang.rawValue]?.isEmpty == false, "\(id) \(lang.rawValue)") }
    }
  }

  @Test func listenRepeatStepIsPlayableButNotScored() {
    let verse = LearnVerse(surah: 1, ayah: 1, words: [LearnVerseWord(segments: [TajweedSegment(text: "بِسْمِ", rule: nil)])])
    let step = LearnStep.listenRepeat(.init(id: "r", prompt: "p", arabic: "بِسْمِ", audio: nil, verse: verse))
    #expect(step.isPlayable && !step.isScored)
    let session = LearnLessonSession(lesson: LearnLesson(id: "x", section: .tajweed, title: "x", steps: [step]))
    #expect(session.total == 0 && session.canContinue && session.result.passed)
  }
}
