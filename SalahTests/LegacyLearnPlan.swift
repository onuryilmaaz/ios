import Foundation

@testable import Salah

/// 2026-12-01 anındaki koda yazılı Kur'an Öğren planının DONDURULMUŞ kopyası (`LearnDiyanetPlan`, `LearnDiyanetTajweedMap.table`,
/// `LearnWordsPlan`, `ReciteTargets.presets`, `LearnPath.units`). Uygulamada bu plan artık yok: müfredat katalogdan gelir.
/// Bu kopya iki iş görür: (1) katalogla kurulan yol bugünkü yolla birebir aynı mı (`LearnCatalogTests`), (2) gömülü
/// `learn-catalog.json` buradan üretilir (`ios/scripts/gen-learn-catalog.sh`). Plan DEĞİŞİRSE bu dosyayı değil kataloğu düzenle.
@MainActor
enum LegacyLearnPlan {
  struct Chapter {
    var part: String
    var chapter: String
    var lessonIDs: [String]
  }

  struct Node: Equatable {
    var id: String
    var kind: LearnPathNode.Kind
  }

  struct Unit: Equatable {
    var id: String
    var lessonIDs: [String]
    var nodes: [Node]
    var cardPrefixes: [String]
    var cardIDs: Set<String>
  }

  // MARK: Diyanet (Elif-Ba, Tecvid)

  static func chapters(_ section: LearnSection, data: DiyanetData) -> [Chapter] {
    func part(_ key: String) -> DiyanetData.Part? { data.parts.first { $0.key == key } }
    func entries(_ part: DiyanetData.Part?, where keep: (DiyanetData.Chapter) -> Bool = { _ in true }) -> [Chapter] {
      guard let part else { return [] }
      return part.chapters.sorted { ($0.order ?? 0) < ($1.order ?? 0) }.filter(keep).map { chapter in
        Chapter(
          part: part.key, chapter: chapter.key,
          lessonIDs: chapter.lessons.sorted { ($0.order ?? 0) < ($1.order ?? 0) }.map { "\(chapter.key)/\($0.key)" })
      }
    }
    switch section {
    case .elifba:
      return entries(part("on-soz-giris")) + entries(part("elifba")) + entries(part("ekler")) { $0.key == "son-soz" }
    case .tajweed:
      let tecvid = entries(part("tecvid"))
      let practice = tecvid.filter { $0.chapter == "uygulama" }
      return tecvid.filter { $0.chapter != "uygulama" } + entries(part("ekler")) { $0.key == "mushaflarda-yer-alan-isaretler" } + practice
    case .words, .recite:
      return []
    }
  }

  /// `LearnDiyanetTajweedMap.table` (ders grubu -> ek alıştırmalar; `rules` doluysa yalnız o kurallar).
  static let tajweedTable: [String: [LearnCatalogData.TajweedExtra]] = [
    "lafzatullahin-lami": [.init(lesson: "tajweed_lafzatullah")],
    "meddi-tabii-muttasil-munfasil": [
      .init(lesson: "tajweed_madd_tabii"), .init(lesson: "tajweed_madd_types", rules: ["madd_muttasil", "madd_munfasil"]),
    ],
    "meddi-lazim-ariz-lin": [.init(lesson: "tajweed_madd_types", rules: ["madd_lazim", "madd_arid"])],
    "idgami-meal-gunne": [.init(lesson: "tajweed_idgham", rules: ["idgham_ghunnah"])],
    "idgami-bila-gunne": [.init(lesson: "tajweed_idgham", rules: ["idgham_bila_ghunnah"])],
    "iklab-ihfai-sefevviyye": [.init(lesson: "tajweed_iqlab"), .init(lesson: "tajweed_mim_sakin", rules: ["ikhfa_shafawi"])],
    "ihfa-izhar": [.init(lesson: "tajweed_ikhfa"), .init(lesson: "tajweed_izhar")],
    "kalkale": [.init(lesson: "tajweed_qalqalah")],
    "idgami-misleyn-meal-gunne": [.init(lesson: "tajweed_ghunnah"), .init(lesson: "tajweed_mim_sakin", rules: ["idgham_shafawi"])],
  ]

  // MARK: Kelimeler

  static let prayerOrder = ["fatiha", "s112", "s113", "s114", "s103", "s108", "s110", "s111", "s106", "s105", "s107", "s109", "ayat_kursi"]
  static let prayerLessonSize = 8
  static let frequentLessonSize = 10
  static let frequentUnitSize = 5

  static func wordLessons(_ data: LearnWordsData) -> [LearnWordsPlan.Lesson] {
    var taught = Set<String>()
    var out: [LearnWordsPlan.Lesson] = []

    let groups = data.prayer.sorted { (prayerOrder.firstIndex(of: $0.id) ?? Int.max) < (prayerOrder.firstIndex(of: $1.id) ?? Int.max) }
    for group in groups {
      var fresh: [LearnWordsPlan.Word] = []
      for word in group.words {
        guard let lemma = word.lemma, !lemma.isEmpty, taught.insert(lemma).inserted else { continue }
        fresh.append(LearnWordsPlan.Word(s: word.s, a: word.a, w: word.w, lemma: lemma, root: word.root))
      }
      let parts = (fresh.count + prayerLessonSize - 1) / prayerLessonSize
      for part in 0..<parts {
        let slice = Array(fresh[part * prayerLessonSize..<min(fresh.count, (part + 1) * prayerLessonSize)])
        out.append(
          LearnWordsPlan.Lesson(id: "w_prayer_\(group.id)_\(part + 1)", kind: .prayer(group: group.id, part: part + 1, parts: parts), words: slice))
      }
    }

    var queue: [LearnWordsPlan.Word] = []
    for item in data.frequent.sorted(by: { $0.rank < $1.rank }) where !taught.contains(item.lemma) {
      taught.insert(item.lemma)
      guard let first = item.examples?.first else { continue }
      queue.append(
        LearnWordsPlan.Word(s: first.s, a: first.a, w: first.w ?? 1, lemma: item.lemma, root: item.root, alternatives: Array((item.examples ?? []).dropFirst())))
    }
    var index = 1
    var start = 0
    while start < queue.count {
      let slice = Array(queue[start..<min(queue.count, start + frequentLessonSize)])
      out.append(LearnWordsPlan.Lesson(id: "w_freq_\(index)", kind: .frequent(index: index), words: slice))
      index += 1
      start += frequentLessonSize
    }
    return out
  }

  // MARK: Dinlet

  static let presets: [TopicRef] =
    (1...7).map { TopicRef(s: 1, a: $0) } + [
      TopicRef(s: 112, a: 1, to: 4), TopicRef(s: 113, a: 1, to: 5), TopicRef(s: 114, a: 1, to: 6), TopicRef(s: 108, a: 1, to: 3),
      TopicRef(s: 103, a: 1, to: 3), TopicRef(s: 2, a: 255),
    ]

  static var reciteSets: [[TopicRef]] {
    let fatiha = presets.filter { $0.s == 1 }
    return [fatiha] + presets.filter { $0.s != 1 }.map { [$0] }
  }

  // MARK: Yol (LearnPath.units)

  static func units(_ section: LearnSection, diyanet: DiyanetData, words: LearnWordsData) -> [Unit] {
    func review(_ unitID: String) -> Node { Node(id: "\(section.rawValue):\(unitID):review", kind: .review) }
    switch section {
    case .elifba, .tajweed:
      return chapters(section, data: diyanet).map { entry in
        var nodes = entry.lessonIDs.map { Node(id: "\(section.rawValue):\($0)", kind: .lesson($0)) }
        nodes.append(review(entry.chapter))
        let prefixes =
          section == .elifba ? ["\(section.cardPrefix)\(entry.chapter)/"] : (tajweedTable[entry.chapter] ?? []).map { "tj:\($0.lesson):" }
        return Unit(id: "\(section.rawValue):\(entry.chapter)", lessonIDs: entry.lessonIDs, nodes: nodes, cardPrefixes: prefixes, cardIDs: [])
      }
    case .words:
      let lessons = wordLessons(words)
      var units: [Unit] = []
      var seen: [String] = []
      func make(id: String, plans: [LearnWordsPlan.Lesson]) -> Unit {
        var nodes = plans.map { Node(id: "words:\($0.id)", kind: .lesson($0.id)) }
        nodes.append(review(id))
        return Unit(
          id: "words:\(id)", lessonIDs: plans.map(\.id), nodes: nodes, cardPrefixes: [], cardIDs: Set(plans.flatMap { $0.words.map { $0.key.cardID } }))
      }
      for lesson in lessons {
        guard case .prayer(let group, _, _) = lesson.kind, !seen.contains(group) else { continue }
        seen.append(group)
        let plans = lessons.filter { if case .prayer(let g, _, _) = $0.kind { g == group } else { false } }
        units.append(make(id: group, plans: plans))
      }
      let frequent = lessons.filter { if case .frequent = $0.kind { true } else { false } }
      var chunk = 0
      while chunk * frequentUnitSize < frequent.count {
        let plans = Array(frequent[(chunk * frequentUnitSize)..<min(frequent.count, (chunk + 1) * frequentUnitSize)])
        units.append(make(id: "frequent\(chunk + 1)", plans: plans))
        chunk += 1
      }
      return units
    case .recite:
      var nodes = reciteSets.map { Node(id: "recite:\($0[0].id)", kind: .verses($0)) }
      nodes.append(Node(id: "recite:pick", kind: .pick))
      return [Unit(id: "recite:ready", lessonIDs: [], nodes: nodes, cardPrefixes: [], cardIDs: [])]
    }
  }

  // MARK: Katalog üretimi

  static let catalogVersion = 2
  static let wordAudioBase = "https://salah-app.com/audio/"
  static let catalogUpdatedAt = "2026-12-01T00:00:00Z"

  /// Bugünkü planın katalog karşılığı (`GET /learn/catalog` `data` nesnesi). Hepsi `free` ve `published`.
  static func makeCatalog(bundle: Bundle = .main) throws -> LearnCatalogData {
    guard let diyanet: DiyanetData = LearnCatalog.load(DiyanetData.self, "diyanet-elifba", bundle: bundle),
      let words: LearnWordsData = LearnCatalog.load(LearnWordsData.self, "learn-words", bundle: bundle)
    else { throw CocoaError(.fileReadCorruptFile) }
    typealias Catalog = LearnCatalogData

    func diyanetCourse(_ section: LearnSection, order: Int) -> Catalog.Course {
      let units = chapters(section, data: diyanet).enumerated().map { index, entry in
        Catalog.Unit(
          id: "\(section.rawValue):\(entry.chapter)", order: index + 1,
          source: .diyanet(chapter: "\(entry.part)/\(entry.chapter)", tajweed: section == .tajweed ? (tajweedTable[entry.chapter] ?? []) : []),
          lessons: entry.lessonIDs.map { Catalog.LessonEntry(id: $0) }, lessonIds: entry.lessonIDs)
      }
      return Catalog.Course(id: section.rawValue, order: order, units: units)
    }

    let wordLessonList = wordLessons(words)
    var wordUnits: [Catalog.Unit] = []
    var queuePosition = 1
    for unit in units(.words, diyanet: diyanet, words: words) {
      let plans = wordLessonList.filter { unit.lessonIDs.contains($0.id) }
      let source: Catalog.Source
      if let first = plans.first, case .prayer(let group, _, _) = first.kind {
        source = .wordsPrayer(group: group, lessonSize: prayerLessonSize)
      } else {
        let count = plans.reduce(0) { $0 + $1.words.count }
        source = .wordsFrequent(fromRank: queuePosition, toRank: queuePosition + count - 1, lessonSize: frequentLessonSize)
        queuePosition += count
      }
      wordUnits.append(Catalog.Unit(id: unit.id, order: wordUnits.count + 1, source: source, lessons: unit.lessonIDs.map { Catalog.LessonEntry(id: $0) }, lessonIds: unit.lessonIDs))
    }

    let recite = Catalog.Unit(
      id: "recite:ready", order: 1, source: .recite(presets: presets.map { Catalog.Preset(s: $0.s, a: $0.a, to: $0.to) }, pick: true), lessonIds: [])

    var content: [String: Catalog.ContentInfo] = [:]
    for key in LearnContentKey.all {
      guard let url = bundle.url(forResource: key, withExtension: "json"), let sha = ReciteModelStore.sha256(of: url),
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
      else { throw CocoaError(.fileReadNoSuchFile) }
      content[key] = Catalog.ContentInfo(version: 1, sha256: sha, size: size)
    }
    guard let packs = LearnCatalog.load(DiyanetPacksFile.self, "diyanet-packs", bundle: bundle)?.packs else { throw CocoaError(.fileReadCorruptFile) }

    return Catalog(
      version: catalogVersion, updatedAt: catalogUpdatedAt,
      courses: [
        diyanetCourse(.elifba, order: 1), diyanetCourse(.tajweed, order: 2),
        Catalog.Course(id: LearnSection.words.rawValue, order: 3, units: wordUnits),
        Catalog.Course(id: LearnSection.recite.rawValue, order: 4, units: [recite]),
      ],
      content: content, packs: packs,
      reciteModel: Catalog.ModelInfo(url: ReciteModel.url.absoluteString, size: ReciteModel.sizeBytes, sha256: ReciteModel.sha256),
      wordAudioBase: wordAudioBase)
  }

  static func encode(_ catalog: LearnCatalogData) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(catalog) + Data("\n".utf8)
  }
}
