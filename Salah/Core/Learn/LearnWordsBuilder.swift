import Foundation

/// Okuma dersi adımları (hatırla, öğren, oku). Ağ yok: kelime kayıtları ve okunuşlar dışarıdan verilir.
/// Anlam, kök ve meal gösterilmez; Arapça kelime hiçbir zaman değiştirilmez.
enum LearnWordsBuilder {
  static let prayerSpellLimit = 3
  static let frequentSpellLimit = 4
  static let matchCount = 4
  static let orderLength = 3...7
  static let readLimit = 3

  static func title(_ lesson: LearnWordsPlan.Lesson, surahName: (Int) -> String) -> String {
    switch lesson.kind {
    case .prayer(let group, let part, let parts):
      let name = group == "ayat_kursi" ? t("learn.ayatKursi") : LearnWordsPlan.surah(of: group).map(surahName) ?? group
      return parts > 1 ? t("learn.word.part", ["name": name, "part": part, "parts": parts]) : name
    case .frequent(let index):
      return t("learn.word.freqTitle", ["n": index])
    }
  }

  /// - infos: ders, hatırlama ve çeldirici kelimelerinin kayıtları.
  /// - previous: çeldirici havuzu için önceki derslerin kelimeleri, en yakından başlayarak.
  /// - verses: okuma ayetlerinin kelimeleri.
  /// - parts: namaz dersinin okuma ayetleri (`LearnWordsPlan.readingParts`).
  static func lesson(
    _ plan: LearnWordsPlan.Lesson, infos: [LearnWordKey: LearnWordInfo], previous: [LearnWordKey] = [], recall: [LearnRecallWord] = [],
    verses: [LearnWordsData.Ref: [LearnWordInfo]] = [:], parts: [LearnReadingPart] = [],
    readings: [String: LearnWordReading] = LearnWordReading.all, language: String, surahName: (Int) -> String
  ) -> LearnLesson? {
    let words = plan.words.filter { infos[$0.key] != nil }
    guard !words.isEmpty else { return nil }
    let isPrayer = if case .prayer = plan.kind { true } else { false }
    var steps: [LearnStep] = []
    var stages: [String: LearnStage] = [:]
    func add(_ step: LearnStep, _ stage: LearnStage) {
      steps.append(step)
      stages[step.id] = stage
    }

    func reading(_ key: LearnWordKey) -> LearnWordReading? { readings[LearnWordReading.key(key)] }
    func word(_ key: LearnWordKey, isNew: Bool = false) -> LearnReadingWord? {
      infos[key].map { LearnReadingWord(arabic: $0.arabic, reading: reading(key)?.latin(language), audio: $0.audioURL, isNew: isNew) }
    }
    /// Aynı okunan ya da aynı yazılan iki kelime birlikte kullanılmaz.
    func distinct(_ keys: [LearnWordKey], from taken: [LearnWordKey] = []) -> [LearnWordKey] {
      var used = taken, out: [LearnWordKey] = []
      for key in keys {
        guard let info = infos[key] else { continue }
        let clash = used.contains { other in
          if infos[other]?.arabic == info.arabic { return true }
          guard let a = reading(key)?.r, let b = reading(other)?.r else { return false }
          return zip(a, b).contains { $0 == $1 }
        }
        if !clash {
          used.append(key)
          out.append(key)
        }
      }
      return out
    }

    let ownKeys = words.map(\.key)

    func readQuestion(_ key: LearnWordKey, id: String) -> LearnChoiceStep? {
      guard let info = infos[key], let entry = reading(key), let right = entry.latin(language), let wrong = entry.wrongReadings(language),
        var step = LearnChoices.make(
          id: id, prompt: t("learn.read.qRead"), arabic: info.arabic, right: .init(text: right, arabic: nil, latin: true),
          primary: wrong.map { .init(text: $0, arabic: nil, latin: true) })
      else { return nil }
      step.revealAudio = info.audioURL
      step.tip = entry.tipKey.map { t($0) }
      step.grid = true
      return step
    }

    func hearQuestion(_ key: LearnWordKey, id: String) -> LearnChoiceStep? {
      guard let info = infos[key], let audio = info.audioURL else { return nil }
      let primary = distinct(ownKeys, from: [key])
      let secondary = distinct(previous, from: [key] + primary)
      func option(_ key: LearnWordKey) -> LearnChoiceOption { .init(text: nil, arabic: infos[key]?.arabic) }
      guard primary.count + secondary.count >= 3,
        var step = LearnChoices.make(
          id: id, prompt: t("learn.word.qHear"), audio: audio, autoplay: true, right: .init(text: nil, arabic: info.arabic),
          primary: primary.map(option), secondary: secondary.map(option)),
        step.options.count == 4
      else { return nil }
      step.grid = true
      return step
    }

    // 1. Hatırla: puansız, sona eklenmez.
    for item in recall {
      let id = "\(plan.id).rc.\(item.key.w)-\(item.key.s)-\(item.key.a)"
      guard var step = readQuestion(item.key, id: id) ?? hearQuestion(item.key, id: id) else { continue }
      step.scored = false
      step.reviewCardID = item.due ? item.key.cardID : nil
      add(.choice(step), .recall)
    }

    // 2. Öğren: namaz dersinde ayetin kelimeleri, sık kelimede kelime kartları.
    func verseTitle(_ s: Int, _ a: Int) -> String { t("topics.ref", ["surah": surahName(s), "verse": a]) }
    func slice(_ part: LearnReadingPart) -> [LearnWordInfo] {
      (verses[part.ref] ?? []).filter { $0.position >= part.from && $0.position <= part.to }
    }
    if isPrayer {
      for part in parts {
        let list = slice(part).map { info in
          let key = LearnWordKey(s: part.s, a: part.a, w: info.position)
          return LearnReadingWord(
            arabic: info.arabic, reading: reading(key)?.latin(language), audio: info.audioURL, isNew: ownKeys.contains(key))
        }
        guard !list.isEmpty else { continue }
        add(.verseWords(.init(id: "\(plan.id).v\(part.s)-\(part.a)", title: verseTitle(part.s, part.a), words: list)), .learn)
      }
    } else {
      for item in words {
        guard let info = infos[item.key] else { continue }
        add(.info(.init(
          id: "\(plan.id).w\(item.w)-\(item.s)-\(item.a)", title: "", text: "", arabic: info.arabic, audio: info.audioURL,
          reading: reading(item.key)?.latin(language), arabicSize: 44)), .learn)
      }
    }

    // Hecele, sonra birleştir.
    var spelled = 0
    for item in words {
      guard spelled < (isPrayer ? prayerSpellLimit : frequentSpellLimit), let syllables = reading(item.key)?.syllables(language), !syllables.isEmpty,
        let whole = word(item.key)
      else { continue }
      add(.spell(.init(id: "\(plan.id).sp.\(item.w)-\(item.s)-\(item.a)", syllables: syllables, word: whole)), .learn)
      spelled += 1
    }

    // Her yeni kelimeye bir puanlı soru: sırayla okunuş ve dinle-seç.
    for (i, item) in words.enumerated() {
      let tag = "\(item.w)-\(item.s)-\(item.a)"
      let read = { readQuestion(item.key, id: "\(plan.id).qr.\(tag)") }
      let hear = { hearQuestion(item.key, id: "\(plan.id).qa.\(tag)") }
      if let step = i % 2 == 0 ? read() ?? hear() : hear() ?? read() { add(.choice(step), .learn) }
    }

    // Eşleştirme: 4 kelime, 4 okunuş (Arapça arayüzde 4 ses).
    let usable = (ownKeys + previous).filter { language == "ar" ? infos[$0]?.audioURL != nil : reading($0)?.latin(language) != nil }
    let pairs = Array(distinct(usable).prefix(matchCount))
    if pairs.count == matchCount {
      var rng = LearnRandom(seed: plan.id + "#match")
      add(.match(.init(id: "\(plan.id).m", words: pairs.compactMap { word($0) }, order: Array(0..<matchCount).shuffled(using: &rng))), .learn)
    }

    // Sıralama (yalnız namaz dersi).
    if isPrayer, let part = parts.first(where: { !$0.isPartial && orderLength.contains(slice($0).count) }) {
      let list = slice(part).map(\.arabic)
      var rng = LearnRandom(seed: plan.id + "#bank")
      var bank = Array(list.indices).shuffled(using: &rng)
      if bank.map({ list[$0] }) == list { bank.reverse() }
      add(.order(.init(id: "\(plan.id).o", ref: TopicRef(s: part.s, a: part.a), words: list, bank: bank)), .learn)
    }

    // 3. Oku: kaydet ve karşılaştır, en çok 3 ayet. Sık kelimede kelimelerin geçtiği en kısa ayet.
    var reading3 = Array(parts.prefix(readLimit))
    if !isPrayer {
      let candidates = words.compactMap { item -> LearnReadingPart? in
        let ref = LearnWordsData.Ref(s: item.s, a: item.a, w: nil)
        guard let count = verses[ref]?.count, count > 0 else { return nil }
        return LearnReadingPart(s: item.s, a: item.a, from: 1, to: count, total: count)
      }
      reading3 = candidates.min { $0.total < $1.total }.flatMap { $0.total <= LearnWordsPlan.longVerse ? [$0] : nil } ?? []
    }
    for part in reading3 {
      let list = slice(part)
      guard !list.isEmpty else { continue }
      let verse = LearnVerse(
        surah: part.s, ayah: part.a, words: list.map { LearnVerseWord(segments: [TajweedSegment(text: $0.arabic, rule: nil)]) },
        showsAudio: !part.isPartial)
      add(.listenRepeat(.init(
        id: "\(plan.id).r\(part.s)-\(part.a)", prompt: t("learn.read.readTitle"), arabic: list.map(\.arabic).joined(separator: " "), audio: nil,
        verse: verse, wordAudios: part.isPartial ? list.compactMap(\.audioURL) : [], canCheck: !part.isPartial, isReading: true)), .read)
    }

    var lesson = LearnLesson(
      id: plan.id, section: .words, title: title(plan, surahName: surahName), steps: steps, reviewCardIDs: words.map { $0.key.cardID })
    lesson.stages = stages
    if case .prayer(let group, _, _) = plan.kind { lesson.coverageGroup = group }
    return lesson
  }

  /// `w:<s>:<a>:<w>`: Arapça; cevap okunuş ve ses (Arapça arayüzde aynı kelime sesli).
  static func reviewCard(id: String, info: LearnWordInfo, reading: LearnWordReading?, language: String) -> LearnReviewCard? {
    let latin = reading?.latin(language)
    guard latin != nil || info.audioURL != nil else { return nil }
    return LearnReviewCard(
      id: id, prompt: t("learn.read.qRead"), arabic: info.arabic, audio: info.audioURL, answer: latin ?? "",
      answerArabic: latin == nil ? info.arabic : nil, isReading: true)
  }
}
