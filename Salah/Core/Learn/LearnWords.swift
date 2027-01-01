import Foundation

/// Kelimeler bölümünün ders listesi (iki platformda aynı): namaz sureleri, sonra sık kelimeler.
/// Kelimeler lemma'ya göre tekilleştirilir: önceki derslerde öğretilen lemma tekrar öğretilmez.
enum LearnWordsPlan {
  struct Word: Equatable, Sendable {
    var s: Int
    var a: Int
    var w: Int
    var lemma: String
    var root: String?
    /// Sık kelimelerde yedek örnek konumlar (ilk örnek yüklenemezse).
    var alternatives: [LearnWordsData.Ref] = []
    var key: LearnWordKey { LearnWordKey(s: s, a: a, w: w) }
  }

  struct Lesson: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable {
      case prayer(group: String, part: Int, parts: Int)
      case frequent(index: Int)
    }
    var id: String
    var kind: Kind
    var words: [Word]
  }

  /// Varsayılan ders boyutları (katalog `lessonSize` vermezse).
  static let prayerLessonSize = 8
  static let frequentLessonSize = LearnCatalog.frequentLessonSize

  static func lessonID(group: String, part: Int) -> String { "w_prayer_\(group)_\(part)" }
  static func lessonID(frequent index: Int) -> String { "w_freq_\(index)" }

  /// Grubun sure numarası (`s112` -> 112, `fatiha` -> 1); Âyetü'l-Kürsî 2 sayılır ama adı ayrıdır.
  static func surah(of group: String) -> Int? {
    if group == "fatiha" { return 1 }
    if group == "ayat_kursi" { return 2 }
    if group.hasPrefix("s") { return Int(group.dropFirst()) }
    return nil
  }

  /// Katalogdaki bir Kelimeler ünitesi ve dersleri.
  struct PlanUnit: Equatable, Sendable {
    var id: String
    var source: LearnCatalogData.Source
    var lessons: [Lesson]
  }

  private static var cache: (generation: Int, units: [PlanUnit])?

  /// Güncel katalog ve içerikle üniteler (etkin anlık görüntü değişene kadar önbellekli).
  static var units: [PlanUnit] {
    let store = LearnCatalogStore.shared
    if let cache, cache.generation == store.generation { return cache.units }
    let built = plan(LearnCatalog.words, catalog: store.catalog)
    cache = (store.generation, built)
    return built
  }

  static var lessons: [Lesson] { units.flatMap(\.lessons) }

  static func build(_ data: LearnWordsData?, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog) -> [Lesson] {
    plan(data, catalog: catalog).flatMap(\.lessons)
  }

  /// Katalogun Kelimeler ünitelerinden dersleri kurar. Kelimeler lemma'ya göre tekilleştirilir: önce namaz üniteleri
  /// (katalog sırasıyla), sonra kalan sık kelimeler sırayla `fromRank...toRank` konumlarına (tekilleştirilmiş kuyruk,
  /// 1'den) göre ünitelere bölünür; sık kelime ders numaraları üniteler boyunca sürer.
  static func plan(_ data: LearnWordsData?, catalog: LearnCatalogData) -> [PlanUnit] {
    guard let data else { return [] }
    let units = catalog.units(.words)
    var taught = Set<String>()
    var prayer: [String: [Lesson]] = [:]

    for unit in units {
      guard case .wordsPrayer(let id, let size) = unit.source, let group = data.prayer.first(where: { $0.id == id }) else { continue }
      var fresh: [Word] = []
      for word in group.words {
        guard let lemma = word.lemma, !lemma.isEmpty, taught.insert(lemma).inserted else { continue }
        fresh.append(Word(s: word.s, a: word.a, w: word.w, lemma: lemma, root: word.root))
      }
      let parts = (fresh.count + size - 1) / size
      prayer[unit.id] = (0..<parts).map { part in
        let slice = Array(fresh[part * size..<min(fresh.count, (part + 1) * size)])
        return Lesson(id: lessonID(group: group.id, part: part + 1), kind: .prayer(group: group.id, part: part + 1, parts: parts), words: slice)
      }
    }

    var queue: [Word] = []
    for item in data.frequent.sorted(by: { $0.rank < $1.rank }) where !taught.contains(item.lemma) {
      taught.insert(item.lemma)
      guard let first = item.examples?.first else { continue }
      queue.append(Word(s: first.s, a: first.a, w: first.w ?? 1, lemma: item.lemma, root: item.root, alternatives: Array((item.examples ?? []).dropFirst())))
    }

    var out: [PlanUnit] = []
    var index = 1
    for unit in units {
      guard let source = unit.source else { continue }
      switch source {
      case .wordsPrayer:
        if let lessons = prayer[unit.id], !lessons.isEmpty { out.append(PlanUnit(id: unit.id, source: source, lessons: lessons)) }
      case .wordsFrequent(let from, let to, let size):
        let low = max(1, from) - 1, high = min(queue.count, to)
        guard low < high else { continue }
        var lessons: [Lesson] = []
        var start = low
        while start < high {
          lessons.append(Lesson(id: lessonID(frequent: index), kind: .frequent(index: index), words: Array(queue[start..<min(high, start + size)])))
          index += 1
          start += size
        }
        out.append(PlanUnit(id: unit.id, source: source, lessons: lessons))
      default:
        continue
      }
    }
    return out
  }

  static var order: [String] { lessons.map(\.id) }

  /// Surenin (grubun) kelimelerinden geçilen derslerde öğretilen lemma'lara düşenin oranı, 0...1. Kelime yoksa nil.
  static func coverage(group: String, passedLemmas: Set<String>, data: LearnWordsData? = LearnCatalog.words) -> Double? {
    guard let words = data?.prayer.first(where: { $0.id == group })?.words, !words.isEmpty else { return nil }
    let known = words.filter { $0.lemma.map(passedLemmas.contains) ?? false }.count
    return Double(known) / Double(words.count)
  }

  static func passedLemmas(_ lessons: [Lesson] = LearnWordsPlan.lessons, status: (String) -> LearnLessonStatus) -> Set<String> {
    Set(lessons.filter { status($0.id) == .passed }.flatMap { $0.words.map(\.lemma) })
  }
}

/// Kelimenin ayet içindeki konumu (sure, ayet, kelime sırası 1'den).
struct LearnWordKey: Hashable, Sendable, Codable {
  var s: Int
  var a: Int
  var w: Int
  var cardID: String { "w:\(s):\(a):\(w)" }

  init(s: Int, a: Int, w: Int) { (self.s, self.a, self.w) = (s, a, w) }

  init?(cardID: String) {
    let parts = cardID.split(separator: ":").map(String.init)
    guard parts.count == 4, parts[0] == "w", let s = Int(parts[1]), let a = Int(parts[2]), let w = Int(parts[3]) else { return nil }
    self.init(s: s, a: a, w: w)
  }
}

/// Kelime kaydı (`learn-quran-words` içeriği): Arapça (text_uthmani), okunuş, anlam, ses.
struct LearnWordInfo: Codable, Equatable, Sendable {
  var position: Int
  var arabic: String
  var transliteration: String?
  var meaning: String?
  /// Kelime sesi yolu (`learnwords/001_001_001.mp3`); adres = katalog `wordAudioBase` + yol. Yoksa ses düğmesi pasif.
  var audio: String?
  /// Anlam uygulama dilinde değil İngilizce geldi (kartta "EN" etiketi).
  var meaningIsEnglish = false

  var audioURL: LearnAudio? { LearnWordAudio.url(audio).map(LearnAudio.remote) }
}
