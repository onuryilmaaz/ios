import Foundation

/// Kur'an Öğren bölümleri. Sıra hub'daki kart sırasıdır.
/// Panel modülü, derin bağlantı adı, ders kimliği öneki ve tekrar kartı öneki burada.
enum LearnSection: String, CaseIterable, Identifiable, Codable, Sendable {
  case elifba, tajweed, words, recite

  var id: String { rawValue }

  /// Panel modülü (`learn` hepsinin üstündedir).
  var module: String {
    switch self {
    case .elifba: "learn_elifba"
    case .tajweed: "learn_tajweed"
    case .words: "learn_words"
    case .recite: "learn_recite"
    }
  }

  /// `salah://ogren/<ad>`.
  var linkName: String {
    switch self {
    case .elifba: "elifba"
    case .tajweed: "tecvid"
    case .words: "kelimeler"
    case .recite: "dinlet"
    }
  }

  /// Tekrar kartı kimliği öneki (`tj:ghunnah:112:3`, `w:lemma:<id>`, `eb:s.be.a`). Dinletme bölümünün kartı yok.
  var cardPrefix: String {
    switch self {
    case .elifba: "eb:"
    case .tajweed: "tj:"
    case .words: "w:"
    case .recite: "rc:"
    }
  }

  var icon: String {
    switch self {
    case .elifba: "text-outline"
    case .tajweed: "musical-notes-outline"
    case .words: "language-outline"
    case .recite: "mic-outline"
    }
  }

  var titleKey: String { "learn.sec.\(rawValue).title" }
  var subKey: String { "learn.sec.\(rawValue).sub" }

  init?(link: String) {
    guard let match = Self.allCases.first(where: { $0.linkName == link.lowercased() }) else { return nil }
    self = match
  }
}

// MARK: - Veri dosyaları (Resources/*.json, değiştirilmez)

/// Bilinmeyen alanlar yok sayılır; yalnız kullanılan alanlar okunur, yoksa isteğe bağlı kalır. (Diyanet içeriği: `LearnDiyanet.swift`.)
struct LearnTajweedData: Decodable, Sendable {
  struct Rule: Decodable, Sendable {
    var termAr: String?
    /// `cpfair` ya da `derived`.
    var source: String?
    var cpfairRule: String?
    var quranComClass: String?
    var letters: String?
    /// Dile göre kural adı.
    var name: [String: String]?
    /// Dile göre kural metni.
    var text: [String: String]?
  }
  /// Örnek ya da test ayeti. `rule` ders içi alt kural etiketidir (ör. `lafzatullah:tafkhim`).
  struct Verse: Decodable, Sendable, Hashable {
    var s: Int
    var a: Int
    var rule: String?
  }
  struct Lesson: Decodable, Sendable, Identifiable {
    var id: String
    var level: Int?
    var order: Int?
    var rules: [String]?
    var colorClasses: [String]?
    var title: [String: String]?
    var examples: [Verse]?
    var tests: [Verse]?
  }

  var version: Int?
  var languages: [String]?
  var note: String?
  var colorClassMap: [String: String]?
  var rules: [String: Rule]
  var lessons: [Lesson]
}

struct LearnWordsData: Decodable, Sendable {
  struct Meta: Decodable, Sendable {
    var totalWords: Int?
    var distinctLemmas: Int?
    var coverage: [String: Double]?
    var note: String?
  }
  /// Ayet ve (varsa) kelime sırası (1'den).
  struct Ref: Decodable, Sendable, Hashable {
    var s: Int
    var a: Int
    var w: Int?
  }
  struct Word: Decodable, Sendable {
    var s: Int
    var a: Int
    var w: Int
    var lemma: String?
    var root: String?
    var pos: String?
  }
  struct Prayer: Decodable, Sendable, Identifiable {
    var id: String
    var ayahs: [Ref]
    var words: [Word]
  }
  struct Frequent: Decodable, Sendable {
    var rank: Int
    var lemma: String
    var root: String?
    var pos: String?
    var count: Int?
    var cumPercent: Double?
    var examples: [Ref]?
  }

  var version: Int?
  var meta: Meta?
  var prayer: [Prayer]
  var frequent: [Frequent]
}

/// `learn-quran-words.json`: ayet (`"s:a"`) -> kelimeler. Anlam olmayan dilde `translations` alanı yoktur (istemci İngilizceye düşer).
struct LearnQuranWordsData: Decodable, Sendable {
  struct Word: Decodable, Sendable {
    var position: Int
    var text_uthmani: String?
    var transliteration: String?
    var translations: [String: String]?
    /// `learnwords/001_001_001.mp3` (katalogdaki `wordAudioBase` altında); yoksa kelime sesi yok.
    var audio: String?
  }
  var version: Int?
  var verses: [String: [Word]]
}

/// `learn-tajweed-verses.json`: ayet (`"s:a"`) -> ham tecvid HTML'i (`TajweedParser` girdisi).
struct LearnTajweedVersesData: Decodable, Sendable {
  var version: Int?
  var verses: [String: String]
}

struct LearnAttribution: Decodable, Sendable, Identifiable, Equatable {
  var name: String
  var license: String
  var link: String
  var note: String?
  var id: String { name }
}

/// Veri dosyalarının tembel yükleyicisi (paketten, bir kez). Çözülemeyen dosya boş/`nil` döner, uygulama düşmez.
enum LearnCatalog {
  /// Kelimeler bölümünde sık geçen kelimeler bu kadarlık derslere bölünür (ders listesi: `LearnWordsPlan`).
  static let frequentLessonSize = 10

  static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? { try? JSONDecoder().decode(type, from: data) }

  static func load<T: Decodable>(_ type: T.Type, _ name: String, bundle: Bundle = .main) -> T? {
    guard let url = bundle.url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
    return decode(type, from: data)
  }

  // İçerik dosyaları `LearnCatalogStore` içinden okunur: önbellekteki geçerli (sha256 doğrulanmış) dosya, yoksa paket.
  static var diyanet: DiyanetData? { LearnCatalogStore.shared.content.diyanet }
  static var tajweed: LearnTajweedData? { LearnCatalogStore.shared.content.tajweed }
  static var words: LearnWordsData? { LearnCatalogStore.shared.content.words }
  static var quranWords: LearnQuranWordsData? { LearnCatalogStore.shared.content.quranWords }
  static var tajweedVerses: LearnTajweedVersesData? { LearnCatalogStore.shared.content.tajweedVerses }
  /// Veri dosyasındaki kaynaklar ve okuyuş tanımanın kullandığı yazılım/model (Faz 3).
  static var attributions: [LearnAttribution] { LearnCatalogStore.shared.content.attributions + reciteAttributions }

  static let reciteAttributions: [LearnAttribution] = [
    LearnAttribution(
      name: "whisper.cpp", license: "MIT", link: "https://github.com/ggml-org/whisper.cpp",
      note: "On-device speech recognition engine (ggml-org, commit 79b1191). Your recitation is processed on this device only; audio is not recorded or sent."),
    LearnAttribution(
      name: "tarteel-ai/whisper-base-ar-quran", license: "Apache 2.0", link: "https://huggingface.co/tarteel-ai/whisper-base-ar-quran",
      note: "Qur'an recitation model by Tarteel, converted to ggml and quantized (q5_0) for whisper.cpp. Downloaded on demand."),
  ]

  /// Bölümdeki toplam ders sayısı (hub ilerlemesi). Dinletme bölümünün dersi henüz yok.
  static func lessonCount(_ section: LearnSection) -> Int {
    switch section {
    case .elifba, .tajweed: return LearnDiyanetPlan.order(section).count
    case .words: return LearnWordsPlan.lessons.count
    case .recite: return 0
    }
  }

  /// Bölümdeki toplam öğe sayısı (Diyanet karoları, tecvid kuralları, kelime kökleri).
  static func itemCount(_ section: LearnSection) -> Int {
    switch section {
    case .elifba, .tajweed: return LearnDiyanetPlan.lessons(section).reduce(0) { $0 + $1.tiles.count }
    case .words: return words?.frequent.count ?? 0
    case .recite: return 0
    }
  }

  /// Metni uygulama diliyle, yoksa dil sırasıyla (uygulama dili, İngilizce, Türkçe) döndürür.
  static func text(_ table: [String: String]?, language: String = Localizer.shared.language.rawValue) -> String? {
    guard let table else { return nil }
    for code in [language, "en", "tr"] {
      if let value = table[code], !value.isEmpty { return value }
    }
    return table.values.first { !$0.isEmpty }
  }
}
