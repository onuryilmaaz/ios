import Foundation
import Observation

// Kur'an Öğren müfredatı ve içeriği: önbellek -> gömülü yedek, sunucudan ETag ile yenileme (sözleşme: .orkestra/learn-api.md).
// Ders sırasında içerik değişmez: indirilenler diske yazılır, ekrana `applyPending()` ile (Öğren ana ekranı açılırken) geçer.

/// İçerik anahtarları (katalogdaki `content`), paket içindeki dosya adlarıyla aynı.
enum LearnContentKey {
  static let diyanet = "diyanet-elifba"
  static let tajweed = "learn-tajweed"
  static let words = "learn-words"
  static let attributions = "learn-attributions"
  static let quranWords = "learn-quran-words"
  static let tajweedVerses = "learn-tajweed-verses"
  static let all = [diyanet, tajweed, words, attributions, quranWords, tajweedVerses]

  /// İndirilen dosya beklenen şemada çözülüyor mu (sha256 tutsa bile bozuk dosya önbelleğe girmesin).
  static func isValid(_ key: String, _ data: Data) -> Bool {
    switch key {
    case diyanet: LearnCatalog.decode(DiyanetData.self, from: data) != nil
    case tajweed: LearnCatalog.decode(LearnTajweedData.self, from: data) != nil
    case words: LearnCatalog.decode(LearnWordsData.self, from: data) != nil
    case attributions: LearnCatalog.decode([LearnAttribution].self, from: data) != nil
    case quranWords: LearnCatalog.decode(LearnQuranWordsData.self, from: data) != nil
    case tajweedVerses: LearnCatalog.decode(LearnTajweedVersesData.self, from: data) != nil
    default: false
    }
  }
}

// MARK: - Disk önbelleği

/// `Application Support/LearnContent/`: `catalog.json`, `<key>.json` + `<key>.sha256`. Yedekten hariç.
struct LearnContentCache: Sendable {
  var directory: URL

  init(directory: URL = LearnContentCache.defaultDirectory) { self.directory = directory }

  static var defaultDirectory: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LearnContent", isDirectory: true)
  }

  func fileURL(_ key: String) -> URL { directory.appendingPathComponent("\(key).json") }
  func shaURL(_ key: String) -> URL { directory.appendingPathComponent("\(key).sha256") }
  var catalogURL: URL { directory.appendingPathComponent("catalog.json") }

  private func prepare() -> Bool {
    let fm = FileManager.default
    if !fm.fileExists(atPath: directory.path) {
      guard (try? fm.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return false }
    }
    var url = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? url.setResourceValues(values)
    return true
  }

  /// Önbellekteki dosyanın doğrulanmış sha256'sı (yan dosya ile gerçek özet tutarsa); yoksa ya da bozuksa nil.
  func cachedSHA(_ key: String) -> String? {
    guard let recorded = (try? String(contentsOf: shaURL(key), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines),
      !recorded.isEmpty, ReciteModelStore.sha256(of: fileURL(key)) == recorded
    else { return nil }
    return recorded
  }

  /// Önbellekteki geçerli dosya içeriği; yoksa ya da bozuksa nil (okuyucu gömülüye düşer).
  func validData(_ key: String) -> Data? {
    guard cachedSHA(key) != nil else { return nil }
    return try? Data(contentsOf: fileURL(key))
  }

  /// İndirileni yazar: özet beklenenle tutmazsa ya da şemaya uymazsa atılır (false).
  @discardableResult
  func install(key: String, data: Data, expectedSHA: String, validate: (Data) -> Bool = { _ in true }) -> Bool {
    guard prepare() else { return false }
    let fm = FileManager.default
    let part = directory.appendingPathComponent("\(key).json.part")
    defer { try? fm.removeItem(at: part) }
    guard (try? data.write(to: part)) != nil else { return false }
    guard ReciteModelStore.sha256(of: part) == expectedSHA, validate(data) else { return false }
    do {
      if fm.fileExists(atPath: fileURL(key).path) { try fm.removeItem(at: fileURL(key)) }
      try fm.moveItem(at: part, to: fileURL(key))
      try expectedSHA.write(to: shaURL(key), atomically: true, encoding: .utf8)
    } catch {
      try? fm.removeItem(at: fileURL(key))
      try? fm.removeItem(at: shaURL(key))
      return false
    }
    return true
  }

  func saveCatalog(_ catalog: LearnCatalogData) {
    guard prepare() else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if let data = try? encoder.encode(catalog) { try? data.write(to: catalogURL, options: .atomic) }
  }

  func loadCatalog() -> LearnCatalogData? {
    guard let data = try? Data(contentsOf: catalogURL), let catalog = LearnCatalog.decode(LearnCatalogData.self, from: data), !catalog.courses.isEmpty else { return nil }
    return catalog
  }
}

// MARK: - Çözülmüş içerik

/// Bir anlık görüntü: oluştuğu anda önbellekteki geçerli dosyalar okunup tutulur (sonradan inen dosya bu görüntüyü değiştirmez,
/// ders ortasında içerik kaymaz); çözme tembeldir. Önbellekte geçerli dosya yoksa paketteki kopya okunur.
final class LearnContentSnapshot {
  let bundle: Bundle
  private let cached: [String: Data]

  init(cache: LearnContentCache = LearnContentCache(), bundle: Bundle = .main) {
    self.bundle = bundle
    var cached: [String: Data] = [:]
    for key in LearnContentKey.all { if let data = cache.validData(key) { cached[key] = data } }
    self.cached = cached
  }

  private func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
    if let data = cached[key], let value = LearnCatalog.decode(type, from: data) { return value }
    return LearnCatalog.load(type, key, bundle: bundle)
  }

  /// Önbellekten mi okunuyor (test ve tanılama).
  func usesCache(_ key: String) -> Bool { cached[key] != nil }

  lazy var diyanet: DiyanetData? = read(DiyanetData.self, LearnContentKey.diyanet)
  lazy var tajweed: LearnTajweedData? = read(LearnTajweedData.self, LearnContentKey.tajweed)
  lazy var words: LearnWordsData? = read(LearnWordsData.self, LearnContentKey.words)
  lazy var quranWords: LearnQuranWordsData? = read(LearnQuranWordsData.self, LearnContentKey.quranWords)
  lazy var tajweedVerses: LearnTajweedVersesData? = read(LearnTajweedVersesData.self, LearnContentKey.tajweedVerses)
  lazy var attributions: [LearnAttribution] = read([LearnAttribution].self, LearnContentKey.attributions) ?? []
}

// MARK: - Ağ

protocol LearnCatalogFetching {
  /// Katalog gövdesi (`data` nesnesi); sürüm değişmediyse (304) nil.
  func catalog(ifNoneMatch etag: String?) async throws -> LearnCatalogData?
  func content(_ key: String) async throws -> Data
}

struct APILearnCatalogFetcher: LearnCatalogFetching {
  private struct Envelope: Decodable { var data: LearnCatalogData }

  func catalog(ifNoneMatch etag: String?) async throws -> LearnCatalogData? {
    do {
      let body = try await APIClient.shared.send("GET", "/learn/catalog", headers: etag.map { ["If-None-Match": $0] } ?? [:], timeout: 15)
      return try JSONDecoder().decode(Envelope.self, from: body).data
    } catch let error as APIError where error.status == 304 {
      return nil
    }
  }

  func content(_ key: String) async throws -> Data {
    try await APIClient.shared.send("GET", "/learn/content/\(key)", timeout: 30)
  }
}

// MARK: - Mağaza

@MainActor
@Observable
final class LearnCatalogStore {
  static let shared = LearnCatalogStore()
  static let checkedKey = "@salah_learn_catalog_checked_v1"

  /// Ekrandaki (etkin) katalog ve içerik.
  private(set) var catalog: LearnCatalogData
  private(set) var content: LearnContentSnapshot
  /// Etkin katalog ya da içerik her değiştiğinde artar (türetilmiş önbellekler buna bakar).
  private(set) var generation = 0
  /// Yeni katalog ya da içerik indirilip bekletildiğinde artar; ekran uygun anda `applyPending()` çağırır.
  private(set) var pendingRevision = 0

  let bundled: LearnCatalogData
  @ObservationIgnored let cache: LearnContentCache
  @ObservationIgnored private let bundle: Bundle
  @ObservationIgnored private let fetcher: LearnCatalogFetching
  @ObservationIgnored private let isEnabled: () -> Bool
  @ObservationIgnored private var pendingCatalog: LearnCatalogData?
  @ObservationIgnored private var contentChanged = false
  @ObservationIgnored private var refreshing = false

  init(
    cache: LearnContentCache = LearnContentCache(), bundle: Bundle = .main, fetcher: LearnCatalogFetching = APILearnCatalogFetcher(),
    isEnabled: @escaping () -> Bool = { AppControlStore.shared.supports("learnContent") && !DebugLaunch.isIsolated }
  ) {
    self.cache = cache
    self.bundle = bundle
    self.fetcher = fetcher
    self.isEnabled = isEnabled
    let bundled = Self.loadBundled(bundle)
    self.bundled = bundled
    catalog = Self.best(cached: cache.loadCatalog(), bundled: bundled)
    content = LearnContentSnapshot(cache: cache, bundle: bundle)
  }

  static func loadBundled(_ bundle: Bundle = .main) -> LearnCatalogData {
    LearnCatalog.load(LearnCatalogData.self, "learn-catalog", bundle: bundle) ?? LearnCatalogData(version: 0, courses: [])
  }

  /// Önbellek, gömülüden eski değilse önbellek (uygulama güncellemesi daha yeni gömülü katalog getirebilir).
  static func best(cached: LearnCatalogData?, bundled: LearnCatalogData) -> LearnCatalogData {
    guard let cached, cached.version >= bundled.version else { return bundled }
    return cached
  }

  var hasPending: Bool { pendingCatalog != nil || contentChanged }

  /// Bekleyen katalog ve içeriği etkinleştirir. Ders ekranı açıkken çağrılmaz (Öğren ana ekranı görününce çağrılır).
  func applyPending() {
    guard hasPending else { return }
    if let pendingCatalog { catalog = pendingCatalog }
    pendingCatalog = nil
    contentChanged = false
    content = LearnContentSnapshot(cache: cache, bundle: bundle)
    generation += 1
  }

  // MARK: Kilit

  func isLocked(course section: LearnSection) -> Bool { catalog.isLocked(course: section.rawValue) }
  func isLocked(unit id: String, section: LearnSection) -> Bool { catalog.isLocked(course: section.rawValue, unit: id) }
  func isLocked(lesson id: String, section: LearnSection) -> Bool { catalog.isLessonLocked(section, lessonID: id) }

  // MARK: Yenileme

  private var lastChecked: Date? {
    get { LocalStore.string(Self.checkedKey).flatMap(TimeInterval.init).map { Date(timeIntervalSince1970: $0) } }
    set { LocalStore.set(newValue.map { String($0.timeIntervalSince1970) }, for: Self.checkedKey) }
  }

  /// Uzak ayar `learnContent` desteğini bildiriyorsa ve son denetimden `minInterval` geçtiyse katalogu (ETag ile) ve içeriği yeniler.
  func refreshIfDue(minInterval: TimeInterval) async {
    guard isEnabled(), !refreshing else { return }
    if let last = lastChecked, Date().timeIntervalSince(last) < minInterval { return }
    await refresh()
  }

  /// Katalogu ister, sha256'sı farklı içerik dosyalarını indirip doğrular. Dönüş: bekleyen değişiklik oluştu mu.
  @discardableResult
  func refresh() async -> Bool {
    guard !refreshing else { return false }
    refreshing = true
    defer { refreshing = false }
    var latest = pendingCatalog ?? catalog
    var changed = false
    do {
      if let fresh = try await fetcher.catalog(ifNoneMatch: "\"\(latest.version)\""), !fresh.courses.isEmpty {
        if fresh != latest { changed = true }
        cache.saveCatalog(fresh)
        pendingCatalog = fresh == catalog ? nil : fresh
        latest = fresh
      }
    } catch {
      // Ağ yoksa sonraki öne gelişte yeniden denenir; sunucu hatasında (404/5xx) önbellek ya da gömülü kalır.
      if !error.isNetworkError { lastChecked = Date() }
      return false
    }
    for key in LearnContentKey.all {
      guard let info = latest.content[key] else { continue }
      let current = cache.cachedSHA(key) ?? bundled.content[key]?.sha256
      guard current != info.sha256 else { continue }
      guard let data = try? await fetcher.content(key) else { continue }
      if cache.install(key: key, data: data, expectedSHA: info.sha256, validate: { LearnContentKey.isValid(key, $0) }) { contentChanged = true; changed = true }
    }
    lastChecked = Date()
    if hasPending { pendingRevision += 1 }
    return changed
  }
}
