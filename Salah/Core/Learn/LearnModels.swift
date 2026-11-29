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

/// Bilinmeyen alanlar yok sayılır; yalnız kullanılan alanlar okunur, yoksa isteğe bağlı kalır.
struct LearnElifbaData: Decodable, Sendable {
  struct Meta: Decodable, Sendable {
    var langs: [String]?
    var readingLangs: [String]?
    var readingFallback: String?
  }
  struct Letter: Decodable, Sendable, Identifiable {
    var id: String
    var c: String
    var joins: Bool?
  }
  struct Lesson: Decodable, Sendable, Identifiable {
    var id: String
    var kind: String?
    var items: [String]?
    var count: Int?
    var tip: String?
    var intro: [String]?
    /// Biçimi derse göre değişir (bool ya da yok).
    var build: JSONValue?
    var example: JSONValue?
  }
  struct Unit: Decodable, Sendable, Identifiable {
    var id: String
    var lessons: [Lesson]
  }
  struct Item: Decodable, Sendable {
    var ar: String?
    /// Dile göre okunuş (`tr`, `en`, ...).
    var r: [String: String]?
    /// Paket içi yol, ör. `elifba/l.be.m4a`.
    var audio: String?
    var ref: String?
    var letter: String?
    var forms: [String]?
    var makhraj: String?
    var point: Double?
    var example: String?
  }

  var version: Int?
  var meta: Meta?
  var letters: [Letter]
  var units: [Unit]
  var items: [String: Item]
  /// `items` anahtarlarının dosyadaki sırası (Android `LinkedHashMap` sırası; çeldirici havuzu sırası buna bağlı). `LearnCatalog` doldurur.
  var itemOrder: [String]?

  var lessonCount: Int { units.reduce(0) { $0 + $1.lessons.count } }
}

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

  static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
    guard let url = Bundle.main.url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
    return decode(type, from: data)
  }

  static let elifba: LearnElifbaData? = {
    guard let url = Bundle.main.url(forResource: "elifba", withExtension: "json"), let data = try? Data(contentsOf: url),
      var decoded = decode(LearnElifbaData.self, from: data)
    else { return nil }
    decoded.itemOrder = topLevelObjectKeys(data, object: "items")
    return decoded
  }()

  /// Kök nesnedeki `object` anahtarının altındaki anahtarları dosya sırasıyla verir (JSONDecoder sırayı korumaz).
  static func topLevelObjectKeys(_ data: Data, object name: String) -> [String] {
    let b = [UInt8](data)
    var i = 0, depth = 0
    var keys: [String] = [], collecting = false, pending = false
    while i < b.count {
      let c = b[i]
      if c == UInt8(ascii: "\"") {
        var j = i + 1
        var bytes: [UInt8] = []
        while j < b.count, b[j] != UInt8(ascii: "\"") {
          if b[j] == UInt8(ascii: "\\"), j + 1 < b.count { j += 1 }
          bytes.append(b[j])
          j += 1
        }
        var k = j + 1
        while k < b.count, b[k] == 32 || b[k] == 10 || b[k] == 13 || b[k] == 9 { k += 1 }
        let isKey = k < b.count && b[k] == UInt8(ascii: ":")
        if isKey {
          let text = String(decoding: bytes, as: UTF8.self)
          if depth == 1, text == name { pending = true }
          if collecting, depth == 2 { keys.append(text) }
        }
        i = j + 1
        continue
      }
      if c == UInt8(ascii: "{") || c == UInt8(ascii: "[") {
        depth += 1
        if pending, c == UInt8(ascii: "{"), depth == 2 { collecting = true; pending = false }
      } else if c == UInt8(ascii: "}") || c == UInt8(ascii: "]") {
        if collecting, depth == 2 { collecting = false }
        depth -= 1
      }
      i += 1
    }
    return keys
  }
  static let tajweed: LearnTajweedData? = load(LearnTajweedData.self, "learn-tajweed")
  static let words: LearnWordsData? = load(LearnWordsData.self, "learn-words")
  /// Veri dosyasındaki kaynaklar ve okuyuş tanımanın kullandığı yazılım/model (Faz 3).
  static let attributions: [LearnAttribution] = (load([LearnAttribution].self, "learn-attributions") ?? []) + reciteAttributions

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
    case .elifba: return elifba?.lessonCount ?? 0
    case .tajweed: return tajweed?.lessons.count ?? 0
    case .words: return LearnWordsPlan.lessons.count
    case .recite: return 0
    }
  }

  /// Bölümdeki toplam öğe sayısı (Elif-Ba öğeleri, tecvid kuralları, kelime kökleri).
  static func itemCount(_ section: LearnSection) -> Int {
    switch section {
    case .elifba: return elifba?.items.count ?? 0
    case .tajweed: return tajweed?.rules.count ?? 0
    case .words: return words?.frequent.count ?? 0
    case .recite: return 0
    }
  }

  /// Elif-Ba ses kayıtları pakete girdi mi: ilk dersin ilk öğesinin (`l.elif`) dosyası var mı. Klasör ya da dosya yoksa bölüm "Yakında".
  static var elifbaAudioAvailable: Bool {
    guard let data = elifba else { return false }
    let first = data.units.first?.lessons.first?.intro?.first ?? data.units.first?.lessons.first?.items?.first
    guard let path = first.flatMap({ data.items[$0]?.audio }) ?? data.items.values.compactMap(\.audio).filter({ $0.hasPrefix("elifba/") }).sorted().first else { return false }
    return LearnAudio.local(path).localURL != nil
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
