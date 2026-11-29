import Foundation
import Testing
@testable import Salah

/// Kur'an Öğren Faz 4: Elif-Ba (ders listesi, adım ve soru üretimi, çeldirici, okunuş yedeği, ses yedeği, kart kimlikleri). Ağ ve ses dosyası yok.
@MainActor
struct LearnElifbaTests {
  private var data: LearnElifbaData {
    get throws { try #require(LearnCatalog.elifba) }
  }

  private let allAudio: (String) -> Bool = { _ in true }
  private let noAudio: (String) -> Bool = { _ in false }

  private func lessons(_ language: String, present: @escaping (String) -> Bool) throws -> [LearnLesson] {
    let data = try data
    return try data.units.flatMap(\.lessons).map { try #require(LearnElifbaBuilder.lesson(id: $0.id, data: data, language: language, present: present), "\($0.id)") }
  }

  private func choices(_ lesson: LearnLesson) -> [LearnChoiceStep] {
    lesson.steps.compactMap { if case .choice(let c) = $0 { c } else { nil } }
  }

  // MARK: Ders listesi

  @Test func twentyNineLessonsInEightUnits() throws {
    let data = try data
    #expect(data.units.count == 8 && data.lessonCount == 29 && LearnCatalog.lessonCount(.elifba) == 29)
    #expect(LearnElifbaPlan.order.count == 29 && Set(LearnElifbaPlan.order).count == 29)
    #expect(LearnElifbaPlan.order.first == "letters1" && LearnElifbaPlan.order.last == "reading3")
    #expect(LearnElifbaPlan.questionCount(data) == 300)
  }

  @Test func everyLessonHasStepsAndTheFullQuestionCount() throws {
    let data = try data
    for language in ["tr", "en", "ar", "de"] {
      var total = 0
      for lesson in try lessons(language, present: allAudio) {
        let plan = try #require(data.units.flatMap(\.lessons).first { $0.id == lesson.id })
        let questions = choices(lesson)
        #expect(!lesson.steps.isEmpty && lesson.section == .elifba, "\(language) \(lesson.id)")
        #expect(questions.count == plan.count, "\(language) \(lesson.id): \(questions.count) / \(String(describing: plan.count))")
        total += questions.count
        // Ders notu ilk adımda; her derste en az bir kaydet-karşılaştır.
        if case .info(let tip)? = lesson.steps.first { #expect(tip.id == "\(lesson.id).tip") } else { Issue.record("\(lesson.id): ilk adım ders notu değil") }
        #expect(lesson.steps.contains { if case .listenRepeat = $0 { true } else { false } }, "\(lesson.id)")
        #expect(lesson.steps.allSatisfy { $0.isPlayable })
        #expect(Set(lesson.steps.map(\.id)).count == lesson.steps.count, "\(lesson.id) adım kimlikleri")
      }
      #expect(total == 300, "\(language) toplam soru")
    }
  }

  @Test func introStepsCarryFormsMakhrajAndExample() throws {
    let data = try data
    let letters = try #require(LearnElifbaBuilder.lesson(id: "letters1", data: data, language: "tr", present: allAudio))
    let intros = letters.steps.compactMap { if case .info(let i) = $0, i.id.contains(".i.") { i } else { nil } }
    #expect(intros.count == 4)
    #expect(intros.allSatisfy { $0.makhraj != nil && $0.example?.audio != nil && $0.audio != nil && $0.arabic?.isEmpty == false })
    // Android gibi: şekiller satırı harf tanıtımında da var.
    #expect(intros.allSatisfy { $0.forms?.count == 4 })
    #expect(intros.first?.title == "Elif")
    let forms = try #require(LearnElifbaBuilder.lesson(id: "forms1", data: data, language: "tr", present: allAudio))
    let formIntros = forms.steps.compactMap { if case .info(let i) = $0, i.id.contains(".i.") { i } else { nil } }
    #expect(formIntros.count == 5 && formIntros.allSatisfy { $0.forms?.count == 4 })
    let reading = try #require(LearnElifbaBuilder.lesson(id: "reading1", data: data, language: "tr", present: allAudio))
    let words = reading.steps.compactMap { if case .info(let i) = $0, i.id.contains(".w.") { i } else { nil } }
    #expect(words.count == 8)
    if case .remote(let url)? = words.first?.audio { #expect(url.absoluteString.hasPrefix("https://audio.qurancdn.com/wbw/")) } else { Issue.record("kelime sesi uzak değil") }
  }

  // MARK: Çeldiriciler

  @Test func distractorsAreDistinctOptionsWithOneRightAnswer() throws {
    for language in ["tr", "en", "ar"] {
      for lesson in try lessons(language, present: allAudio) {
        for question in choices(lesson) {
          #expect((2...4).contains(question.options.count), "\(language) \(question.id)")
          #expect(question.isValid)
          let keys = question.options.map(LearnChoices.key)
          #expect(Set(keys).count == keys.count, "\(language) \(question.id) tekrar eden seçenek")
          // Doğru seçenek tek: aynı metin ya da aynı Arapça ikinci kez geçmez.
          #expect(keys.filter { $0 == keys[question.correct] }.count == 1)
        }
      }
    }
  }

  @Test func similarLettersTableMatchesAndroid() {
    #expect(LearnElifbaSimilar.groups == [["ha", "he"], ["te", "ti"], ["sin", "sad", "se"], ["zel", "ze", "zi"], ["kef", "kaf"], ["elif", "ayn"], ["dal", "dad"]])
    #expect(LearnElifbaSimilar.similar("ha", "he") && LearnElifbaSimilar.similar("ha", "ha") && !LearnElifbaSimilar.similar("ha", "hi"))
    #expect(!LearnElifbaSimilar.similar(nil, "ha") && !LearnElifbaSimilar.similar("ha", nil))
  }

  @Test func randomMatchesAndroidAlgorithm() {
    // FNV-1a 64 başvuru değerleri ve SplitMix64 ilk çıktısı (Android `ElifbaLessons.seed` / `Random`).
    let empty = ElifbaRandom(seed: "")
    #expect(empty.state == 0xcbf29ce484222325)
    #expect(ElifbaRandom(seed: "a").state == 0xaf63dc4c8601ec8c)
  }

  @Test func similarVariantsComeFirstInDistractors() throws {
    let data = try data
    // Hâ'nın (s.ha.a) bulunduğu derste He (s.he.a) çeldirici olarak sık çıkmalı.
    var hits = 0, total = 0
    for lesson in try lessons("tr", present: allAudio) where lesson.id == "fatha" {
      for question in choices(lesson) where question.id.hasSuffix(".hear") && question.options[question.correct].arabic == data.items["s.ha.a"]?.ar {
        total += 1
        if question.options.contains(where: { $0.arabic == data.items["s.he.a"]?.ar }) { hits += 1 }
      }
    }
    #expect(total == 0 || hits == total)
  }

  @Test func cardKeysFollowAndroidRule() throws {
    let data = try data
    let cards = LearnElifbaBuilder.cardKeys(data)
    let counts = LearnElifbaPlan.order.map { cards[$0]?.count ?? -1 }
    #expect(counts == [4, 3, 4, 4, 4, 4, 5, 0, 0, 0, 0, 0, 0, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 3, 10, 9])
    #expect(counts.reduce(0, +) == 180)
    #expect(counts[0] == 4 && counts[8] == 0 && counts[13] == 10 && counts[28] == 9)
    let all = cards.values.flatMap { $0 }
    #expect(Set(all).count == all.count)
    #expect(LearnElifbaBuilder.cardIDs(data, lessonID: "letters1") == ["eb:l.elif", "eb:l.be", "eb:l.te", "eb:l.se"])
  }

  @Test func itemOrderFollowsTheFile() throws {
    let data = try data
    let order = try #require(data.itemOrder)
    #expect(order.count == data.items.count && Set(order) == Set(data.items.keys))
    #expect(order.prefix(3) == ["c.be.a", "c.be.i", "c.be.u"])
  }

  // MARK: Okunuş ve ses yedeği

  @Test func readingFallsBackToEnglishAndArabicShowsOnlyLetterNames() throws {
    let data = try data
    let be = try #require(data.items["l.be"]), syllable = try #require(data.items["s.be.a"]), word = try #require(data.items["w.100:1.2"])
    #expect(LearnElifbaBuilder.reading(be, language: "tr") == "Be" && LearnElifbaBuilder.reading(be, language: "de") == "Ba")
    #expect(LearnElifbaBuilder.reading(syllable, language: "tr") == "be" && LearnElifbaBuilder.reading(syllable, language: "ba") == syllable.r?["en"])
    #expect(LearnElifbaBuilder.reading(syllable, language: "ru") == syllable.r?["en"] && LearnElifbaBuilder.reading(word, language: "fr") == word.r?["en"])
    // Arapça arayüz: harf adı var, hece ve kelimede okunuş yok.
    #expect(LearnElifbaBuilder.reading(be, language: "ar") == "باء")
    #expect(LearnElifbaBuilder.reading(syllable, language: "ar") == nil && LearnElifbaBuilder.reading(word, language: "ar") == nil)
    // Arapça arayüzde hece/kelime sorularında "Bu nasıl okunur?" ve "Hangisi X okunur?" yok.
    for lesson in try lessons("ar", present: allAudio) where !(lesson.id.hasPrefix("letters") || lesson.id.hasPrefix("forms")) {
      #expect(!choices(lesson).contains { $0.id.hasSuffix(".read") || $0.id.hasSuffix(".find") }, "\(lesson.id)")
    }
  }

  @Test func withoutAudioFilesQuestionsFallBackToTextForms() throws {
    for lesson in try lessons("tr", present: noAudio) {
      let questions = choices(lesson)
      #expect(!questions.isEmpty, "\(lesson.id)")
      for question in questions {
        // Yerel klip yok: yerel sese bağlı soru yok; kalan sesler yalnız kelime sesi (uzak).
        if case .local? = question.audio { Issue.record("\(question.id) yerel ses istiyor") }
        if question.id.hasSuffix(".hear") { #expect(lesson.id.hasSuffix("Words") || lesson.id.hasPrefix("reading"), "\(question.id)") }
      }
      for step in lesson.steps {
        switch step {
        case .info(let info): if case .local? = info.audio { Issue.record("\(info.id) yerel ses gösteriyor") }
        case .listenRepeat(let rec): #expect(rec.audio == nil || { if case .remote = rec.audio! { true } else { false } }(), "\(rec.id)")
        default: break
        }
      }
    }
    // Ses yok ve Arapça arayüz: hece derslerinde soru kalmaz ama ders düşmez.
    let data = try data
    #expect(LearnElifbaBuilder.lesson(id: "fatha", data: data, language: "ar", present: noAudio) != nil)
  }

  @Test func lessonsAreDeterministic() throws {
    let data = try data
    for id in ["letters1", "fatha", "reading2"] {
      let a = LearnElifbaBuilder.lesson(id: id, data: data, language: "tr", present: allAudio)
      let b = LearnElifbaBuilder.lesson(id: id, data: data, language: "tr", present: allAudio)
      #expect(a == b)
    }
    #expect(LearnElifbaBuilder.lesson(id: "yok", data: data) == nil)
  }

  // MARK: Kartlar

  @Test func cardIDsAreItemIDsAndResolve() throws {
    let data = try data
    var all = Set<String>()
    for lesson in try lessons("tr", present: allAudio) {
      #expect(lesson.reviewCardIDs.count <= 10 && lesson.reviewCardIDs.allSatisfy { $0.hasPrefix("eb:") && data.items[String($0.dropFirst(3))] != nil }, "\(lesson.id)")
      all.formUnion(lesson.reviewCardIDs)
    }
    #expect(all.count == 180 && all.contains("eb:l.elif") && all.contains("eb:l.ye"))
    #expect(try #require(LearnElifbaBuilder.lesson(id: "lettersReview", data: data, present: allAudio)).reviewCardIDs.isEmpty)
    #expect(LearnSection.elifba.cardPrefix == "eb:")
  }

  @Test func reviewCardShowsAudioArabicAndReading() throws {
    let data = try data
    let letter = try #require(LearnElifbaBuilder.reviewCard(id: "eb:l.be", data: data, language: "tr", present: allAudio))
    #expect(letter.arabic == "ب" && letter.answer == "Be" && letter.audio == .local("elifba/l.be.m4a"))
    let syllable = try #require(LearnElifbaBuilder.reviewCard(id: "eb:s.be.a", data: data, language: "en", present: allAudio))
    #expect(syllable.answer == "ba")
    // Arapça arayüzde hece: okunuş yok, harf adı gösterilir.
    #expect(LearnElifbaBuilder.reviewCard(id: "eb:s.be.a", data: data, language: "ar", present: allAudio)?.answer == "باء")
    let arabic = try #require(LearnElifbaBuilder.reviewCard(id: "eb:l.be", data: data, language: "ar", present: allAudio))
    #expect(arabic.answer == "باء")
    let missing = try #require(LearnElifbaBuilder.reviewCard(id: "eb:l.be", data: data, language: "tr", present: noAudio))
    #expect(missing.audio == nil)
    #expect(LearnElifbaBuilder.reviewCard(id: "eb:yok", data: data) == nil && LearnElifbaBuilder.reviewCard(id: "w:1:1:1", data: data) == nil)
  }

  // MARK: Hazır olma ve bağlantı

  @Test func sectionAvailabilityFollowsAudioFiles() {
    // Bölüm, pakette `elifba/l.elif.m4a` varken açık, yokken "Yakında" (debug bayrağı kapalı).
    #expect(LearnProviders.shared.provider(for: .elifba) != nil)
    #expect(!DebugLaunch.elifbaReady)
    #expect(LearnProviders.shared.isAvailable(.elifba) == LearnCatalog.elifbaAudioAvailable)
    #expect(LearnProviders.shared.provider(forCard: "eb:l.be")?.section == .elifba)
  }

  @Test func surahLinkCarriesOptionalVerse() {
    #expect(AppLinks.target(for: URL(string: "salah://sure/18")!) == .surah(18, nil))
    #expect(AppLinks.target(for: URL(string: "salah://sure/2/255")!) == .surah(2, 255))
    #expect(AppLinks.target(for: URL(string: "salah://sure/115")!) == nil)
  }
}
