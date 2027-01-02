import Foundation

enum QuranFontSize: String, Codable, CaseIterable { case sm, md, lg, xl
  var scale: Double { switch self { case .sm: 0.85; case .md: 1; case .lg: 1.18; case .xl: 1.38 } }
  var labelKey: String { "quranSettings.font\(rawValue.capitalized)" }
}
/// Kur'an okuma hep açık kağıt görünümünde: Açık ya da Sepya. Eski `system`/`night` kayıtları açığa düşer.
enum QuranReadingTheme: String, Codable, CaseIterable { case light, sepia
  var labelKey: String { "mushaf.themes.\(rawValue)" }
  init(from decoder: Decoder) throws {
    self = (try? decoder.singleValueContainer().decode(String.self)) == "sepia" ? .sepia : .light
  }
}
enum QuranLayout: String, Codable { case verses, mushaf }
/// Eski `auto`/`night` kayıtları açığa düşer (`QuranReadingStore` okurken).
enum MushafTheme: String, Codable, CaseIterable { case light, sepia }
/// Mushaf yazısı: bilgisayar yazısı (KFGQPC, ek indirme yok), Medine mushafı hattı (QCF V2, sayfa başına yazı tipi)
/// ya da aynı hattın renkli tecvidli sürümü (QCF V4 COLRv1).
nonisolated enum MushafScript: String, Codable, CaseIterable { case text, madani, tajweed
  var labelKey: String { "mushaf.script.\(rawValue)" }
}

/// Mushaf süslemesi: Hatayi (rumi köşebent, palmet) ya da Sade kalem (kıl çizgi, köşe gülü). Bilinmeyen/eski değer hatayi.
nonisolated enum MushafOrnament: String, Codable, CaseIterable {
  case hatayi, sadeKalem
  var labelKey: String { self == .hatayi ? "quranSettings.ornamentHatayi" : "quranSettings.ornamentSade" }
  init(stored: String?) { self = stored.flatMap(Self.init(rawValue:)) ?? .hatayi }
  init(from decoder: Decoder) throws {
    self.init(stored: try? decoder.singleValueContainer().decode(String.self))
  }
}

enum QuranTextAlign: String, Codable { case start, center }
enum QuranArabicAlign: String, Codable { case end, center }

struct QuranReadingSettings: Codable, Equatable {
  static let scaleRange: ClosedRange<Double> = 0.8...1.6
  /// Eski dört kademeli boyut: yalnız eski kayıtları okumak için; yerine iki ölçek geçti.
  var fontSize: QuranFontSize = .md
  var translationScale = 1.0
  var arabicScale = 1.0
  /// Latin harfli okunuş.
  var latinScale = 1.0
  var translationAlign: QuranTextAlign = .start
  var arabicAlign: QuranArabicAlign = .end
  var showTranslation = true
  var showArabic = true
  var showLatin = true
  var keepScreenOn = false
  var readingTheme: QuranReadingTheme = .light
  var layoutMode: QuranLayout = .verses
  var tajweed = false
  /// Sure okuma ekranında her kelimenin altında anlamı.
  var wordByWord = false

  init() {}
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    fontSize = (try? c.decode(QuranFontSize.self, forKey: .fontSize)) ?? .md
    let legacy = fontSize.scale
    translationScale = Self.clamp((try? c.decode(Double.self, forKey: .translationScale)) ?? legacy)
    arabicScale = Self.clamp((try? c.decode(Double.self, forKey: .arabicScale)) ?? legacy)
    // Eski kayıtta yok: Latin yazı mealin boyutunu ve Arapça anahtarını izlerdi.
    latinScale = Self.clamp((try? c.decode(Double.self, forKey: .latinScale)) ?? translationScale)
    translationAlign = (try? c.decode(QuranTextAlign.self, forKey: .translationAlign)) ?? .start
    arabicAlign = (try? c.decode(QuranArabicAlign.self, forKey: .arabicAlign)) ?? .end
    showTranslation = (try? c.decode(Bool.self, forKey: .showTranslation)) ?? true
    showArabic = (try? c.decode(Bool.self, forKey: .showArabic)) ?? true
    showLatin = (try? c.decode(Bool.self, forKey: .showLatin)) ?? showArabic
    if !showTranslation && !showArabic && !showLatin { showTranslation = true }
    keepScreenOn = (try? c.decode(Bool.self, forKey: .keepScreenOn)) ?? false
    readingTheme = (try? c.decode(QuranReadingTheme.self, forKey: .readingTheme)) ?? .light
    layoutMode = (try? c.decode(QuranLayout.self, forKey: .layoutMode)) ?? .verses
    tajweed = (try? c.decode(Bool.self, forKey: .tajweed)) ?? false
    wordByWord = (try? c.decode(Bool.self, forKey: .wordByWord)) ?? false
  }
  /// Yazıyı açar ya da kapatır; görünen son yazı kapanmaz. `hasLatin`: bu metnin Latin okunuşu var mı.
  mutating func toggle(_ text: WritableKeyPath<Self, Bool>, hasLatin: Bool) {
    self[keyPath: text].toggle()
    if !showTranslation && !showArabic && !(hasLatin && showLatin) { self[keyPath: text].toggle() }
  }
  static func clamp(_ value: Double) -> Double { min(scaleRange.upperBound, max(scaleRange.lowerBound, value)) }
}

@Observable
final class QuranReadingStore {
  static let shared = QuranReadingStore()
  struct LastRead: Codable, Equatable {
    var surahId: Int
    var surahName: String
    var verseNumber: Int
    var updatedAt: Double
  }
  struct Mark: Codable, Equatable { var page: Int; var line: Int }

  private(set) var lastRead: LastRead?
  private(set) var mushafPage: Int?
  private(set) var mushafMark: Mark?
  private(set) var mushafTheme: MushafTheme = .light
  private(set) var mushafScript: MushafScript = .text
  private(set) var mushafOrnament: MushafOrnament = .hatayi
  /// Mushafta kelimeye dokununca anlam kartı.
  private(set) var mushafWords = true
  /// Mushafta okunan sayfalar Kur'an kaydına (hatim ilerlemesine) kendiliğinden eklensin.
  private(set) var mushafAutoLog = true
  private(set) var settings: QuranReadingSettings = .init()
  /// Seçili okuyan (`QURAN_RECITER`).
  private(set) var reciter = QuranReciters.defaultID
  /// "Sık okunan sureler" (`QURAN_FAVORITE_SURAHS`); anahtar hiç yoksa varsayılan üçlü.
  private(set) var favoriteSurahs: [Int] = QuranReadingStore.defaultFavorites
  @ObservationIgnored private let write: (String, String?) -> Void
  @ObservationIgnored private let get: (String) -> String?

  init(get: @escaping (String) -> String? = { LocalStore.string($0) },
       write: @escaping (String, String?) -> Void = {
         if !DebugLaunch.isIsolated { LocalStore.set($1, for: $0) }
       }) {
    self.write = write
    self.get = get
    reload()
  }

  private func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
    get(key).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(type, from: $0) }
  }

  /// Depodan yeniden okur (hesaptan veri gelince).
  func reload() {
    lastRead = decode(LastRead.self, "QURAN_LAST_READ")
    if let lr = lastRead, !(1...114).contains(lr.surahId) || lr.verseNumber < 1 { lastRead = nil }
    mushafPage = get("QURAN_MUSHAF_PAGE").flatMap(Int.init).flatMap { (1...604).contains($0) ? $0 : nil }
    mushafMark = decode(Mark.self, "QURAN_MUSHAF_MARK")
    if let mark = mushafMark, !(1...604).contains(mark.page) || !(0..<15).contains(mark.line) { mushafMark = nil }
    mushafTheme = get("QURAN_MUSHAF_THEME") == "sepia" ? .sepia : .light
    mushafScript = get("QURAN_MUSHAF_SCRIPT").flatMap(MushafScript.init(rawValue:)) ?? .text
    mushafOrnament = MushafOrnament(stored: get("QURAN_MUSHAF_ORNAMENT"))
    mushafWords = get("QURAN_MUSHAF_WORDS") != "0"
    mushafAutoLog = get("QURAN_MUSHAF_AUTOLOG") != "0"
    settings = decode(QuranReadingSettings.self, "QURAN_SETTINGS_V2") ?? .init()
    reciter = get("QURAN_RECITER").flatMap { QuranReciters.isAllowed($0) ? $0 : nil } ?? QuranReciters.defaultID
    favoriteSurahs = Self.defaultFavorites
    if let list = decode([Int].self, "QURAN_FAVORITE_SURAHS") {
      var seen = Set<Int>()
      favoriteSurahs = list.filter { (1...114).contains($0) && seen.insert($0).inserted }.prefix(Self.favoriteLimit).map { $0 }
    }
  }

  static let defaultFavorites = [36, 56, 67]
  /// Üst sınır yalnız sure sayısıdır.
  static let favoriteLimit = 114
  func setReciter(_ id: String) {
    guard QuranReciters.isAllowed(id) else { return }
    reciter = id
    write("QURAN_RECITER", id)
  }
  func setFavorites(_ list: [Int]) {
    favoriteSurahs = Array(list.prefix(Self.favoriteLimit))
    save(favoriteSurahs, key: "QURAN_FAVORITE_SURAHS")
    UserDataSync.shared.changed()
  }

  func setLastRead(surahId: Int, name: String, verse: Int, now: Date = Date()) {
    guard (1...114).contains(surahId), verse > 0 else { return }
    lastRead = .init(surahId: surahId, surahName: name, verseNumber: verse, updatedAt: now.timeIntervalSince1970 * 1000)
    save(lastRead, key: "QURAN_LAST_READ")
    UserDataSync.shared.changed()
  }
  func setPage(_ page: Int) {
    mushafPage = min(604, max(1, page))
    write("QURAN_MUSHAF_PAGE", String(mushafPage!))
    UserDataSync.shared.changed()
  }
  func toggleMark(page: Int, line: Int) {
    guard (1...604).contains(page), (0..<15).contains(line) else { return }
    let mark = Mark(page: page, line: line)
    mushafMark = mushafMark == mark ? nil : mark
    if let mushafMark { save(mushafMark, key: "QURAN_MUSHAF_MARK") }
    else { write("QURAN_MUSHAF_MARK", nil) }
    UserDataSync.shared.changed()
  }
  func setTheme(_ theme: MushafTheme) { mushafTheme = theme; write("QURAN_MUSHAF_THEME", theme.rawValue) }
  func setScript(_ script: MushafScript) { mushafScript = script; write("QURAN_MUSHAF_SCRIPT", script.rawValue) }
  func setOrnament(_ ornament: MushafOrnament) { mushafOrnament = ornament; write("QURAN_MUSHAF_ORNAMENT", ornament.rawValue) }
  func setMushafWords(_ on: Bool) { mushafWords = on; write("QURAN_MUSHAF_WORDS", on ? "1" : "0") }
  func setMushafAutoLog(_ on: Bool) { mushafAutoLog = on; write("QURAN_MUSHAF_AUTOLOG", on ? "1" : "0") }
  func updateSettings(_ change: (inout QuranReadingSettings) -> Void) {
    change(&settings)
    save(settings, key: "QURAN_SETTINGS_V2")
  }
  private func save<T: Encodable>(_ value: T, key: String) {
    if let data = try? JSONEncoder().encode(value) { write(key, String(data: data, encoding: .utf8)) }
  }
}

enum QuranSearch {
  nonisolated static func normalize(_ text: String) -> String {
    let replacements = ["ı": "i", "â": "a", "ā": "a", "î": "i", "ī": "i", "û": "u", "ū": "u", "ö": "o", "ô": "o", "ü": "u", "ş": "s", "ç": "c", "ğ": "g"]
    var result = text.lowercased().replacingOccurrences(of: "\u{0307}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    for (from, to) in replacements { result = result.replacingOccurrences(of: from, with: to) }
    return String(result.map { character in character.wholeNumberValue.map { Character(String($0)) } ?? character })
  }
  static func surahs(_ surahs: [Surah], query: String) -> [Surah] {
    let q = normalize(query)
    guard !q.isEmpty else { return surahs }
    return surahs.filter { normalize($0.name).contains(q) || normalize(surahName($0)).contains(q) || ($0.name_arabic ?? "").contains(q) || String($0.id).contains(q) }
  }
  static func verses(_ verses: [Verse], query: String) -> [Verse] {
    let q = normalize(query)
    guard !q.isEmpty else { return verses }
    return verses.filter { String($0.verse_number) == q || normalize($0.translation.text).contains(q) || normalize($0.transcription ?? "").contains(q) }
  }
}

enum QuranRepeatMode: String, CaseIterable {
  case off, single, surah

  var nextMode: Self {
    switch self {
    case .off: .single
    case .single: .surah
    case .surah: .off
    }
  }
}
enum QuranAudioSequence {
  static func next(index: Int, count: Int, repeatMode: QuranRepeatMode) -> Int? {
    guard count > 0, index >= 0, index < count else { return nil }
    if repeatMode == .single { return index }
    if index + 1 < count { return index + 1 }
    return repeatMode == .surah ? 0 : nil
  }
  static func url(surah: Int, verse: Int, globalVerseID: Int, reciter: String) -> URL? {
    guard (1...6236).contains(globalVerseID), (1...114).contains(surah), verse >= 1, let info = QuranReciters.reciter(reciter) else { return nil }
    return info.url(surah: surah, verse: verse, globalVerseID: globalVerseID)
  }
}
