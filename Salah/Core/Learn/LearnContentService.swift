import Foundation

/// Kur'an Öğren'in quran.com içeriği: tecvid renkli ayet ve kelime kelime veri. Cihazda önbelleklenir, ağ yoksa önbellek kullanılır.
/// Debug izole oturumda ağ kapalıdır; yalnız açık quran.com yedeği açılan debug rotalarında (`DebugLaunch.openQuranFallback`) çalışır.
enum LearnContent {
  static var networkAllowed: Bool { !DebugLaunch.isIsolated || DebugLaunch.openQuranFallback }

  nonisolated static func download(_ url: URL) async -> Data? {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return data
  }

  static var cacheDirectory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("LearnContent", isDirectory: true)
  }

  static func readCache<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
    guard let data = try? Data(contentsOf: cacheDirectory.appendingPathComponent(name)) else { return nil }
    return try? JSONDecoder().decode(type, from: data)
  }

  static func writeCache<T: Encodable>(_ value: T, _ name: String) {
    let file = cacheDirectory.appendingPathComponent(name)
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let data = try? JSONEncoder().encode(value) { try? data.write(to: file, options: .atomic) }
  }
}

// MARK: - Tecvid renkli ayet

enum LearnTajweedSource {
  @MainActor private static var memory: [LearnTajweedBuilder.Key: [TajweedSegment]] = [:]

  /// Ayetin tecvid parçaları: bellek, uygulamanın sure önbelleği, yerel dosya, son olarak quran.com. Hiçbiri yoksa nil.
  @MainActor
  static func segments(_ key: LearnTajweedBuilder.Key) async -> [TajweedSegment]? {
    if let hit = memory[key] { return hit }
    // Okuyucu ekranının sure bazlı önbelleği (ayet numarası -> parçalar).
    if let chapter = LocalStore.decode([String: [TajweedSegment]].self, "@salah_tajweed_\(key.s)"), let hit = chapter[String(key.a)], !hit.isEmpty {
      memory[key] = hit
      return hit
    }
    let file = "tajweed_\(key.s)_\(key.a).json"
    if let cached = LearnContent.readCache([TajweedSegment].self, file), !cached.isEmpty {
      memory[key] = cached
      return cached
    }
    guard LearnContent.networkAllowed, let url = URL(string: "https://api.quran.com/api/v4/quran/verses/uthmani_tajweed?verse_key=\(key.s):\(key.a)") else { return nil }
    struct Response: Decodable {
      struct Item: Decodable { var text_uthmani_tajweed: String }
      var verses: [Item]
    }
    guard let data = await LearnContent.download(url), let html = (try? JSONDecoder().decode(Response.self, from: data))?.verses.first?.text_uthmani_tajweed else { return nil }
    let parsed = TajweedParser.parse(html)
    guard !parsed.isEmpty else { return nil }
    memory[key] = parsed
    LearnContent.writeCache(parsed, file)
    return parsed
  }

  /// Birden çok ayeti eşzamanlı getirir; gelmeyenler sonuçta yoktur.
  @MainActor
  static func segments(_ keys: [LearnTajweedBuilder.Key]) async -> [LearnTajweedBuilder.Key: [TajweedSegment]] {
    let tasks = keys.map { key in Task { await segments(key) } }
    var out: [LearnTajweedBuilder.Key: [TajweedSegment]] = [:]
    for (key, task) in zip(keys, tasks) { if let value = await task.value { out[key] = value } }
    return out
  }
}

// MARK: - Kelime kelime

enum LearnWordSource {
  static let audioBase = "https://audio.qurancdn.com/"
  @MainActor private static var memory: [String: [LearnWordInfo]] = [:]

  /// Ayetin kelimeleri (sıra = konum), uygulama dilinde anlamla. quran.com bu dilde kelime meali vermiyorsa İngilizce gelir
  /// (`meaningIsEnglish`). Hiçbir kaynak yoksa nil ("yüklenemedi, tekrar dene").
  @MainActor
  static func verse(s: Int, a: Int) async -> [LearnWordInfo]? {
    let language = Localizer.shared.language.rawValue
    let name = "words_\(language)_\(s)_\(a)"
    if let hit = memory[name] { return hit }
    if let cached = LearnContent.readCache([LearnWordInfo].self, name), !cached.isEmpty {
      memory[name] = cached
      return cached
    }
    guard LearnContent.networkAllowed,
      let url = URL(string: "https://api.quran.com/api/v4/verses/by_key/\(s):\(a)?words=true&word_fields=text_uthmani,transliteration&language=\(language)&word_translation_language=\(language)")
    else { return nil }
    struct Response: Decodable {
      struct Text: Decodable {
        var text: String?
        var language_name: String?
      }
      struct Word: Decodable {
        var position: Int
        var char_type_name: String
        var text_uthmani: String?
        var audio_url: String?
        var transliteration: Text?
        var translation: Text?
      }
      struct Body: Decodable { var words: [Word] }
      var verse: Body
    }
    guard let data = await LearnContent.download(url), let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
    let words = response.verse.words.filter { $0.char_type_name == "word" }.sorted { $0.position < $1.position }.map { word in
      LearnWordInfo(
        position: word.position, arabic: word.text_uthmani ?? "", transliteration: word.transliteration?.text,
        meaning: word.translation?.text, audio: word.audio_url.map { audioBase + $0 },
        meaningIsEnglish: language != "en" && word.translation?.language_name?.lowercased() == "english")
    }
    guard !words.isEmpty else { return nil }
    memory[name] = words
    LearnContent.writeCache(words, name)
    return words
  }

  @MainActor
  static func info(_ key: LearnWordKey) async -> LearnWordInfo? {
    await verse(s: key.s, a: key.a)?.first { $0.position == key.w }
  }

  /// Birden çok kelimenin kaydı (ayetler eşzamanlı çekilir).
  @MainActor
  static func infos(_ keys: [LearnWordKey]) async -> [LearnWordKey: LearnWordInfo] {
    var seen = Set<[Int]>(), unique: [(Int, Int)] = []
    for key in keys where seen.insert([key.s, key.a]).inserted { unique.append((key.s, key.a)) }
    let tasks = unique.map { pair in Task { await verse(s: pair.0, a: pair.1) } }
    var verses: [[Int]: [LearnWordInfo]] = [:]
    for (pair, task) in zip(unique, tasks) { if let words = await task.value { verses[[pair.0, pair.1]] = words } }
    var out: [LearnWordKey: LearnWordInfo] = [:]
    for key in keys { if let info = verses[[key.s, key.a]]?.first(where: { $0.position == key.w }) { out[key] = info } }
    return out
  }
}
