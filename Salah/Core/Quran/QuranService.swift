import Foundation

struct Surah: Codable, Equatable, Identifiable, Sendable {
  let id: Int
  let name: String
  let verse_count: Int
  let page_number: Int?
  let revelation_order: Int?
  let revelation_place: String?
  let name_arabic: String?
}

struct Verse: Codable, Equatable, Identifiable, Sendable {
  struct Translation: Codable, Equatable, Sendable {
    struct Author: Codable, Equatable, Sendable {
      /// Meal slug'ı (`diyanet`, `elmalili`…) ya da yabancı dilde `en`/`ar`.
      var id: String
      var name: String
    }
    var id: Int?
    var text: String
    var author: Author?
  }

  let id: Int
  let surah_id: Int
  let verse_number: Int
  let verse_simplified: String
  let page_number: Int?
  let juz_number: Int?
  let transcription: String?
  var translation: Translation
}

/// Kur'an verisi. RN'deki services/quran.service.ts ile aynı kaynaklar ve cache anahtarları:
/// - Metin ve Türkçe meal kendi backend'imizden (`/quran/*`).
/// - Meal seçili dilde sunucudan gelir (`lang=<uygulama dili>`).
enum QuranService {
  private static let surahsCacheKey = "@salah_surahs_cache_v2"
  private static var memoSurahs: [Surah]?

  static let foreignMeaningSource: [AppLanguage: String] = [
    .en: "Saheeh International",
    .ar: "التفسير الميسر",
    .de: "Bubenheim & Elyas",
    .fr: "Muhammad Hamidullah",
    .id: "Kementerian Agama RI",
    .ur: "فتح محمد جالندھری",
    .ru: "Эльмир Кулиев",
    .es: "Sheikh Isa Garcia",
    .it: "Hamza Roberto Piccardo",
    .ms: "Abdullah Muhammad Basmeih",
    .bn: "Taisirul Quran",
    .hi: "Maulana Azizul Haque al-Umari",
    .th: "Society of Institutes and Universities",
  ]

  static func surahsCached() -> [Surah] {
    if let memoSurahs { return memoSurahs }
    if let cached = LocalStore.decode([Surah].self, surahsCacheKey), !cached.isEmpty { return cached }
    return bundledSurahs
  }

  /// Paketteki sure listesi (sunucudaki `/quran/chapters` ile aynı); sure adları internetsiz ilk açılışta da görünür.
  static let bundledSurahs: [Surah] = {
    guard let url = Bundle.main.url(forResource: "surahs", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
    return (try? JSONDecoder().decode([Surah].self, from: data)) ?? []
  }()

  static func surahs() async -> [Surah] {
    #if DEBUG
    if DebugLaunch.quran != nil { return QuranPreview.surahs }
    if DebugLaunch.openQuranFallback, DebugLaunch.isIsolated, memoSurahs == nil {
      struct R: Decodable {
        struct C: Decodable { let id: Int; let name_simple: String; let verses_count: Int; let name_arabic: String }
        let chapters: [C]
      }
      if let url = URL(string: "https://api.quran.com/api/v4/chapters?language=tr"), // yalnız DEBUG ekran görüntüsü
        let (data, _) = try? await URLSession.shared.data(from: url), let r = try? JSONDecoder().decode(R.self, from: data) {
        memoSurahs = r.chapters.map { Surah(id: $0.id, name: $0.name_simple, verse_count: $0.verses_count, page_number: nil, revelation_order: nil, revelation_place: nil, name_arabic: $0.name_arabic) }
      }
    }
    #endif
    if let memoSurahs { return memoSurahs }
    let list = surahsCached()
    if !list.isEmpty { memoSurahs = list }
    return list
  }

  static func verse(surahId: Int, verseNumber: Int) async -> Verse? {
    #if DEBUG
    if DebugLaunch.quran != nil { return QuranPreview.verses(surahID: surahId).first { $0.verse_number == verseNumber } }
    // Yalnız Debug ekran görüntüsü (-SalahDebugTopics): izole oturumda açık quran.com verisi (gerçek metin, uydurma yok).
    if DebugLaunch.openQuranFallback, DebugLaunch.isIsolated { return await debugOpenVerse(surahId, verseNumber) }
    #endif
    struct Response: Decodable { let data: Verse? }
    let lang = Localizer.shared.language.rawValue
    guard let res = try? await APIClient.shared.get(QuranEndpoints.versePath(surahId, verseNumber, lang: lang), as: Response.self),
      let verse = res.data
    else { return nil }
    return verse
  }

  #if DEBUG
  private static func debugOpenVerse(_ surah: Int, _ number: Int) async -> Verse? {
    struct R: Decodable {
      struct V: Decodable {
        struct T: Decodable { let text: String }
        let text_imlaei: String
        let page_number: Int?
        let translations: [T]?
      }
      let verse: V
    }
    guard let url = URL(string: "https://api.quran.com/api/v4/verses/by_key/\(surah):\(number)?fields=text_imlaei&translations=77"),
      let (data, _) = try? await URLSession.shared.data(from: url), let r = try? JSONDecoder().decode(R.self, from: data)
    else { return nil }
    let text = (r.verse.translations?.first?.text ?? "").replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
    return Verse(id: surah * 1000 + number, surah_id: surah, verse_number: number, verse_simplified: r.verse.text_imlaei, page_number: r.verse.page_number,
                 juz_number: nil, transcription: nil, translation: .init(id: nil, text: text, author: nil))
  }
  #endif

  static func randomVerse() async -> (verse: Verse, surah: Surah)? {
    let all = await surahs()
    guard let surah = all.randomElement(), surah.verse_count > 0 else { return nil }
    guard let verse = await verse(surahId: surah.id, verseNumber: Int.random(in: 1...surah.verse_count)) else {
      return nil
    }
    return (verse, surah)
  }

  static func stripHTML(_ html: String) -> String {
    html
      .replacingOccurrences(of: #"<sup[^>]*>[\s\S]*?</sup>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Saklanan meallerin sürümü. Sunucuda meal metni düzeltilince `current` artırılır; eski kayıt kullanıldığında
/// oturumda bir kez yenilenir. Yenilenemezse eski metin kalır, kayıt silinmez.
@MainActor
enum MealRevision {
  static let current = 2
  private static let storageKey = "@salah_meal_revisions_v1"
  private static var tried: Set<String> = []

  static func isStale(_ key: String) -> Bool { LocalStore.decode([String: Int].self, storageKey)?[key] != current }

  /// Ağdan alınan metin yazılınca çağrılır.
  static func mark(_ key: String) {
    var all = LocalStore.decode([String: Int].self, storageKey) ?? [:]
    all[key] = current
    LocalStore.encode(all, for: storageKey)
  }

  /// Bu oturumda ilk kez soruluyorsa ve kayıt eskiyse true.
  static func claim(_ key: String, stale: Bool) -> Bool { stale && tried.insert(key).inserted }

  /// Saklanan değeri döndürür; eskiyse yenisini dener. `fetch` yeni metni kaydın yerine kendisi yazar, alamazsa nil.
  /// Yavaş bağlantıda ekran bekletilmez: `wait` dolunca eski değer döner, yenileme arkada sürer.
  static func refreshed<T: Sendable>(
    _ key: String, _ cached: T, stale: Bool? = nil, wait: Duration = .seconds(3), fetch: @escaping @MainActor () async -> T?
  ) async -> T {
    guard claim(key, stale: stale ?? isStale(key)) else { return cached }
    return await withCheckedContinuation { continuation in
      var pending: CheckedContinuation<T, Never>? = continuation
      let finish: @MainActor (T) -> Void = { value in
        pending?.resume(returning: value)
        pending = nil
      }
      let timeout = Task {
        try? await Task.sleep(for: wait)
        finish(cached)
      }
      Task {
        finish(await fetch() ?? cached)
        timeout.cancel()
      }
    }
  }
}

/// Sure adı seçili dilde: Türkçe okunuş (sunucudan), İngilizce okunuş ya da Arapça ad.
/// `withSuffix`: "Fâtiha Suresi" / "Surah Al-Fatihah". RN: src/i18n/surahs.ts
func surahName(_ surah: Surah, withSuffix: Bool = false) -> String {
  let lang = Localizer.shared.language
  // Urduca da Arap harfli adı kullanır.
  if lang == .ar || lang == .ur { return surah.name_arabic ?? surah.name }
  // Türkçe dışındaki dillerde Latin harfli uluslararası okunuş (Al-Fatihah).
  let name = lang == .tr ? surah.name : (SurahNamesEn.map[String(surah.id)] ?? surah.name)
  return withSuffix ? t("quran.surahWithName", ["name": name]) : name
}

private enum SurahNamesEn {
  static let map: [String: String] = {
    guard let url = Bundle.main.url(forResource: "surahNamesEn", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [:] }
    return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
  }()
}

/// Uthmani (Hafs) metin için paketteki KFGQPC fontu (cezm U+06E1 sistem fontunda görünmez).
enum QuranFont {
  static let name = "KFGQPCHAFSUthmanicScript-Regula"

  /// Ardışık tenvin (U+08F0–08F2) fontta yok; karşılığı olan düz tenvine eşlenir.
  static func text(_ s: String) -> String {
    var out = String.UnicodeScalarView(), base: UInt32 = 0
    for scalar in s.unicodeScalars {
      switch scalar.value {
      case 0x08F0...0x08F2: out.append(Unicode.Scalar(scalar.value - 0x08F0 + 0x064B)!)
      // Fontta U+06EB yerine yuvarlak çizilir. Türk imlâsında vavın üstünde "uzat" demektir (küçük vav), başka harfte nokta (U+06EC).
      case 0x06EB: out.append([0x0648, 0x0624].contains(base) ? "\u{06E5}" : "\u{06EC}")
      default:
        if (0x0621...0x064A).contains(scalar.value) { base = scalar.value }
        out.append(scalar)
      }
    }
    return String(out)
  }
}
