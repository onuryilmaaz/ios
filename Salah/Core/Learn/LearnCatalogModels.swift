import Foundation

// Kur'an Öğren içerik kataloğu (sözleşme: .orkestra/learn-api.md). `GET /learn/catalog` yanıtının `data` nesnesi.
// Gömülü kopya: Resources/learn-catalog.json (ios/scripts/gen-learn-catalog.sh üretir). Çözücü hoşgörülüdür:
// bilinmeyen kaynak türü olan ünite atlanır, `published: false` olanlar gösterilmez, bozuk öğe diğerlerini düşürmez.

/// Kurs, ünite ya da ders erişimi. Bilinmeyen değer `premium` sayılır (eski sürüm yeni katmanı açmasın).
enum LearnAccess: String, Codable, Equatable, Sendable {
  case free, premium

  init(from decoder: Decoder) throws {
    let raw = try decoder.singleValueContainer().decode(String.self)
    self = LearnAccess(rawValue: raw) ?? .premium
  }
}

/// Kilit hesabı: `locked = access == premium && premiumEnforced && !userIsPremium`; sunucu `locked` gönderirse o geçerlidir.
enum LearnAccessRule {
  static func isLocked(access: LearnAccess, serverLocked: Bool? = nil, enforced: Bool, isPremium: Bool) -> Bool {
    if let serverLocked { return serverLocked }
    return access == .premium && enforced && !isPremium
  }
}

enum LearnPremiumState {
  static var enforced: Bool {
    guard let plus = AppControlStore.shared.snapshot.plus, plus.learnPremium == true else { return false }
    return plus.audience == "pilot" || (plus.audience == "admin" && AuthStore.shared.user?.roles?.contains("admin") == true)
  }
  static var isPremium: Bool {
    guard let access = AppControlStore.shared.plusAccess else { return false }
    return access.id == AuthStore.shared.user?.id && access.until > Date()
  }
}

/// Katalog belgesi. Ad çakışmasın diye `LearnCatalog` (veri dosyası yükleyici) ayrıdır.
struct LearnCatalogData: Codable, Equatable, Sendable {
  struct LessonEntry: Codable, Equatable, Sendable {
    var id: String
    var access: LearnAccess = .free
    var locked: Bool?

    init(id: String, access: LearnAccess = .free, locked: Bool? = nil) {
      self.id = id
      self.access = access
      self.locked = locked
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      access = (try? c.decodeIfPresent(LearnAccess.self, forKey: .access)) ?? .free
      locked = try? c.decodeIfPresent(Bool.self, forKey: .locked)
    }
  }

  /// Tecvid ünitesine eklenen renkli ayet alıştırması (`learn-tajweed.json` ders kimliği; `rules` doluysa yalnız o kurallar).
  struct TajweedExtra: Codable, Equatable, Sendable {
    var lesson: String
    var rules: [String]?
  }

  struct Preset: Codable, Equatable, Sendable {
    var s: Int
    var a: Int
    var to: Int?

    var topic: TopicRef { TopicRef(s: s, a: a, to: to) }
  }

  /// Ünitenin ders kaynağı. Bilinmeyen tür çözülemez (`init(from:)` fırlatır), ünite atlanır.
  enum Source: Equatable, Sendable {
    case diyanet(chapter: String, tajweed: [TajweedExtra])
    case wordsPrayer(group: String, lessonSize: Int)
    case wordsFrequent(fromRank: Int, toRank: Int, lessonSize: Int)
    case recite(presets: [Preset], pick: Bool)

    /// `<part>/<chapter>` içindeki Diyanet ders grubu (chapter) anahtarı.
    var chapterKey: String? {
      if case .diyanet(let chapter, _) = self { return chapter.split(separator: "/").last.map(String.init) }
      return nil
    }
  }

  struct Unit: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var order: Int
    var access: LearnAccess
    var published: Bool
    var source: Source?
    var lessons: [LessonEntry]
    /// Salt okunur: ünitenin bugünkü ders kimlikleri, sırayla (istemci dersleri kaynaktan kurar, bu liste bilgi içindir).
    var lessonIds: [String]?
    var locked: Bool?

    init(id: String, order: Int, access: LearnAccess = .free, published: Bool = true, source: Source?, lessons: [LessonEntry] = [], lessonIds: [String]? = nil, locked: Bool? = nil) {
      self.id = id
      self.order = order
      self.access = access
      self.published = published
      self.source = source
      self.lessons = lessons
      self.lessonIds = lessonIds
      self.locked = locked
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
      access = (try? c.decodeIfPresent(LearnAccess.self, forKey: .access)) ?? .free
      published = (try? c.decodeIfPresent(Bool.self, forKey: .published)) ?? true
      lessonIds = try? c.decodeIfPresent([String].self, forKey: .lessonIds)
      source = try? c.decodeIfPresent(Source.self, forKey: .source)
      lessons = (try? c.decodeIfPresent(LearnLossy<LessonEntry>.self, forKey: .lessons))?.items ?? []
      locked = try? c.decodeIfPresent(Bool.self, forKey: .locked)
    }

    /// Ders erişimi girdisi (yoksa ünitenin erişimi geçerli).
    func entry(for lessonID: String) -> LessonEntry? { lessons.first { $0.id == lessonID } }
  }

  struct Course: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var order: Int
    var access: LearnAccess
    var published: Bool
    var units: [Unit]
    var locked: Bool?

    init(id: String, order: Int, access: LearnAccess = .free, published: Bool = true, units: [Unit], locked: Bool? = nil) {
      self.id = id
      self.order = order
      self.access = access
      self.published = published
      self.units = units
      self.locked = locked
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
      access = (try? c.decodeIfPresent(LearnAccess.self, forKey: .access)) ?? .free
      published = (try? c.decodeIfPresent(Bool.self, forKey: .published)) ?? true
      units = (try? c.decodeIfPresent(LearnLossy<Unit>.self, forKey: .units))?.items ?? []
      locked = try? c.decodeIfPresent(Bool.self, forKey: .locked)
    }

    /// Gösterilecek üniteler: yayımlanmış ve kaynağı bilinen, `order` sırasıyla.
    var visibleUnits: [Unit] {
      units.enumerated().filter { $0.element.published && $0.element.source != nil }
        .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
    }
  }

  struct ContentInfo: Codable, Equatable, Sendable {
    var version: Int?
    var sha256: String
    var size: Int?
  }

  struct ModelInfo: Codable, Equatable, Sendable {
    var url: String
    var size: Int64
    var sha256: String
  }

  var version: Int
  var updatedAt: String?
  var courses: [Course]
  var content: [String: ContentInfo]
  var packs: [String: DiyanetPackInfo]
  var reciteModel: ModelInfo?
  /// Kelime seslerinin taban adresi; ses adresi = taban + kelimenin `audio` yolu. Yoksa kelime sesi kapalı.
  var wordAudioBase: String?

  init(version: Int, updatedAt: String? = nil, courses: [Course], content: [String: ContentInfo] = [:], packs: [String: DiyanetPackInfo] = [:], reciteModel: ModelInfo? = nil, wordAudioBase: String? = nil) {
    self.version = version
    self.updatedAt = updatedAt
    self.courses = courses
    self.content = content
    self.packs = packs
    self.reciteModel = reciteModel
    self.wordAudioBase = wordAudioBase
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .version)
    updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
    courses = (try? c.decodeIfPresent(LearnLossy<Course>.self, forKey: .courses))?.items ?? []
    content = (try? c.decodeIfPresent(LearnLossyMap<ContentInfo>.self, forKey: .content))?.items ?? [:]
    packs = (try? c.decodeIfPresent(LearnLossyMap<DiyanetPackInfo>.self, forKey: .packs))?.items ?? [:]
    reciteModel = try? c.decodeIfPresent(ModelInfo.self, forKey: .reciteModel)
    wordAudioBase = try? c.decodeIfPresent(String.self, forKey: .wordAudioBase)
  }

  /// Yayımlanmış kurslar, `order` sırasıyla.
  var visibleCourses: [Course] {
    courses.enumerated().filter { $0.element.published }.sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element)
  }

  func course(_ id: String) -> Course? { visibleCourses.first { $0.id == id } }
  func course(_ section: LearnSection) -> Course? { course(section.rawValue) }

  /// Bölümün gösterilecek üniteleri (yayımlanmamış kurs ya da ünite yok sayılır).
  func units(_ section: LearnSection) -> [Unit] { course(section)?.visibleUnits ?? [] }

  /// Bölümün tecvid eşleme tablosu (Diyanet ders grubu anahtarı -> ek alıştırmalar).
  var tajweedTable: [String: [TajweedExtra]] {
    var out: [String: [TajweedExtra]] = [:]
    for unit in units(.tajweed) {
      if case .diyanet(_, let extras) = unit.source, let key = unit.source?.chapterKey, !extras.isEmpty { out[key] = extras }
    }
    return out
  }

  // MARK: Kilit

  /// Kurs, ünite ve ders kilidi. Üst düzey kilit alt düzeyi de kilitler; ders girdisi yoksa ünite erişimi geçerli.
  func isLocked(course courseID: String, unit unitID: String? = nil, lesson lessonID: String? = nil, enforced: Bool = LearnPremiumState.enforced, isPremium: Bool = LearnPremiumState.isPremium) -> Bool {
    guard let course = courses.first(where: { $0.id == courseID }) else { return false }
    if LearnAccessRule.isLocked(access: course.access, serverLocked: course.locked, enforced: enforced, isPremium: isPremium) { return true }
    guard let unitID, let unit = course.units.first(where: { $0.id == unitID }) else { return false }
    if LearnAccessRule.isLocked(access: unit.access, serverLocked: unit.locked, enforced: enforced, isPremium: isPremium) { return true }
    guard let lessonID, let entry = unit.entry(for: lessonID) else { return false }
    return LearnAccessRule.isLocked(access: entry.access, serverLocked: entry.locked, enforced: enforced, isPremium: isPremium)
  }

  /// Ders kimliğinden (her bölümde tektir) ünitesiyle birlikte kilit.
  func isLessonLocked(_ section: LearnSection, lessonID: String, enforced: Bool = LearnPremiumState.enforced, isPremium: Bool = LearnPremiumState.isPremium) -> Bool {
    guard let course = course(section) else { return false }
    let unit = course.units.first { $0.entry(for: lessonID) != nil }
    return isLocked(course: course.id, unit: unit?.id, lesson: lessonID, enforced: enforced, isPremium: isPremium)
  }
}

// MARK: - Kaynak (JSON)

extension LearnCatalogData.Source: Codable {
  private enum Keys: String, CodingKey {
    case type, chapter, tajweedLesson, tajweedExtras, group, lessonSize, fromRank, toRank, presets, pick
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Keys.self)
    switch try c.decode(String.self, forKey: .type) {
    case "diyanet":
      var extras = (try? c.decodeIfPresent([LearnCatalogData.TajweedExtra].self, forKey: .tajweedExtras)) ?? []
      if extras.isEmpty, let lesson = try? c.decodeIfPresent(String.self, forKey: .tajweedLesson), !lesson.isEmpty {
        extras = [LearnCatalogData.TajweedExtra(lesson: lesson, rules: nil)]
      }
      self = .diyanet(chapter: try c.decode(String.self, forKey: .chapter), tajweed: extras)
    case "words-prayer":
      self = .wordsPrayer(group: try c.decode(String.self, forKey: .group), lessonSize: max(1, (try? c.decodeIfPresent(Int.self, forKey: .lessonSize)) ?? 8))
    case "words-frequent":
      self = .wordsFrequent(
        fromRank: try c.decode(Int.self, forKey: .fromRank), toRank: try c.decode(Int.self, forKey: .toRank),
        lessonSize: max(1, (try? c.decodeIfPresent(Int.self, forKey: .lessonSize)) ?? 10))
    case "recite":
      self = .recite(presets: try c.decode([LearnCatalogData.Preset].self, forKey: .presets), pick: (try? c.decodeIfPresent(Bool.self, forKey: .pick)) ?? true)
    default:
      throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown source type")
    }
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: Keys.self)
    switch self {
    case .diyanet(let chapter, let extras):
      try c.encode("diyanet", forKey: .type)
      try c.encode(chapter, forKey: .chapter)
      if extras.count == 1, extras[0].rules == nil {
        try c.encode(extras[0].lesson, forKey: .tajweedLesson)
      } else if !extras.isEmpty {
        try c.encode(extras, forKey: .tajweedExtras)
      }
    case .wordsPrayer(let group, let lessonSize):
      try c.encode("words-prayer", forKey: .type)
      try c.encode(group, forKey: .group)
      try c.encode(lessonSize, forKey: .lessonSize)
    case .wordsFrequent(let fromRank, let toRank, let lessonSize):
      try c.encode("words-frequent", forKey: .type)
      try c.encode(fromRank, forKey: .fromRank)
      try c.encode(toRank, forKey: .toRank)
      try c.encode(lessonSize, forKey: .lessonSize)
    case .recite(let presets, let pick):
      try c.encode("recite", forKey: .type)
      try c.encode(presets, forKey: .presets)
      try c.encode(pick, forKey: .pick)
    }
  }
}

// MARK: - Hoşgörülü çözücüler

/// Bozuk öğeyi atlayan dizi çözücü.
struct LearnLossy<T: Codable>: Codable {
  var items: [T]

  init(from decoder: Decoder) throws {
    var container = try decoder.unkeyedContainer()
    var out: [T] = []
    while !container.isAtEnd {
      if let value = try? container.decode(T.self) { out.append(value) } else { _ = try? container.decode(LearnSkip.self) }
    }
    items = out
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.unkeyedContainer()
    for item in items { try container.encode(item) }
  }
}

/// Bozuk değeri atlayan sözlük çözücü.
struct LearnLossyMap<T: Codable>: Codable {
  var items: [String: T]

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: LearnAnyKey.self)
    var out: [String: T] = [:]
    for key in container.allKeys { if let value = try? container.decode(T.self, forKey: key) { out[key.stringValue] = value } }
    items = out
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: LearnAnyKey.self)
    for (key, value) in items { try container.encode(value, forKey: LearnAnyKey(stringValue: key)!) }
  }
}

private struct LearnSkip: Decodable {}

struct LearnAnyKey: CodingKey {
  var stringValue: String
  var intValue: Int? { nil }
  init?(stringValue: String) { self.stringValue = stringValue }
  init?(intValue: Int) { nil }
}
