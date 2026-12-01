import Foundation

/// Tecvid HTML'inden (`learn-tajweed-verses` içeriği, `TajweedParser` çıktısı) kelime ve sınıf eşlemesi.
enum LearnVerseWords {
  /// Boşlukla kelimelere böler; sınıf etiketi boşluğu aşsa da (ör. idgam `ةٌ و`) her karakter kendi sınıfını taşır.
  /// Ayet sonu işareti (`end`) atılır.
  static func split(_ segments: [TajweedSegment]) -> [LearnVerseWord] {
    var words: [LearnVerseWord] = []
    var current: [TajweedSegment] = []
    func flush() {
      if !current.isEmpty { words.append(LearnVerseWord(segments: current)) }
      current = []
    }
    for segment in segments {
      if segment.rule == "end" { flush(); continue }
      for character in segment.text {
        if character.isWhitespace { flush(); continue }
        if let last = current.last, last.rule == segment.rule {
          current[current.count - 1].text.append(character)
        } else {
          current.append(TajweedSegment(text: String(character), rule: segment.rule))
        }
      }
    }
    flush()
    return words
  }

  /// Kelime hedef sınıftan harf içeriyor mu.
  static func hits(_ word: LearnVerseWord, _ tajweedClass: String) -> Bool { word.classes.contains(tajweedClass) }

  /// Hedef sınıfı içeren kelimelerin sırası (0'dan).
  static func targets(_ words: [LearnVerseWord], _ tajweedClass: String) -> Set<Int> {
    Set(words.indices.filter { hits(words[$0], tajweedClass) })
  }

  /// Yalnız `keep` sınıfları renkli kalır, diğerleri düz metin olur.
  static func segments(of word: LearnVerseWord, keep: Set<String>) -> [TajweedSegment] {
    word.segments.map { TajweedSegment(text: $0.text, rule: $0.rule.flatMap { keep.contains($0) ? $0 : nil }) }
  }

  /// Ayeti boşluklu tek metin olarak (renklerle) birleştirir.
  static func joined(_ words: [LearnVerseWord], keep: Set<String>) -> [TajweedSegment] {
    var out: [TajweedSegment] = []
    for (i, word) in words.enumerated() {
      if i > 0 { out.append(TajweedSegment(text: " ", rule: nil)) }
      out.append(contentsOf: segments(of: word, keep: keep))
    }
    return out
  }
}

/// Tecvid dersi adımları ve tekrar kartları. Ağ yok: ayet tecvid HTML'leri (`verses`) dışarıdan verilir.
enum LearnTajweedBuilder {
  struct Key: Hashable, Sendable {
    var s: Int
    var a: Int
  }

  static let listenRepeatExamples: Set<Int> = [1, 4]  // 2. ve 5. örnek (0'dan)
  static let markedQuestions = 2

  // MARK: Kural yardımcıları

  /// `lafzatullah:tafkhim` -> `lafzatullah`.
  static func baseRule(_ id: String) -> String { id.split(separator: ":").first.map(String.init) ?? id }
  static func subKind(_ id: String) -> String? {
    let parts = id.split(separator: ":")
    return parts.count > 1 ? String(parts[1]) : nil
  }

  static func ruleName(_ id: String, _ data: LearnTajweedData, language: String) -> String {
    let base = baseRule(id)
    let rule = data.rules[base]
    var name = LearnCatalog.text(rule?.name, language: language) ?? rule?.termAr ?? base
    if base == "lafzatullah", let kind = subKind(id) { name += " (\(t(kind == "tarqiq" ? "learn.tj.tarqiq" : "learn.tj.tafkhim")))" }
    return name
  }

  /// Hedef sınıf: öğenin kuralı varsa onun renk sınıfı (tecvid HTML sınıf adı) (sınıfı yoksa nil), kuralı yoksa dersin ilk renk sınıfı.
  static func targetClass(rule: String?, lesson: LearnTajweedData.Lesson, data: LearnTajweedData) -> String? {
    if let rule { return data.rules[baseRule(rule)]?.quranComClass }
    return lesson.colorClasses?.first
  }

  /// Örnek ya da test öğesinin kural kimliği: kendi `rule`u, yoksa dersin hedef sınıfına uyan (yoksa ilk) kuralı.
  static func ruleID(of item: LearnTajweedData.Verse, lesson: LearnTajweedData.Lesson, data: LearnTajweedData) -> String? {
    if let rule = item.rule { return rule }
    let rules = lesson.rules ?? []
    if let cls = targetClass(rule: nil, lesson: lesson, data: data), let match = rules.first(where: { data.rules[$0]?.quranComClass == cls }) { return match }
    return rules.first
  }

  /// Dersten önceki derslerin kuralları (en yakından uzağa, tekrarsız).
  static func previousRules(of lesson: LearnTajweedData.Lesson, _ data: LearnTajweedData) -> [String] {
    var out: [String] = []
    for earlier in data.lessons.filter({ ($0.order ?? 0) < (lesson.order ?? 0) }).sorted(by: { ($0.order ?? 0) > ($1.order ?? 0) }) {
      for rule in earlier.rules ?? [] where !out.contains(rule) { out.append(rule) }
    }
    return out
  }

  static func verseKeys(_ lesson: LearnTajweedData.Lesson) -> [Key] {
    var seen = Set<Key>(), out: [Key] = []
    for item in (lesson.examples ?? []) + (lesson.tests ?? []) where seen.insert(Key(s: item.s, a: item.a)).inserted { out.append(Key(s: item.s, a: item.a)) }
    return out
  }

  static func cardID(_ lessonID: String, _ item: LearnTajweedData.Verse) -> String { "tj:\(lessonID):\(item.s):\(item.a)" }

  // MARK: Ders

  static func lesson(
    _ lesson: LearnTajweedData.Lesson, data: LearnTajweedData, verses: [Key: [TajweedSegment]], surahName: (Int) -> String,
    language: String = Localizer.shared.language.rawValue
  ) -> LearnLesson? {
    let classes = Set(lesson.colorClasses ?? [])
    func name(_ id: String) -> String { ruleName(id, data, language: language) }
    func verse(_ item: LearnTajweedData.Verse, highlight: Set<String>) -> LearnVerse? {
      guard let segments = verses[Key(s: item.s, a: item.a)] else { return nil }
      let words = LearnVerseWords.split(segments)
      return words.isEmpty ? nil : LearnVerse(surah: item.s, ayah: item.a, words: words, highlight: highlight)
    }
    func source(_ item: LearnTajweedData.Verse) -> String { t("topics.ref", ["surah": surahName(item.s), "verse": item.a]) }

    var steps: [LearnStep] = []

    // 1. Kural bilgileri.
    for id in lesson.rules ?? [] {
      guard let rule = data.rules[id] else { continue }
      steps.append(.info(.init(id: "\(lesson.id).rule.\(id)", title: name(id), text: LearnCatalog.text(rule.text, language: language) ?? "", arabic: rule.termAr, audio: nil)))
    }

    // 2. Örnek ayetler (2. ve 5. örnek ayrıca kaydet ve karşılaştır).
    for (i, example) in (lesson.examples ?? []).enumerated() {
      guard let shown = verse(example, highlight: classes) else { continue }
      let label = ruleID(of: example, lesson: lesson, data: data).map(name) ?? ""
      steps.append(.info(.init(id: "\(lesson.id).ex\(i + 1)", title: source(example), text: label, arabic: nil, audio: nil, verse: shown)))
      if listenRepeatExamples.contains(i) {
        let plain = shown.words.map(\.text).joined(separator: " ")
        steps.append(.listenRepeat(.init(id: "\(lesson.id).rec\(i + 1)", prompt: t("learn.rec.prompt"), arabic: plain, audio: nil, verse: shown)))
      }
    }

    // 3-4. Testler: renk sınıfı olanda kelimeye dokunma, olmayanda seçenek.
    let sameLessonRules = lesson.rules ?? []
    let previous = previousRules(of: lesson, data)
    for (i, test) in (lesson.tests ?? []).enumerated() {
      let id = "\(lesson.id).t\(i + 1)"
      let rule = ruleID(of: test, lesson: lesson, data: data)
      if let cls = targetClass(rule: test.rule, lesson: lesson, data: data), let shown = verse(test, highlight: []),
        case let targets = LearnVerseWords.targets(shown.words, cls), !targets.isEmpty
      {
        var tapped = shown
        tapped.highlight = [cls]
        steps.append(.tapInVerse(.init(id: id, prompt: t("learn.tj.whereIs", ["rule": rule.map(name) ?? ""]), verse: tapped, targets: targets)))
        continue
      }
      guard let shown = verse(test, highlight: []), let rule else { continue }
      if baseRule(rule) == "lafzatullah" {
        guard let kind = subKind(rule) else { continue }
        let options = [LearnChoiceOption(text: t("learn.tj.tafkhim"), arabic: nil), LearnChoiceOption(text: t("learn.tj.tarqiq"), arabic: nil)]
        steps.append(.choice(.init(id: id, prompt: t("learn.tj.lafzQuestion"), arabic: nil, audio: nil, options: options, correct: kind == "tarqiq" ? 1 : 0, verse: shown)))
      } else if let step = LearnChoices.make(
        id: id, prompt: t("learn.tj.whichRuleHere"), verse: shown, right: .init(text: name(rule), arabic: nil),
        primary: sameLessonRules.filter { $0 != rule }.map { .init(text: name($0), arabic: nil) },
        secondary: previous.map { .init(text: name($0), arabic: nil) })
      {
        steps.append(.choice(step))
      }
    }

    // 5. İşaretli yer hangi kural: renkli örneklerden en çok `markedQuestions` tane.
    var candidates: [(item: LearnTajweedData.Verse, cls: String, rule: String)] = []
    for example in lesson.examples ?? [] {
      guard let rule = ruleID(of: example, lesson: lesson, data: data), let cls = targetClass(rule: example.rule, lesson: lesson, data: data), classes.contains(cls),
        let shown = verse(example, highlight: []), !LearnVerseWords.targets(shown.words, cls).isEmpty
      else { continue }
      candidates.append((example, cls, rule))
    }
    var picked: [(item: LearnTajweedData.Verse, cls: String, rule: String)] = []
    if let first = candidates.first {
      picked.append(first)
      if let second = candidates.first(where: { $0.rule != first.rule && $0.item != first.item }) ?? candidates.first(where: { $0.item != first.item }) { picked.append(second) }
    }
    for (n, candidate) in picked.prefix(markedQuestions).enumerated() {
      guard var shown = verse(candidate.item, highlight: [candidate.cls]) else { continue }
      shown.highlight = [candidate.cls]
      // Aynı renkteki başka kural doğru cevapla karışmasın.
      func sameColour(_ id: String) -> Bool { data.rules[baseRule(id)]?.quranComClass == candidate.cls }
      let right = LearnChoiceOption(text: name(candidate.rule), arabic: nil)
      if let step = LearnChoices.make(
        id: "\(lesson.id).m\(n + 1)", prompt: t("learn.tj.markedRule"), verse: shown, right: right,
        primary: previous.filter { !sameColour($0) }.map { .init(text: name($0), arabic: nil) },
        secondary: sameLessonRules.filter { !sameColour($0) }.map { .init(text: name($0), arabic: nil) })
      {
        steps.append(.choice(step))
      }
    }

    guard !steps.isEmpty else { return nil }
    var seen = Set<String>()
    let cards = (lesson.examples ?? []).map { cardID(lesson.id, $0) }.filter { seen.insert($0).inserted }
    return LearnLesson(
      id: lesson.id, section: .tajweed, title: LearnCatalog.text(lesson.title, language: language) ?? lesson.id, steps: steps, reviewCardIDs: cards)
  }

  // MARK: Tekrar kartı

  /// `tj:<dersId>:<s>:<a>`: ayet, hedef sınıf vurgulu; soru "Hangi kural?", cevap kural adı.
  static func reviewCard(id: String, data: LearnTajweedData, verses: [Key: [TajweedSegment]], language: String = Localizer.shared.language.rawValue) -> LearnReviewCard? {
    let parts = id.split(separator: ":").map(String.init)
    guard parts.count == 4, parts[0] == "tj", let s = Int(parts[2]), let a = Int(parts[3]),
      let lesson = data.lessons.first(where: { $0.id == parts[1] }), let example = lesson.examples?.first(where: { $0.s == s && $0.a == a }),
      let segments = verses[Key(s: s, a: a)]
    else { return nil }
    let words = LearnVerseWords.split(segments)
    guard !words.isEmpty else { return nil }
    let cls = targetClass(rule: example.rule, lesson: lesson, data: data)
    let rule = ruleID(of: example, lesson: lesson, data: data)
    var card = LearnReviewCard(id: id, prompt: t("learn.tj.whichRule"), arabic: nil, audio: nil, answer: rule.map { ruleName($0, data, language: language) } ?? "", answerArabic: nil)
    card.verse = LearnVerse(surah: s, ayah: a, words: words, highlight: cls.map { [$0] } ?? [])
    return card
  }
}
