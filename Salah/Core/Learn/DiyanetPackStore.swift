import Foundation
import Observation

// MARK: - Paket bilgisi (Resources/diyanet-packs.json, değiştirilmez)

enum DiyanetPackID: String, CaseIterable, Sendable {
  case okuma, tecvid, prayer
}

struct DiyanetPackInfo: Codable, Equatable, Sendable {
  var url: String
  var size: Int64
  var sha256: String
  var files: Int?

  /// "20 MB" (ondalıksız, 10^6 bayt).
  var sizeLabel: String { "\(max(1, Int((Double(size) / 1_000_000).rounded()))) MB" }
}

struct DiyanetPacksFile: Decodable, Sendable {
  var version: Int?
  var packs: [String: DiyanetPackInfo]
}

enum DiyanetPackCatalog {
  /// Katalogdaki (önbellek ya da gömülü) paket bilgisi; katalogda yoksa gömülü `diyanet-packs.json`.
  private static let bundledFile: [String: DiyanetPackInfo] = LearnCatalog.load(DiyanetPacksFile.self, "diyanet-packs")?.packs ?? [:]

  static var packs: [DiyanetPackID: DiyanetPackInfo] {
    let file = bundledFile
    let fromCatalog = LearnCatalogStore.shared.catalog.packs
    var out: [DiyanetPackID: DiyanetPackInfo] = [:]
    for id in DiyanetPackID.allCases {
      if let info = fromCatalog[id.rawValue] ?? file[id.rawValue] { out[id] = info }
    }
    return out
  }
}

// MARK: - Ses yolu çözümü

/// Ses yolları `diyanet/...m4a`. İndirilen paketler Application Support altına `diyanet/` klasörüyle açılır; Debug yerel klasörde
/// (`-SalahDebugDiyanetDir`) yollar `diyanet/` öneki olmadan durur.
enum DiyanetSound {
  static let prefix = "diyanet/"

  static var defaultRoot: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }

  /// Dosyanın yeri; yoksa nil.
  static func url(_ path: String, root: URL = defaultRoot, debugDir: String? = DebugLaunch.diyanetDir) -> URL? {
    let fm = FileManager.default
    if let debugDir {
      let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
      let local = URL(fileURLWithPath: debugDir, isDirectory: true).appendingPathComponent(relative)
      if fm.fileExists(atPath: local.path) { return local }
    }
    let file = root.appendingPathComponent(path)
    return fm.fileExists(atPath: file.path) ? file : nil
  }
}

extension DebugLaunch {
  /// -SalahDebugDiyanetDir <yol>: paket indirme yerine yerel ses klasörü (yalnız Debug).
  static var diyanetDir: String? {
    #if DEBUG
      UserDefaults.standard.string(forKey: "SalahDebugDiyanetDir")
    #else
      nil
    #endif
  }
}

// MARK: - Zip (sıkıştırmasız)

/// Yalnız "stored" (sıkıştırmasız) zip okur. Diyanet ses paketleri böyle üretilir; SHA-256 ayrıca doğrulandığından CRC bakılmaz.
nonisolated enum DiyanetZip {
  enum Failure: Error { case malformed, unsupported, unsafePath }

  /// Zip'i `destination` altına açar (girişler `diyanet/` ile başlamalı, `..` ve mutlak yol reddedilir). Açılan göreli yolları verir.
  static func extract(_ zip: URL, to destination: URL) throws -> [String] {
    let data = try Data(contentsOf: zip, options: .mappedIfSafe)
    func u16(_ i: Int) -> Int { Int(data[i]) | Int(data[i + 1]) << 8 }
    func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
    guard data.count >= 22 else { throw Failure.malformed }
    var eocd = -1
    var i = data.count - 22
    let stop = max(0, data.count - 22 - 65_535)
    while i >= stop {
      if u32(i) == 0x0605_4b50 { eocd = i; break }
      i -= 1
    }
    guard eocd >= 0 else { throw Failure.malformed }
    let entries = u16(eocd + 10), directoryOffset = u32(eocd + 16)
    guard entries != 0xFFFF, directoryOffset != 0xFFFF_FFFF else { throw Failure.unsupported }

    let fm = FileManager.default
    var written: [String] = []
    var cursor = directoryOffset
    for _ in 0..<entries {
      guard cursor + 46 <= data.count, u32(cursor) == 0x0201_4b50 else { throw Failure.malformed }
      let method = u16(cursor + 10), size = u32(cursor + 20), plain = u32(cursor + 24)
      let nameLength = u16(cursor + 28), extraLength = u16(cursor + 30), commentLength = u16(cursor + 32)
      let localOffset = u32(cursor + 42)
      guard cursor + 46 + nameLength <= data.count else { throw Failure.malformed }
      let name = String(decoding: data[(cursor + 46)..<(cursor + 46 + nameLength)], as: UTF8.self)
      cursor += 46 + nameLength + extraLength + commentLength
      if name.hasSuffix("/") { continue }
      guard method == 0, size == plain, size != 0xFFFF_FFFF else { throw Failure.unsupported }
      guard name.hasPrefix("diyanet/"), !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else { throw Failure.unsafePath }
      guard localOffset + 30 <= data.count, u32(localOffset) == 0x0403_4b50 else { throw Failure.malformed }
      let start = localOffset + 30 + u16(localOffset + 26) + u16(localOffset + 28)
      guard start + size <= data.count else { throw Failure.malformed }
      let file = destination.appendingPathComponent(name)
      try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data[start..<(start + size)].write(to: file, options: .atomic)
      written.append(name)
    }
    return written
  }
}

// MARK: - Depo

/// Ses paketleri: paket başına yok / iniyor (%) / doğrulanıyor / açılıyor / hazır / hata. İndirme, SHA-256 doğrulama, zip'i açma, silme.
/// Dosyalar Application Support/diyanet altında, yedekten hariç. Hazır işareti `diyanet/.pack-<ad>` (SHA ve açılan dosya listesi).
/// Debug: `-SalahDebugDiyanetDir <yol>` varken paketler hazır sayılır, indirme yapılmaz.
@MainActor
@Observable
final class DiyanetPackStore {
  static let shared = DiyanetPackStore()

  enum Failure: Equatable { case network, verification, storage }
  enum State: Equatable {
    case missing
    case downloading(Double)
    case verifying
    case extracting
    case ready
    case failed(Failure)
  }

  private(set) var states: [DiyanetPackID: State] = [:]
  let root: URL
  @ObservationIgnored private let injectedPacks: [DiyanetPackID: DiyanetPackInfo]?
  /// Güncel paket bilgisi (katalog yenilenince sonraki okumada yeni değer).
  var packs: [DiyanetPackID: DiyanetPackInfo] { injectedPacks ?? DiyanetPackCatalog.packs }
  @ObservationIgnored private let fetcher: ReciteModelFetching
  @ObservationIgnored private let debugDir: String?
  @ObservationIgnored private var tasks: [DiyanetPackID: Task<Void, Never>] = [:]

  init(
    root: URL = DiyanetSound.defaultRoot, packs: [DiyanetPackID: DiyanetPackInfo]? = nil,
    fetcher: ReciteModelFetching = URLSessionReciteFetcher(), debugDir: String? = DebugLaunch.diyanetDir
  ) {
    self.root = root
    self.injectedPacks = packs
    self.fetcher = fetcher
    self.debugDir = debugDir
    for id in DiyanetPackID.allCases { states[id] = .missing }
    refresh()
  }

  var soundDirectory: URL { root.appendingPathComponent("diyanet", isDirectory: true) }
  private func marker(_ id: DiyanetPackID) -> URL { soundDirectory.appendingPathComponent(".pack-\(id.rawValue)") }
  private func download(_ id: DiyanetPackID) -> URL { root.appendingPathComponent("diyanet-download-\(id.rawValue).zip") }

  func state(_ id: DiyanetPackID) -> State { states[id] ?? .missing }
  func isReady(_ id: DiyanetPackID) -> Bool { state(id) == .ready }
  var anyReady: Bool { DiyanetPackID.allCases.contains { isReady($0) } && debugDir == nil }

  /// Diskteki işarete göre durumu yeniler (indirme sürerken dokunmaz).
  func refresh() {
    for id in DiyanetPackID.allCases {
      switch state(id) {
      case .downloading, .verifying, .extracting: continue
      default: break
      }
      if debugDir != nil { states[id] = .ready; continue }
      let sha = (try? String(contentsOf: marker(id), encoding: .utf8))?.split(separator: "\n").first.map(String.init)
      states[id] = sha != nil && sha == packs[id]?.sha256 ? .ready : .missing
    }
  }

  func download(pack id: DiyanetPackID) {
    switch state(id) {
    case .downloading, .verifying, .extracting, .ready: return
    default: break
    }
    guard let info = packs[id], let url = URL(string: info.url) else { states[id] = .failed(.network); return }
    states[id] = .downloading(0)
    tasks[id] = Task { [weak self] in await self?.run(id, info: info, url: url) }
  }

  func cancel(pack id: DiyanetPackID) {
    tasks[id]?.cancel()
    tasks[id] = nil
    if case .downloading = state(id) { states[id] = .missing }
  }

  /// Testte indirmenin bitmesini beklemek için.
  func waitForDownload(pack id: DiyanetPackID) async { await tasks[id]?.value }

  private func run(_ id: DiyanetPackID, info: DiyanetPackInfo, url: URL) async {
    let fm = FileManager.default
    let zip = download(id)
    func fail(_ failure: Failure) { try? fm.removeItem(at: zip); states[id] = .failed(failure) }
    do {
      try fm.createDirectory(at: soundDirectory, withIntermediateDirectories: true)
    } catch {
      return fail(.storage)
    }
    do {
      try await fetcher.fetch(url, to: zip) { [weak self] value in
        Task { @MainActor in
          guard let self, case .downloading = self.state(id) else { return }
          self.states[id] = .downloading(value)
        }
      }
    } catch {
      try? fm.removeItem(at: zip)
      if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { states[id] = .missing } else { states[id] = .failed(.network) }
      return
    }
    if Task.isCancelled { try? fm.removeItem(at: zip); states[id] = .missing; return }
    states[id] = .verifying
    let expected = info.sha256
    let digest = await Task.detached(priority: .utility) { ReciteModelStore.sha256(of: zip) }.value
    guard digest == expected else { return fail(.verification) }
    if Task.isCancelled { try? fm.removeItem(at: zip); states[id] = .missing; return }
    states[id] = .extracting
    let target = root
    let extracted = await Task.detached(priority: .utility) { () -> [String]? in try? DiyanetZip.extract(zip, to: target) }.value
    try? fm.removeItem(at: zip)
    guard let extracted else {
      // Yarım açılanlar kalmasın: yeniden açılan klasörde bu paketin yolları bilinmiyor, ancak yalnız işaretsiz kalır; sonraki deneme üzerine yazar.
      states[id] = .failed(.storage)
      return
    }
    do {
      try ([info.sha256] + extracted).joined(separator: "\n").write(to: marker(id), atomically: true, encoding: .utf8)
      var dir = soundDirectory
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? dir.setResourceValues(values)
      states[id] = .ready
    } catch {
      states[id] = .failed(.storage)
    }
  }

  /// Paketin açılmış dosyalarını siler (işaretteki listeye göre); hata durumunu da temizler.
  func installedBytes(_ id: DiyanetPackID) async -> Int64 {
    let manifest = marker(id)
    let base = root
    return await Task.detached(priority: .utility) {
      guard let text = try? String(contentsOf: manifest, encoding: .utf8) else { return Int64(0) }
      return text.split(separator: "\n").dropFirst().reduce(Int64(0)) { sum, path in
        let url = base.appendingPathComponent(String(path))
        return sum + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
      }
    }.value
  }

  func delete(pack id: DiyanetPackID) {
    tasks[id]?.cancel()
    tasks[id] = nil
    let fm = FileManager.default
    try? fm.removeItem(at: download(id))
    if let text = try? String(contentsOf: marker(id), encoding: .utf8) {
      var folders = Set<URL>()
      for path in text.split(separator: "\n").dropFirst() {
        let file = root.appendingPathComponent(String(path))
        try? fm.removeItem(at: file)
        folders.insert(file.deletingLastPathComponent())
      }
      // Boş kalan klasörleri içten dışa sil.
      for folder in folders.sorted(by: { $0.path.count > $1.path.count }) {
        var current = folder
        while current.path.count > soundDirectory.path.count, (try? fm.contentsOfDirectory(atPath: current.path))?.isEmpty == true {
          try? fm.removeItem(at: current)
          current = current.deletingLastPathComponent()
        }
      }
    }
    try? fm.removeItem(at: marker(id))
    states[id] = .missing
    refresh()
  }

  func deleteAll() { for id in DiyanetPackID.allCases { delete(pack: id) } }
}
