import Foundation

// Kur'an Öğren'in ayet verisi: tecvid renkli ayet ve kelime kelime kayıt. Kaynak katalog içeriğidir (`learn-tajweed-verses`,
// `learn-quran-words`: önbellekteki doğrulanmış dosya, yoksa paket). Üçüncü taraf adreslere istek yapılmaz.

// MARK: - Tecvid renkli ayet

enum LearnTajweedSource {
  /// Ayetin tecvid parçaları (içerik dosyasındaki ham HTML'den). Dosyada ya da çözümde yoksa nil.
  @MainActor
  static func segments(_ key: LearnTajweedBuilder.Key) async -> [TajweedSegment]? {
    segments(key, data: LearnCatalog.tajweedVerses)
  }

  @MainActor
  static func segments(_ key: LearnTajweedBuilder.Key, data: LearnTajweedVersesData?) -> [TajweedSegment]? {
    guard let html = data?.verses["\(key.s):\(key.a)"] else { return nil }
    let parsed = TajweedParser.parse(html)
    return parsed.isEmpty ? nil : parsed
  }

  /// Birden çok ayet; bulunmayanlar sonuçta yoktur.
  @MainActor
  static func segments(_ keys: [LearnTajweedBuilder.Key]) async -> [LearnTajweedBuilder.Key: [TajweedSegment]] {
    let data = LearnCatalog.tajweedVerses
    var out: [LearnTajweedBuilder.Key: [TajweedSegment]] = [:]
    for key in keys { if let value = segments(key, data: data) { out[key] = value } }
    return out
  }
}

// MARK: - Kelime kelime

enum LearnWordSource {
  /// Ayetin kelimeleri (sıra = konum), uygulama dilinde anlamla. Dilde anlam yoksa İngilizce okunur (`meaningIsEnglish`, "EN" rozeti).
  /// Ayet içerikte yoksa nil ("yüklenemedi, tekrar dene").
  @MainActor
  static func verse(s: Int, a: Int) async -> [LearnWordInfo]? {
    words(s: s, a: a, data: LearnCatalog.quranWords, language: Localizer.shared.language.rawValue)
  }

  static func words(s: Int, a: Int, data: LearnQuranWordsData?, language: String) -> [LearnWordInfo]? {
    guard let list = data?.verses["\(s):\(a)"], !list.isEmpty else { return nil }
    return list.sorted { $0.position < $1.position }.map { word in
      var meaning = word.translations?[language].flatMap { $0.isEmpty ? nil : $0 }
      var isEnglish = false
      if meaning == nil, language != "en", let english = word.translations?["en"], !english.isEmpty {
        meaning = english
        isEnglish = true
      }
      return LearnWordInfo(
        position: word.position, arabic: word.text_uthmani ?? "", transliteration: word.transliteration, meaning: meaning,
        audio: word.audio.flatMap { $0.isEmpty ? nil : $0 }, meaningIsEnglish: isEnglish)
    }
  }

  @MainActor
  static func info(_ key: LearnWordKey) async -> LearnWordInfo? {
    await verse(s: key.s, a: key.a)?.first { $0.position == key.w }
  }

  /// Birden çok kelimenin kaydı.
  @MainActor
  static func infos(_ keys: [LearnWordKey]) async -> [LearnWordKey: LearnWordInfo] {
    var verses: [[Int]: [LearnWordInfo]] = [:]
    var out: [LearnWordKey: LearnWordInfo] = [:]
    for key in keys {
      let id = [key.s, key.a]
      if verses[id] == nil, let words = await verse(s: key.s, a: key.a) { verses[id] = words }
      if let info = verses[id]?.first(where: { $0.position == key.w }) { out[key] = info }
    }
    return out
  }
}

// MARK: - Kelime sesi

/// Kelime sesi adresi = katalogdaki `wordAudioBase` + kelimenin `audio` yolu. İndirilen dosya `Caches/LearnContent/audio` altında
/// tutulur (yedekten hariç; sistem gerekirse siler).
nonisolated enum LearnWordAudio {
  static func url(_ path: String?, base: String?) -> URL? {
    guard var path, !path.isEmpty, let base, !base.isEmpty, !path.split(separator: "/").contains("..") else { return nil }
    while path.hasPrefix("/") { path.removeFirst() }
    return URL(string: base.hasSuffix("/") ? base + path : base + "/" + path)
  }

  @MainActor
  static func url(_ path: String?) -> URL? { url(path, base: LearnCatalogStore.shared.catalog.wordAudioBase) }

  static var cacheDirectory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("LearnContent/audio", isDirectory: true)
  }

  /// Uzak adresin önbellekteki dosyası (adres yolundan türer; klasör ayracı `_`).
  static func cacheFile(for url: URL, directory: URL = cacheDirectory) -> URL {
    let name = url.pathComponents.dropFirst().joined(separator: "_")
    return directory.appendingPathComponent(name.isEmpty ? url.lastPathComponent : name)
  }

  static func cached(_ url: URL, directory: URL = cacheDirectory) -> URL? {
    let file = cacheFile(for: url, directory: directory)
    return FileManager.default.fileExists(atPath: file.path) ? file : nil
  }

  /// Dosyayı arka planda indirip önbelleğe yazar (çalma akıştan başlar, sonraki çalış önbellekten).
  static func prefetch(_ url: URL, directory: URL = cacheDirectory) {
    Task.detached(priority: .utility) {
      let file = cacheFile(for: url, directory: directory)
      guard !FileManager.default.fileExists(atPath: file.path) else { return }
      var request = URLRequest(url: url)
      request.timeoutInterval = 20
      guard let (data, response) = try? await URLSession.shared.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return }
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      var dir = directory
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? dir.setResourceValues(values)
      try? data.write(to: file, options: .atomic)
    }
  }
}
