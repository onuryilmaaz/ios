import Foundation

/// Kur'an verisinin kendi sunucumuzdaki adresleri (quran.com v4 ve hadith-api ile aynı yanıt biçimi).
nonisolated enum QuranEndpoints {
  /// Mushaf yazı tipleri (web-salah/public/fonts/quran/hafs).
  static let fontBase = "https://salah-app.com/fonts/quran/hafs"
  /// Eski sürümde ayarlar deposuna yazılan yabancı dil mealleri (artık sunucudan gelir).
  static let legacyMeaningKeyPrefix = "@salah_meaning_"
  static let legacyCleanupFlag = "@salah_quran_server_meal_cleanup"

  private static var base: String { APIClient.configuredBaseURL.absoluteString }

  /// `<API>/quran/v4/<path>`; `pathAndQuery` sorgu dizesiyle birlikte verilir.
  static func v4(_ pathAndQuery: String) -> URL {
    URL(string: "\(base)/quran/v4/\(pathAndQuery)")!
  }

  /// `<API>/hadith/editions/<prefix>-<book>/<number>`.
  static func hadith(prefix: String, book: String, number: Int) -> URL {
    URL(string: "\(base)/hadith/editions/\(prefix)-\(book)/\(number)")!
  }

  static func font(path: String, page: Int) -> URL {
    URL(string: "\(fontBase)/\(path)/p\(page).ttf")!
  }

  /// `/quran/surah/:id?lang=xx[&meal=slug]`: meal slug'ı yalnız Türkçe'de gönderilir.
  static func surahPath(_ id: Int, lang: String, meal: String? = nil) -> String {
    "/quran/surah/\(id)?\(langQuery(lang, meal: meal))"
  }

  static func versePath(_ surah: Int, _ verse: Int, lang: String, meal: String? = nil) -> String {
    "/quran/verse/\(surah)/\(verse)?\(langQuery(lang, meal: meal))"
  }

  private static func langQuery(_ lang: String, meal: String?) -> String {
    var q = "lang=\(lang)"
    if lang == "tr", let meal, !meal.isEmpty { q += "&meal=\(meal)" }
    return q
  }

  static func surahCacheKey(_ id: Int, lang: String) -> String { "QURAN_SURAH_CACHE_v3_\(lang)_\(id)" }
  static func mealCacheKey(_ surah: Int, _ verse: Int, lang: String, author: String) -> String {
    "@salah_meal_v3_\(lang)_\(surah)_\(verse)_\(author)"
  }

  /// Eski anahtarları bir kez temizler: `@salah_meaning_*` silinir; Türkçe sure önbelleği (v2) yeni anahtara taşınır
  /// (çevrimdışı indirilen metin kaybolmasın), yabancı dil içeriği Türkçe olduğundan v2 silinir.
  @MainActor
  static func dropLegacyKeys() {
    guard LocalStore.string(legacyCleanupFlag) == nil else { return }
    for lang in AppLanguage.allCases where lang != .tr {
      for id in 1...114 { LocalStore.remove("\(legacyMeaningKeyPrefix)\(lang.rawValue)_\(id)") }
    }
    for id in 1...114 {
      let old = "QURAN_SURAH_CACHE_v2_\(id)"
      if let value = LocalStore.string(old) {
        let new = surahCacheKey(id, lang: "tr")
        if LocalStore.string(new) == nil { LocalStore.set(value, for: new) }
        LocalStore.remove(old)
      }
    }
    LocalStore.set("1", for: legacyCleanupFlag)
  }
}
