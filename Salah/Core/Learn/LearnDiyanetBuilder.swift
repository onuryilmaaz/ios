import Foundation

/// Diyanet alt dersi adımları ve tekrar kartları. Ağ yok; Tecvid ek alıştırmaları dışarıdan verilir.
///
/// Ders: `tileBoard` (içerik) + alıştırma (ses olan karolardan "Duyduğun hangisi?" soruları ve bir kaydet-karşılaştır) + (Tecvid)
/// renkli ayet ek alıştırmaları. Sesi olan karosu yeterli olmayan alt ders alıştırmasızdır, "Okundu" ile geçilir.
enum LearnDiyanetBuilder {
  static let minPool = 4
  static let maxQuestions = 8
  /// Alt ders başına en çok tekrar kartı.
  static let cardCap = 8

  // MARK: Karolar

  /// Metinde Latin harf var mı (Mushaf işaretleri gibi Arapça olmayan açıklama yazıları).
  static func hasLatin(_ text: String) -> Bool {
    text.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value < 0x250 }
  }

  /// Diyanet açıklama ve not metni parçaları: `**kalın**`, `⟦red:x⟧` altın vurgu, `⟦img:...⟧` satır içi görsel.
  enum RichSegment: Equatable, Sendable {
    case plain(String)
    case bold(String)
    case accent(String)
    case image(String)
  }

  static func richSegments(_ raw: String) -> [RichSegment] {
    guard !raw.isEmpty else { return [] }
    let pattern = #"\*\*(.+?)\*\*|⟦red:([^⟧]*)⟧|⟦img:([^⟧]*)⟧"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
      return [.plain(raw)]
    }
    let ns = raw as NSString
    let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
    var out: [RichSegment] = []
    var pos = 0
    for match in matches {
      if match.range.location > pos {
        out.append(.plain(ns.substring(with: NSRange(location: pos, length: match.range.location - pos))))
      }
      if match.range(at: 1).location != NSNotFound {
        let value = ns.substring(with: match.range(at: 1))
        if !value.isEmpty { out.append(.bold(value)) }
      } else if match.range(at: 2).location != NSNotFound {
        let value = ns.substring(with: match.range(at: 2))
        if !value.isEmpty { out.append(.accent(value)) }
      } else if match.range(at: 3).location != NSNotFound {
        if let rel = DiyanetImage.relativePath(ns.substring(with: match.range(at: 3))) {
          out.append(.image(rel))
        }
      }
      pos = match.range.location + match.range.length
    }
    if pos < ns.length {
      out.append(.plain(ns.substring(from: pos)))
    }
    return out
  }

  static func audio(_ path: String?) -> LearnAudio? {
    guard let path, !path.isEmpty else { return nil }
    return .diyanet(path)
  }

  static func tile(_ raw: DiyanetData.Tile, id: String, language: String) -> LearnTile {
    let ar = raw.ar ?? ""
    let label = LearnCatalog.text(raw.text, language: language)
    let content: LearnTile.Content
    if let image = DiyanetImage.relativePath(raw.image) {
      content = .image(image, label: label)
    } else if let label {
      content = .label(label)
    } else if ar.isEmpty {
      content = .speaker
    } else if hasLatin(ar) {
      content = .label(ar)
    } else {
      content = .arabic(ar, marked: raw.arMarked)
    }
    return LearnTile(id: id, content: content, header: raw.header ?? false, audio: audio(raw.sound))
  }

  static func verse(_ raw: DiyanetData.Verse, id: String, language: String) -> LearnTileVerse {
    let verseSound = raw.sound
    let words = raw.words ?? []
    // Kelimelerin sesi ayetin sesiyle aynıysa (ya da yoksa) ayrı dokunulmaz.
    let separate = words.count > 1 && words.contains { $0.sound != nil && $0.sound != verseSound }
    return LearnTileVerse(
      id: id, number: raw.ayetNo, arabic: raw.ar ?? "", audio: audio(verseSound),
      words: separate ? words.enumerated().map { LearnTile(id: "\(id).w\($0.offset)", content: .arabic($0.element.ar ?? "", marked: nil), header: false, audio: audio($0.element.sound)) } : [])
  }

  static func board(_ ref: DiyanetLessonRef, language: String) -> LearnTileBoardStep {
    let lesson = ref.lesson
    var groups: [LearnTileGroup] = []
    for (g, group) in (lesson.groups ?? []).enumerated() {
      let rows = (group.rows ?? []).enumerated().map { r, row in
        LearnTileRow(
          id: "g\(g).r\(r)", tiles: row.tiles.enumerated().map { tile($1, id: "g\(g).r\(r).t\($0)", language: language) }, highlighted: row.gray ?? false,
          ritmik: audio(row.ritmikSound))
      }
      groups.append(
        LearnTileGroup(
          id: "g\(g)", title: LearnCatalog.text(group.title, language: language), titleAudio: audio(group.titleSound),
          preNote: LearnCatalog.text(group.preNote, language: language), preNoteAudio: audio(group.preNoteSound),
          note: LearnCatalog.text(group.note, language: language), noteAudio: audio(group.noteSound), ritmik: audio(group.ritmik),
          reference: group.reference, rows: rows,
          verses: (group.verses ?? []).enumerated().map { verse($1, id: "g\(g).v\($0)", language: language) },
          footerVerses: (group.footerVerses ?? []).enumerated().map { verse($1, id: "g\(g).f\($0)", language: language) }))
    }
    return LearnTileBoardStep(
      id: "\(ref.id).board", title: LearnCatalog.text(lesson.title, language: language) ?? lesson.key,
      titleImage: DiyanetImage.relativePath(lesson.titleImage),
      description: LearnCatalog.text(lesson.description, language: language), descriptionAudio: audio(lesson.descriptionSound), groups: groups)
  }

  // MARK: Alıştırma

  struct Candidate: Equatable, Sendable {
    /// Alt dersteki düz karo sırası (başlık karoları dahil, 0'dan).
    var index: Int
    var arabic: String
    var sound: String
  }

  /// Sesli, Arapça, başlık olmayan karolar; aynı yazı bir kez (ilk karo).
  static func candidates(_ ref: DiyanetLessonRef) -> [Candidate] {
    var seen = Set<String>(), out: [Candidate] = []
    for (index, tile) in ref.tiles.enumerated() {
      guard tile.header != true, let sound = tile.sound, !sound.isEmpty, let ar = tile.ar, !ar.isEmpty, !hasLatin(ar), tile.text == nil else { continue }
      if seen.insert(ar).inserted { out.append(Candidate(index: index, arabic: ar, sound: sound)) }
    }
    return out
  }

  /// Yazıdaki harf sayısı (hareke ve uzatma çizgisi sayılmaz).
  static func letterCount(_ arabic: String) -> Int {
    arabic.unicodeScalars.filter { (0x0621...0x064A).contains($0.value) && $0.value != 0x0640 || (0x0671...0x06D3).contains($0.value) }.count
  }

  /// Kelime mi, tek harf ya da hece mi: şıklar aynı türden seçilir, yoksa doğru cevap biçiminden belli olur.
  static func isWord(_ arabic: String) -> Bool { letterCount(arabic) >= 3 }

  /// "Yazılışı / Okunuşu" tablolarında satırın iki karosu (düz sıra -> satır numarası): idğamda ikisi de aynı okunur, aynı soruda şık olmaz.
  static func pairRows(_ ref: DiyanetLessonRef) -> [Int: Int] {
    guard ref.tiles.contains(where: { $0.header == true && $0.text?["tr"] == "Okunuşu" }) else { return [:] }
    var out: [Int: Int] = [:], index = 0
    for (r, row) in (ref.lesson.groups ?? []).flatMap({ $0.rows ?? [] }).enumerated() {
      for tile in row.tiles {
        if tile.header != true { out[index] = r }
        index += 1
      }
    }
    return out
  }

  /// Alt ders sonu: bir kaydet-karşılaştır (ilk sesli karo) ve 4 ile 8 arası "Duyduğun hangisi?" sorusu. Yeterli sesli karo yoksa soru yok;
  /// en az bir sesli karo varsa yalnız kaydet-karşılaştır.
  static func exercise(_ ref: DiyanetLessonRef) -> [LearnStep] {
    let pool = candidates(ref)
    guard let first = pool.first else { return [] }
    var steps: [LearnStep] = [
      .listenRepeat(.init(id: "\(ref.id).rec", prompt: t("learn.rec.prompt"), arabic: first.arabic, audio: .diyanet(first.sound)))
    ]
    guard pool.count >= minPool else { return steps }
    // Bu iki derste kayıt kelimeyi değil harflerinin adlarını okur.
    let spelled = ["harfler/sekilleri", "harfler/pekistirme"].contains(ref.id)
    // Tek harfe "hangi kelime?" diye sorulmaz.
    let words = pool.filter { letterCount($0.arabic) > 1 }
    let asked = spelled && words.count >= minPool ? words : pool
    let pairs = pairRows(ref)
    var rng = LearnRandom(seed: ref.id)
    for (n, item) in asked.shuffled(using: &rng).prefix(min(maxQuestions, asked.count)).enumerated() {
      // Aynı kayda bağlı karo (harf ve adı) şık olmaz: iki doğru cevap oluşurdu.
      let others = asked.filter { $0.arabic != item.arabic && $0.sound != item.sound && (pairs[$0.index] == nil || pairs[$0.index] != pairs[item.index]) }
      let option = { (c: Candidate) in LearnChoiceOption(text: nil, arabic: c.arabic) }
      let same = others.filter { isWord($0.arabic) == isWord(item.arabic) }.map(option)
      let rest = others.filter { isWord($0.arabic) != isWord(item.arabic) }.map(option)
      if let step = LearnChoices.make(
        id: "\(ref.id).q\(n + 1)", prompt: t(spelled ? "learn.diyanet.qSpell" : "learn.diyanet.qHear"), audio: .diyanet(item.sound), autoplay: true,
        right: LearnChoiceOption(text: nil, arabic: item.arabic), primary: same, secondary: rest)
      {
        steps.append(.choice(step))
      }
    }
    return steps
  }

  // MARK: Kartlar

  static let cardPrefix = LearnSection.elifba.cardPrefix

  /// Tekrar kartı olacak karolar: sesli karolardan eşit aralıklı en çok `cardCap` tane.
  static func cardTiles(_ ref: DiyanetLessonRef) -> [Candidate] {
    let pool = candidates(ref)
    guard pool.count > cardCap else { return pool }
    return (0..<cardCap).map { pool[$0 * pool.count / cardCap] }
  }

  static func cardID(_ ref: DiyanetLessonRef, tileIndex: Int) -> String { "\(cardPrefix)\(ref.id)/\(tileIndex)" }

  static func cardIDs(_ ref: DiyanetLessonRef) -> [String] { cardTiles(ref).map { cardID(ref, tileIndex: $0.index) } }

  /// `eb:<chapter>/<lesson>/<karo sırası>`: ses + Arapça; cevap alt dersin adı.
  static func reviewCard(id: String, data: DiyanetData?, language: String = Localizer.shared.language.rawValue) -> LearnReviewCard? {
    guard id.hasPrefix(cardPrefix) else { return nil }
    let parts = id.dropFirst(cardPrefix.count).split(separator: "/").map(String.init)
    guard parts.count == 3, let index = Int(parts[2]),
      let ref = LearnDiyanetPlan.ref("\(parts[0])/\(parts[1])", section: .elifba, data: data)
    else { return nil }
    let tiles = ref.tiles
    guard tiles.indices.contains(index), let ar = tiles[index].ar, !ar.isEmpty, !hasLatin(ar) else { return nil }
    let answer = LearnCatalog.text(ref.lesson.title, language: language) ?? ref.lesson.key
    return LearnReviewCard(id: id, prompt: t("learn.diyanet.cardPrompt"), arabic: ar, audio: audio(tiles[index].sound), answer: answer, answerArabic: nil)
  }

  // MARK: Ders

  /// Alt ders. `extras` Tecvid'in renkli ayet alıştırmaları (son alt derste), `extraCards` onların `tj:` kartları.
  static func lesson(
    _ ref: DiyanetLessonRef, section: LearnSection, extras: [LearnStep] = [], extraCards: [String] = [],
    language: String = Localizer.shared.language.rawValue
  ) -> LearnLesson {
    var steps: [LearnStep] = [.tileBoard(board(ref, language: language))]
    steps += exercise(ref)
    steps += extras
    let cards = section == .elifba ? cardIDs(ref) : extraCards
    return LearnLesson(
      id: ref.id, section: section, title: LearnCatalog.text(ref.lesson.title, language: language) ?? ref.lesson.key, steps: steps, reviewCardIDs: cards)
  }

  /// Tecvid ek alıştırması: eşlenen derslerin kelimeye dokunma, seçenekli soru ve kaydet-karşılaştır adımları (bilgi adımları Diyanet'te).
  static func tajweedExtras(
    chapter: String, data: LearnTajweedData, verses: [LearnTajweedBuilder.Key: [TajweedSegment]], surahName: (Int) -> String,
    language: String = Localizer.shared.language.rawValue
  ) -> (steps: [LearnStep], cards: [String]) {
    var steps: [LearnStep] = [], cards: [String] = []
    for lesson in LearnDiyanetTajweedMap.lessons(for: chapter, data: data) {
      guard let built = LearnTajweedBuilder.lesson(lesson, data: data, verses: verses, surahName: surahName, language: language) else { continue }
      for step in built.steps {
        switch step {
        case .tapInVerse, .choice, .listenRepeat: steps.append(step)
        default: break
        }
      }
      cards += built.reviewCardIDs.filter { !cards.contains($0) }
    }
    return (steps, cards)
  }
}
