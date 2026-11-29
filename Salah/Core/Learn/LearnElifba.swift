import Foundation

/// Elif-Ba bölümünün ders listesi: `elifba.json` ünite sırası (8 ünite, 29 ders). Kilit sırası bu düzdür.
enum LearnElifbaPlan {
  struct Entry: Equatable, Sendable {
    var unit: String
    var lessonID: String
  }

  static func entries(_ data: LearnElifbaData?) -> [Entry] {
    (data?.units ?? []).flatMap { unit in unit.lessons.map { Entry(unit: unit.id, lessonID: $0.id) } }
  }

  static var order: [String] { entries(LearnCatalog.elifba).map(\.lessonID) }

  /// Bütün derslerdeki toplam soru sayısı (ders başına `count`); iki platformda aynı olmalı.
  static func questionCount(_ data: LearnElifbaData?) -> Int {
    (data?.units ?? []).reduce(0) { $0 + $1.lessons.reduce(0) { $0 + ($1.count ?? 0) } }
  }
}

/// Android `ElifbaLessons` ile aynı rastgelelik: FNV-1a tohum, SplitMix64, Fisher-Yates (sondan başa). Sıra farklılaşırsa iki platform farklı soru üretir.
struct ElifbaRandom {
  var state: UInt64

  init(seed text: String) {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    state = hash
  }

  mutating func next() -> UInt64 {
    state = state &+ 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  mutating func int(_ upper: Int) -> Int { upper <= 1 ? 0 : Int(next() % UInt64(upper)) }

  mutating func shuffle<T>(_ items: [T]) -> [T] {
    var a = items
    guard a.count > 1 else { return a }
    for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, int(i + 1)) }
    return a
  }
}

/// Karıştırılan sesli harfler (Android `confusable` ile aynı gruplar): benzer olanlar çeldiricide önde. Bir harf yalnız bir grupta.
enum LearnElifbaSimilar {
  static let groups: [[String]] = [
    ["ha", "he"], ["te", "ti"], ["sin", "sad", "se"], ["zel", "ze", "zi"], ["kef", "kaf"], ["elif", "ayn"], ["dal", "dad"],
  ]

  static let table: [String: Set<String>] = {
    var out: [String: Set<String>] = [:]
    for group in groups { for letter in group { out[letter] = Set(group) } }
    return out
  }()

  /// Android `similar(a, b)`: b, a'nın grubundaysa (a'nın kendisi de grupta).
  static func similar(_ a: String?, _ b: String?) -> Bool {
    guard let a, let b else { return false }
    return table[a]?.contains(b) ?? false
  }

  /// Gruptaki diğer harfler.
  static func similar(to letter: String) -> [String] { (groups.first { $0.contains(letter) } ?? []).filter { $0 != letter } }
}

/// Elif-Ba ders adımları: Android `ElifbaLessons.build` ile aynı algoritma (aynı tohum, aynı rastgelelik sırası, aynı havuzlar).
/// Ağ yok; ses dosyasının pakette olup olmadığı dışarıdan verilir.
enum LearnElifbaBuilder {
  static let options = 4
  /// Dersin tekrar kartı olacak en çok yeni öğe.
  static let cardCap = 10

  /// Öğe türü ön eki: `l` harf, `f` şekil, `s` hece, `m` med, `t` tenvin, `c` cezm, `d` şedde, `w` kelime.
  static func prefix(_ key: String) -> String { String(key.prefix(1)) }

  /// Öğenin harf kimliği (`l.be`, `f.be.i`, `s.be.a` -> `be`); kelimede nil.
  static func letter(of key: String, item: LearnElifbaData.Item?) -> String? {
    if let l = item?.letter { return l }
    let parts = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    return parts.count >= 2 && ["l", "f", "s", "m", "t", "c", "d"].contains(parts[0]) ? parts[1] : nil
  }

  /// Okunuş: `r[dil]`, yoksa `r[yedek]`; Arapça arayüzde yalnız Arapça `r` (harf adları), yoksa nil.
  static func reading(_ item: LearnElifbaData.Item?, language: String, fallback: String = "en") -> String? {
    guard let r = item?.r else { return nil }
    if let value = r[language], !value.isEmpty { return value }
    if language == "ar" { return nil }
    if let value = r[fallback], !value.isEmpty { return value }
    return nil
  }

  /// Ses: harf ve hece klibi pakette (`elifba/...`), kelime sesi quran.com'dan. Dosya yoksa nil (dinle düğmesi gizlenir).
  static func audio(_ item: LearnElifbaData.Item?, present: (String) -> Bool) -> LearnAudio? {
    guard let path = item?.audio, !path.isEmpty else { return nil }
    if path.hasPrefix("wbw/") || path.hasPrefix("http") {
      return URL(string: path.hasPrefix("http") ? path : LearnWordSource.audioBase + path).map(LearnAudio.remote)
    }
    return present(path) ? .local(path) : nil
  }

  /// Paketteki dosya var mı (varsayılan denetleyici).
  static let bundlePresent: (String) -> Bool = { LearnAudio.local($0).localURL != nil }

  enum QuestionKind: String, Sendable { case hear, read, glyph }

  static func kinds(for lessonKind: String?) -> [QuestionKind] { lessonKind == "forms" ? [.glyph, .hear] : [.hear, .read] }

  static func title(_ lessonID: String) -> String { t("elifba.lesson.\(lessonID)") }

  /// Öğe sözlüğünün dosyadaki sırası (Android `items.keys` ile aynı); sıra bilinmiyorsa alfabetik.
  static func orderedKeys(_ data: LearnElifbaData) -> [String] { data.itemOrder ?? data.items.keys.sorted() }

  static func lessons(_ data: LearnElifbaData) -> [LearnElifbaData.Lesson] { data.units.flatMap(\.lessons) }

  /// Seçenek havuzu: dersin öğeleri ve aynı ünitedeki önceki derslerin öğeleri (tekrarsız, var olanlar).
  static func pool(_ data: LearnElifbaData, lesson: LearnElifbaData.Lesson, unit: LearnElifbaData.Unit?) -> [String] {
    var keys = lesson.items ?? []
    if let unit {
      for other in unit.lessons {
        if other.id == lesson.id { break }
        keys += other.items ?? []
      }
    }
    var seen = Set<String>()
    return keys.filter { data.items[$0] != nil && seen.insert($0).inserted }
  }

  // MARK: Kartlar

  /// Ders sırasıyla, ders başına tekrar kartı olacak öğe kimlikleri (`eb:` öneksiz): ders tanıtımı (yoksa dersin öğeleri),
  /// önceki derslerde kart olanlar atlanır, en çok `cardCap`.
  static func cardKeys(_ data: LearnElifbaData) -> [String: [String]] {
    var seen = Set<String>()
    var out: [String: [String]] = [:]
    for lesson in lessons(data) {
      let base = (lesson.intro ?? []).isEmpty ? (lesson.items ?? []) : (lesson.intro ?? [])
      let fresh = Array(base.filter { data.items[$0] != nil && !seen.contains($0) }.prefix(cardCap))
      seen.formUnion(fresh)
      out[lesson.id] = fresh
    }
    return out
  }

  static func cardIDs(_ data: LearnElifbaData, lessonID: String) -> [String] {
    (cardKeys(data)[lessonID] ?? []).map { LearnSection.elifba.cardPrefix + $0 }
  }

  // MARK: Ders

  static func lesson(
    id lessonID: String, data: LearnElifbaData, language: String = Localizer.shared.language.rawValue,
    present: (String) -> Bool = bundlePresent
  ) -> LearnLesson? {
    guard let unit = data.units.first(where: { $0.lessons.contains { $0.id == lessonID } }),
      let lesson = unit.lessons.first(where: { $0.id == lessonID })
    else { return nil }
    let fallback = data.meta?.readingFallback ?? "en"
    func item(_ key: String) -> LearnElifbaData.Item { data.items[key]! }
    func read(_ key: String) -> String? { reading(data.items[key], language: language, fallback: fallback) }
    func clip(_ key: String) -> LearnAudio? { audio(data.items[key], present: present) }

    let keys = (lesson.items ?? []).filter { data.items[$0] != nil }
    guard !keys.isEmpty else { return nil }
    let intro = (lesson.intro ?? []).filter { data.items[$0] != nil }
    var steps: [LearnStep] = []

    // 1. Ders notu.
    var example: String?
    if case .string(let text)? = lesson.example { example = text }
    steps.append(.info(.init(id: "\(lesson.id).tip", title: title(lesson.id), text: lesson.tip.map { t("elifba.tip.\($0)") } ?? "", arabic: example, audio: nil)))

    // 2. Tanıtım: her yeni harf (şekiller, mahreç ve örnek kelime ile); kelime derslerinde her kelime.
    for key in intro {
      let it = item(key)
      var step = LearnInfoStep(id: "\(lesson.id).i.\(key)", title: read(key) ?? "", text: "", arabic: it.ar, audio: clip(key), badge: t("elifba.newLetter"), arabicSize: 84)
      if let forms = it.forms, forms.count >= 4 { step.forms = Array(forms.prefix(4)) }
      if let group = it.makhraj, let point = it.point { step.makhraj = LearnMakhraj(group: group, point: point) }
      if let exampleKey = it.example, let word = data.items[exampleKey] {
        step.example = LearnExampleWord(arabic: word.ar ?? "", reading: read(exampleKey), ref: word.ref, audio: clip(exampleKey))
      }
      steps.append(.info(step))
    }
    if lesson.kind == "words" {
      for key in keys {
        let it = item(key)
        steps.append(.info(.init(
          id: "\(lesson.id).w.\(key)", title: read(key) ?? "", text: it.ref.map { t("elifba.example.ref", ["ref": $0]) } ?? "", arabic: it.ar, audio: clip(key), arabicSize: 44)))
      }
    }

    // 3. Dinle, kaydet, karşılaştır: tanıtımdan sonra, ilk tanıtılan (yoksa ilk) öğe.
    let first = intro.first ?? keys[0]
    steps.append(.listenRepeat(.init(id: "\(lesson.id).rec", prompt: t("learn.rec.prompt"), arabic: item(first).ar ?? "", audio: clip(first))))

    // 4. Sorular (Android ile aynı tohum ve rastgelelik sırası).
    var rnd = ElifbaRandom(seed: "\(lesson.id)|0")
    let near = pool(data, lesson: lesson, unit: unit)
    let order = kinds(for: lesson.kind)
    var offsets: [String: Int] = [:]
    for key in keys { offsets[key] = rnd.int(order.count) }

    func hearable(_ k: String) -> Bool { clip(k) != nil }
    func readable(_ k: String) -> Bool { read(k) != nil }
    func letterName(_ letter: String?) -> String? { letter.flatMap { data.items["l.\($0)"] }.flatMap { reading($0, language: language, fallback: fallback) } }
    func glyphable(_ k: String) -> Bool { letterName(item(k).letter) != nil }
    func can(_ kind: QuestionKind, _ k: String) -> Bool {
      switch kind {
      case .hear: hearable(k)
      case .read: readable(k)
      case .glyph: glyphable(k)
      }
    }

    let count = lesson.count ?? 0
    var plan: [(key: String, kind: QuestionKind)] = []
    var round = 0
    while plan.count < count, round < 20 {
      var shuffled = rnd.shuffle(keys)
      if let last = plan.last?.key, shuffled.count > 1, shuffled[0] == last { shuffled.swapAt(0, 1) }
      for key in shuffled {
        if plan.count >= count { break }
        let start = ((offsets[key] ?? 0) + round) % order.count
        let kind = (0..<order.count).map { order[(start + $0) % order.count] }.first { can($0, key) }
        if let kind { plan.append((key, kind)) }
      }
      round += 1
    }

    let all = orderedKeys(data)
    /// `correct` dışında, imzası farklı en çok `options - 1` aday; benzer sesli harfler önde, yakın havuz uzaktan önce.
    func distractors(_ correct: String, signature: (String) -> String?, pools: [[String]]) -> [String]? {
      guard let own = signature(correct) else { return nil }
      var used: Set<String> = [own]
      let letter = Self.letter(of: correct, item: data.items[correct])
      var out: [String] = []
      for pool in pools {
        let shuffled = rnd.shuffle(pool.filter { $0 != correct })
        let isSimilar: (String) -> Bool = { LearnElifbaSimilar.similar(letter, Self.letter(of: $0, item: data.items[$0])) }
        let ranked = shuffled.filter(isSimilar) + shuffled.filter { !isSimilar($0) }
        for c in ranked {
          if out.count >= options - 1 { break }
          guard let sig = signature(c), used.insert(sig).inserted else { continue }
          out.append(c)
        }
      }
      return out.isEmpty ? nil : out
    }

    var n = 0
    for (key, kind) in plan {
      let cur = item(key)
      let prefixKey = key.split(separator: ".", omittingEmptySubsequences: false).first.map(String.init) ?? key
      let far = all.filter { $0.hasPrefix(prefixKey + ".") }
      let id = "\(lesson.id).q\(n + 1).\(kind.rawValue)"
      var step: LearnChoiceStep?
      switch kind {
      case .hear:
        if let d = distractors(key, signature: { item($0).ar }, pools: [near, far]) {
          let shuffled = rnd.shuffle([key] + d)
          step = LearnChoiceStep(
            id: id, prompt: t("elifba.q.hear"), arabic: nil, audio: clip(key), options: shuffled.map { .init(text: nil, arabic: item($0).ar) },
            correct: shuffled.firstIndex(of: key) ?? 0, autoplay: true)
        }
      case .read:
        if let d = distractors(key, signature: { read($0) }, pools: [near, far]) {
          let shuffled = rnd.shuffle([key] + d)
          step = LearnChoiceStep(
            id: id, prompt: t(key.hasPrefix("l.") ? "elifba.q.letterName" : "elifba.q.read"), arabic: cur.ar, audio: nil,
            options: shuffled.map { .init(text: read($0), arabic: nil) }, correct: shuffled.firstIndex(of: key) ?? 0)
        }
      case .glyph:
        // Şekil: seçenekler harf adları; çeldirici harfler şekillerin harfleri, yetmezse bütün harfler.
        if let correctLetter = cur.letter, data.items["l.\(correctLetter)"] != nil {
          let lk = "l.\(correctLetter)"
          var seenLetters = Set<String>()
          let nearLetters = near.compactMap { item($0).letter.map { "l.\($0)" } }.filter { data.items[$0] != nil && seenLetters.insert($0).inserted }
          let allLetters = all.filter { $0.hasPrefix("l.") }
          if let d = distractors(lk, signature: { read($0) }, pools: [nearLetters, allLetters]) {
            let shuffled = rnd.shuffle([lk] + d)
            step = LearnChoiceStep(
              id: id, prompt: t("elifba.q.formName"), arabic: cur.ar, audio: nil, options: shuffled.map { .init(text: read($0), arabic: nil) },
              correct: shuffled.firstIndex(of: lk) ?? 0)
          }
        }
      }
      if let step { steps.append(.choice(step)); n += 1 }
    }

    return LearnLesson(
      id: lesson.id, section: .elifba, title: title(lesson.id), steps: steps,
      reviewCardIDs: (cardKeys(data)[lesson.id] ?? []).map { LearnSection.elifba.cardPrefix + $0 })
  }

  // MARK: Tekrar kartı

  /// `eb:<öğe-id>`: ses + Arapça; cevap okunuş, yoksa harfin adı, yoksa ayet kaynağı (Android ile aynı).
  static func reviewCard(
    id: String, data: LearnElifbaData, language: String = Localizer.shared.language.rawValue, present: (String) -> Bool = bundlePresent
  ) -> LearnReviewCard? {
    guard id.hasPrefix(LearnSection.elifba.cardPrefix) else { return nil }
    let key = String(id.dropFirst(LearnSection.elifba.cardPrefix.count))
    guard let item = data.items[key], let ar = item.ar else { return nil }
    let fallback = data.meta?.readingFallback ?? "en"
    let answer = reading(item, language: language, fallback: fallback)
      ?? letter(of: key, item: item).flatMap { data.items["l.\($0)"] }.flatMap { reading($0, language: language, fallback: fallback) }
      ?? item.ref
    guard let answer else { return nil }
    let prompt = key.hasPrefix("l.") ? t("elifba.q.letterName") : t("elifba.q.read")
    return LearnReviewCard(id: id, prompt: prompt, arabic: ar, audio: audio(item, present: present), answer: answer, answerArabic: nil)
  }
}
