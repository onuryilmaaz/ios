import Foundation

struct TajweedSegment: Codable, Equatable, Sendable { var text: String; var rule: String? }
struct VerseTranslation: Codable, Equatable, Sendable {
  struct Footnote: Codable, Equatable, Identifiable, Sendable { var id: Int; var text: String; var number: Int }
  var authorId: String
  var authorName: String
  var text: String
  var footnotes: [Footnote]
}
struct VerseWord: Codable, Equatable, Sendable {
  var arabic: String
  var transliteration: String?
  var meaning: String?
}
struct MealAuthor: Identifiable {
  var id: String
  var name: String
  var short: String
}

enum TajweedParser {
  /// quran.com tecvid metni U+0672 ve U+066E kullanır, yazı tipinde yoktur (siyah yuvarlak çizilir); düz Uthmani metindeki karşılıklarına çevrilir.
  /// Kaynakta kapanmamış etiketten kalan parça da atılır (32:3).
  static func clean(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{0672}", with: "\u{0670}", options: .literal)
      .replacingOccurrences(of: "\u{066E}", with: "\u{0649}", options: .literal)
      .replacingOccurrences(of: #"</?(tajweed|span)[^>]*>|>"#, with: "", options: .regularExpression)
  }

  static func parse(_ html: String) -> [TajweedSegment] {
    let pattern = #"<(tajweed|span)\s+class=["']?([a-z_]+)["']?>([\s\S]*?)</\1>"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [.init(text: clean(html), rule: nil)] }
    let ns = html as NSString
    var result: [TajweedSegment] = [], end = 0
    for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
      if match.range.location > end { result.append(.init(text: clean(ns.substring(with: NSRange(location: end, length: match.range.location - end))), rule: nil)) }
      let tag = ns.substring(with: match.range(at: 1)), rule = ns.substring(with: match.range(at: 2))
      result.append(.init(text: clean(ns.substring(with: match.range(at: 3))), rule: tag == "tajweed" || rule == "end" ? rule : nil))
      end = match.range.location + match.range.length
    }
    if end < ns.length { result.append(.init(text: clean(ns.substring(from: end)), rule: nil)) }
    return result
  }
}

extension QuranService {
  static let mealAuthors: [MealAuthor] = [
    .init(id: "diyanet", name: "Diyanet İşleri", short: "Diyanet"),
    .init(id: "diyanet-vakfi", name: "Diyanet Vakfı", short: "D. Vakfı"),
    .init(id: "elmalili", name: "Elmalılı Hamdi Yazır", short: "Elmalılı"),
    .init(id: "esed", name: "Muhammed Esed", short: "Esed"),
    .init(id: "ates", name: "Süleyman Ateş", short: "S. Ateş"),
    .init(id: "bulac", name: "Ali Bulaç", short: "A. Bulaç"),
  ]
  static var authors: [MealAuthor] {
    let lang = Localizer.shared.language
    if lang == .tr { return mealAuthors }
    let name = foreignMeaningSource[lang] ?? ""
    return [.init(id: lang.rawValue, name: name, short: name)]
  }

  nonisolated static func extraKey(_ id: Int, _ slug: String) -> String { "quran.extra.v1." + slug + "." + String(id) }

  static func validEdition(_ id: Int, _ slug: String, _ rows: [Verse]) -> Bool {
    guard (1...114).contains(id), rows.count == QuranIndex.verseCounts[id - 1] else { return false }
    return rows.enumerated().allSatisfy { i, row in
      row.surah_id == id && row.verse_number == i + 1 && row.translation.author?.id == slug &&
        !row.translation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
  }

  static func downloadExtra(_ id: Int, _ slug: String) async -> Bool {
    guard mealAuthors.contains(where: { $0.id == slug }), !DebugLaunch.isIsolated else { return false }
    if let rows = LocalStore.decode([String].self, extraKey(id, slug)) {
      _ = await MealRevision.refreshed(extraKey(id, slug), rows) { await fetchExtra(id, slug) }
      return true
    }
    return await fetchExtra(id, slug) != nil
  }

  private static func fetchExtra(_ id: Int, _ slug: String) async -> [String]? {
    guard !DebugLaunch.isIsolated else { return nil }
    let key = extraKey(id, slug)
    struct Response: Decodable {
      struct Body: Decodable { var verses: [Verse] }
      var data: Body
    }
    let path = QuranEndpoints.surahPath(id, lang: "tr", meal: slug)
    guard let rows = try? await APIClient.shared.get(path, as: Response.self).data.verses,
          validEdition(id, slug, rows) else { return nil }
    let texts = rows.map { $0.translation.text }
    LocalStore.encode(texts, for: key)
    MealRevision.mark(key)
    return texts
  }

  static func surah(_ id: Int) async -> [Verse] {
    #if DEBUG
    if DebugLaunch.quran != nil { return QuranPreview.verses(surahID: id) }
    #endif
    #if DEBUG
    // Yalnız Debug ekran görüntüsü (Kıssalar): izole oturumda açık quran.com verisi (gerçek metin, uydurma yok).
    if DebugLaunch.openQuranFallback, DebugLaunch.isIsolated { return await debugOpenSurah(id) }
    #endif
    QuranEndpoints.dropLegacyKeys()
    let lang = Localizer.shared.language.rawValue
    let key = QuranEndpoints.surahCacheKey(id, lang: lang)
    if let cached = LocalStore.decode([Verse].self, key), !cached.isEmpty {
      return await MealRevision.refreshed(key, cached) { await fetchSurah(id, lang: lang) }
    }
    return await fetchSurah(id, lang: lang) ?? []
  }

  private static func fetchSurah(_ id: Int, lang: String) async -> [Verse]? {
    struct Response: Decodable {
      struct Body: Decodable { var verses: [Verse] }
      var data: Body
    }
    guard let response = try? await APIClient.shared.get(QuranEndpoints.surahPath(id, lang: lang), as: Response.self), !response.data.verses.isEmpty else { return nil }
    let key = QuranEndpoints.surahCacheKey(id, lang: lang)
    LocalStore.encode(response.data.verses, for: key)
    MealRevision.mark(key)
    return response.data.verses
  }

  #if DEBUG
  private static func debugOpenSurah(_ id: Int) async -> [Verse] {
    struct R: Decodable {
      struct V: Decodable {
        struct T: Decodable { let text: String }
        let verse_number: Int
        let text_imlaei: String
        let page_number: Int?
        let translations: [T]?
      }
      struct P: Decodable { let next_page: Int? }
      let verses: [V]
      let pagination: P?
    }
    var out: [Verse] = []
    var page: Int? = 1
    while let current = page, current < 12 {
      guard let url = URL(string: "https://api.quran.com/api/v4/verses/by_chapter/\(id)?fields=text_imlaei&translations=77&per_page=50&page=\(current)"),
        let (data, _) = try? await URLSession.shared.data(from: url), let r = try? JSONDecoder().decode(R.self, from: data)
      else { break }
      for v in r.verses {
        let text = (v.translations?.first?.text ?? "").replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression).replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
        out.append(Verse(id: id * 1000 + v.verse_number, surah_id: id, verse_number: v.verse_number, verse_simplified: v.text_imlaei, page_number: v.page_number,
                         juz_number: nil, transcription: nil, translation: .init(id: nil, text: text, author: nil)))
      }
      page = r.pagination?.next_page
    }
    return out
  }
  #endif

  static func tajweed(_ id: Int) async -> [Int: [TajweedSegment]] {
    let key = "@salah_tajweed_\(id)"
    if let cached = LocalStore.decode([String: [TajweedSegment]].self, key) {
      // Eski kayıtlar düzeltilmemiş harflerle yazılmış olabilir.
      return Dictionary(uniqueKeysWithValues: cached.compactMap { k, v in
        Int(k).map { ($0, v.map { TajweedSegment(text: TajweedParser.clean($0.text), rule: $0.rule) }) }
      })
    }
    guard !DebugLaunch.isIsolated else { return [:] }
    struct Response: Decodable {
      struct Item: Decodable { var verse_key: String; var text_uthmani_tajweed: String }
      var verses: [Item]
    }
    let url = QuranEndpoints.v4("quran/verses/uthmani_tajweed?chapter_number=\(id)")
    guard let result = try? await external(url, as: Response.self) else { return [:] }
    var map: [Int: [TajweedSegment]] = [:]
    for item in result.verses {
      if let n = Int(item.verse_key.split(separator: ":").last ?? "") { map[n] = TajweedParser.parse(item.text_uthmani_tajweed) }
    }
    LocalStore.encode(Dictionary(uniqueKeysWithValues: map.map { (String($0.key), $0.value) }), for: key)
    return map
  }

  static func translation(surah: Int, verse: Int, author: String) async -> VerseTranslation? {
    #if DEBUG
    if DebugLaunch.quran != nil, let v = QuranPreview.verses(surahID: surah).first(where: { $0.verse_number == verse }) {
      guard v.translation.author?.id == author else { return nil }
      return .init(authorId: author, authorName: v.translation.author?.name ?? "", text: v.translation.text, footnotes: [])
    }
    #endif
    // Yabancı dilde tek meal var (sunucu `lang`a göre verir; `author` dil kodudur).
    let lang = Localizer.shared.language.rawValue
    if lang == "tr" { guard mealAuthors.contains(where: { $0.id == author }) else { return nil } } else if author != lang { return nil }
    if lang == "tr", author != "diyanet", let source = mealAuthors.first(where: { $0.id == author }),
       var rows = LocalStore.decode([String].self, extraKey(surah, author)), rows.indices.contains(verse - 1) {
      rows = await MealRevision.refreshed(extraKey(surah, author), rows) { await fetchExtra(surah, author) }
      return .init(authorId: author, authorName: source.name, text: rows[verse - 1], footnotes: [])
    }
    let key = QuranEndpoints.mealCacheKey(surah, verse, lang: lang, author: author) + ".verified"
    if let cached = LocalStore.decode(VerseTranslation.self, key) {
      return await MealRevision.refreshed(key, cached) { await fetchTranslation(surah: surah, verse: verse, author: author, lang: lang) }
    }
    return await fetchTranslation(surah: surah, verse: verse, author: author, lang: lang)
  }

  private static func fetchTranslation(surah: Int, verse: Int, author: String, lang: String) async -> VerseTranslation? {
    let key = QuranEndpoints.mealCacheKey(surah, verse, lang: lang, author: author) + ".verified"
    struct Response: Decodable { var data: Verse? }
    guard let response = try? await APIClient.shared.get(QuranEndpoints.versePath(surah, verse, lang: lang, meal: author), as: Response.self), let t = response.data?.translation else { return nil }
    guard lang != "tr" || t.author?.id == author else { return nil }
    let result = VerseTranslation(authorId: author, authorName: t.author?.name ?? (foreignMeaningSource[AppLanguage(rawValue: lang) ?? .en] ?? ""), text: t.text, footnotes: [])
    LocalStore.encode(result, for: key)
    MealRevision.mark(key)
    return result
  }

  /// Kelime meali dili: uygulama dili (sunucuda o dil yoksa İngilizce döner).
  static var wordLanguage: String { Localizer.shared.language.rawValue }

  static func words(surah: Int, verse: Int) async -> [VerseWord] {
    let lang = wordLanguage
    if let chapter = readChapterWords(surah, language: lang), let words = chapter[verse] { return words }
    let key = "@salah_words_\(lang)_\(surah)_\(verse)"
    if let cached = LocalStore.decode([VerseWord].self, key) { return cached }
    // Ders paketinde eksiksiz yerel karşılığı olan ayetler ağ olmadan da açılır.
    if let local = await LearnWordSource.verse(s: surah, a: verse),
       local.allSatisfy({ !$0.meaningIsEnglish && $0.meaning?.isEmpty == false && !$0.arabic.isEmpty }) {
      return local.map { VerseWord(arabic: $0.arabic, transliteration: $0.transliteration, meaning: $0.meaning) }
    }
    #if DEBUG
    if DebugLaunch.quran != nil { return QuranPreview.words(verse: verse) }
    #endif
    guard !DebugLaunch.isIsolated else { return [] }
    struct Response: Decodable {
      struct Body: Decodable { var words: [Word] }
      struct Word: Decodable {
        struct Text: Decodable { var text: String? }
        var char_type_name: String
        var text_uthmani: String?
        var transliteration: Text?
        var translation: Text?
      }
      var verse: Body
    }
    let url = QuranEndpoints.v4("verses/by_key/\(surah):\(verse)?words=true&word_fields=text_uthmani,transliteration&language=\(lang)")
    guard let result = try? await external(url, as: Response.self) else { return [] }
    let words = result.verse.words.filter { $0.char_type_name == "word" }.map {
      VerseWord(arabic: $0.text_uthmani ?? "", transliteration: $0.transliteration?.text, meaning: $0.translation?.text)
    }
    if !words.isEmpty { LocalStore.encode(words, for: key) }
    return words
  }

  /// Surenin bütün ayetlerinin kelimeleri (ayet numarası → kelimeler). Dosyada saklanır:
  /// `Application Support/QuranWords/<dil>/<sure>.json` (yedeğe girmez).
  static func chapterWords(_ surah: Int) async -> [Int: [VerseWord]] {
    let lang = wordLanguage
    if let cached = readChapterWords(surah, language: lang) { return cached }
    guard !DebugLaunch.isIsolated else { return [:] }
    struct Response: Decodable {
      struct Verse: Decodable { var verse_number: Int; var words: [Word] }
      struct Word: Decodable {
        struct Text: Decodable { var text: String? }
        var char_type_name: String
        var text_qpc_hafs: String?
        var transliteration: Text?
        var translation: Text?
      }
      struct Pagination: Decodable { var total_pages: Int? }
      var verses: [Verse]
      var pagination: Pagination?
    }
    var result: [Int: [VerseWord]] = [:]
    var page = 1, total = 1
    repeat {
      let url = QuranEndpoints.v4("verses/by_chapter/\(surah)?words=true&word_fields=text_qpc_hafs&per_page=50&page=\(page)&language=\(lang)")
      guard let response = try? await external(url, as: Response.self) else { return [:] }
      for verse in response.verses {
        result[verse.verse_number] = verse.words.filter { $0.char_type_name == "word" }.map {
          VerseWord(arabic: $0.text_qpc_hafs ?? "", transliteration: $0.transliteration?.text, meaning: $0.translation?.text)
        }
      }
      total = response.pagination?.total_pages ?? 1
      page += 1
    } while page <= total && !Task.isCancelled
    guard !result.isEmpty, !Task.isCancelled else { return [:] }
    writeChapterWords(surah, language: lang, result)
    return result
  }

  nonisolated private static func chapterWordsFile(_ surah: Int, language: String) -> URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("QuranWords/\(language)/\(surah).json")
  }

  private static func readChapterWords(_ surah: Int, language: String) -> [Int: [VerseWord]]? {
    guard let data = try? Data(contentsOf: chapterWordsFile(surah, language: language)) else { return nil }
    return try? JSONDecoder().decode([Int: [VerseWord]].self, from: data)
  }

  private static func writeChapterWords(_ surah: Int, language: String, _ words: [Int: [VerseWord]]) {
    let file = chapterWordsFile(surah, language: language)
    let dir = file.deletingLastPathComponent()
    if !FileManager.default.fileExists(atPath: dir.path) {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      var root = dir.deletingLastPathComponent()
      try? root.setResourceValues(values)
    }
    if let data = try? JSONEncoder().encode(words) { try? data.write(to: file, options: .atomic) }
  }

  private static func external<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(type, from: data)
  }
}
