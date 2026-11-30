import CryptoKit
import Foundation
import Observation

/// Tanıma modelinin sabitleri (ölçümde kullanılan `ggml-base-ar-quran-q5_0.bin`, tarteel-ai/whisper-base-ar-quran, Apache 2.0).
nonisolated enum ReciteModel {
  static let fileName = "ggml-base-ar-quran-q5_0.bin"
  static let url = URL(string: "https://salah-app.com/models/ggml-base-ar-quran-q5_0.bin")!
  static let sizeBytes: Int64 = 55_295_433
  static let sha256 = "1eb6255686651cb496e7ef52bc15c4f4f3fe197af6eea40eeb60e9f212a96950"
  static let sizeLabel = "55 MB"

  /// Katalogdaki (`reciteModel`) güncel model bilgisi; katalogda yoksa yukarıdaki sabitler.
  struct Info: Equatable {
    var url: URL
    var sizeBytes: Int64
    var sha256: String

    var sizeLabel: String { "\(max(1, Int((Double(sizeBytes) / 1_000_000).rounded()))) MB" }
  }

  @MainActor static var current: Info {
    if let info = LearnCatalogStore.shared.catalog.reciteModel, let url = URL(string: info.url), info.sha256.count == 64 {
      return Info(url: url, sizeBytes: info.size, sha256: info.sha256)
    }
    return Info(url: url, sizeBytes: sizeBytes, sha256: sha256)
  }
}

/// Model dosyasını getirir. Üretimde URLSession; testte sahte.
nonisolated protocol ReciteModelFetching: Sendable {
  /// Dosyayı `destination`a yazar; ilerleme 0...1. İptalde `CancellationError` fırlatır.
  func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws
}

nonisolated final class URLSessionReciteFetcher: NSObject, ReciteModelFetching, URLSessionDownloadDelegate, @unchecked Sendable {
  private let onProgress = NSLockedBox<(@Sendable (Double) -> Void)?>(nil)

  func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
    onProgress.set(progress)
    defer { onProgress.set(nil) }
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    let (temp, response) = try await URLSession.shared.download(for: request, delegate: self)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      try? FileManager.default.removeItem(at: temp)
      throw URLError(.badServerResponse)
    }
    try? FileManager.default.removeItem(at: destination)
    try FileManager.default.moveItem(at: temp, to: destination)
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : ReciteModel.sizeBytes
    onProgress.get()?(min(1, Double(totalBytesWritten) / Double(total)))
  }

  nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

/// Küçük kilitli kutu (indirme ilerleme geri çağrısı için).
nonisolated final class NSLockedBox<T>: @unchecked Sendable {
  private let lock = NSLock()
  private var value: T
  init(_ value: T) { self.value = value }
  func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
  func set(_ new: T) { lock.lock(); value = new; lock.unlock() }
}

/// Tanıma modeli: yok / iniyor (%) / doğrulanıyor / hazır / hata. İndirme, SHA-256 doğrulama, silme.
/// Dosya Application Support altında, yedekten hariç. Debug: `-SalahDebugReciteModel <yol>` yerel dosyayı kullanır.
@MainActor
@Observable
final class ReciteModelStore {
  static let shared = ReciteModelStore()

  enum Failure: Equatable { case network, verification, storage }
  enum State: Equatable {
    case missing
    case downloading(Double)
    case verifying
    case ready
    case failed(Failure)
  }

  private(set) var state: State = .missing
  let directory: URL
  @ObservationIgnored private let fetcher: ReciteModelFetching
  @ObservationIgnored private let injectedSHA: String?
  @ObservationIgnored private let debugPath: String?
  @ObservationIgnored private var task: Task<Void, Never>?

  init(
    directory: URL = ReciteModelStore.defaultDirectory, fetcher: ReciteModelFetching = URLSessionReciteFetcher(), expectedSHA: String? = nil,
    debugPath: String? = DebugLaunch.reciteModel
  ) {
    self.directory = directory
    self.fetcher = fetcher
    self.injectedSHA = expectedSHA
    self.debugPath = debugPath
    refresh()
  }

  static var defaultDirectory: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ReciteModel", isDirectory: true)
  }

  /// İndirilen modelin yeri.
  var storedURL: URL { directory.appendingPathComponent(ReciteModel.fileName) }

  /// Tanıyıcının açacağı dosya: debug yerel yolu varsa o, yoksa indirilen. Hazır değilse nil.
  var path: String? {
    guard state == .ready else { return nil }
    if let debugPath, FileManager.default.fileExists(atPath: debugPath) { return debugPath }
    return storedURL.path
  }

  var isReady: Bool { state == .ready }

  /// Diskteki duruma göre durumu yeniler (indirme sürerken dokunmaz).
  func refresh() {
    switch state {
    case .downloading, .verifying: return
    default: break
    }
    if let debugPath, FileManager.default.fileExists(atPath: debugPath) { state = .ready; return }
    let size = (try? FileManager.default.attributesOfItem(atPath: storedURL.path)[.size] as? Int64) ?? nil
    state = size == ReciteModel.current.sizeBytes ? .ready : .missing
  }

  func download() {
    switch state {
    case .downloading, .verifying, .ready: return
    default: break
    }
    state = .downloading(0)
    task = Task { [weak self] in await self?.run() }
  }

  func cancel() {
    task?.cancel()
    task = nil
    if case .downloading = state { state = .missing }
  }

  /// Testte indirmenin bitmesini beklemek için.
  func waitForDownload() async { await task?.value }

  private func run() async {
    let fm = FileManager.default
    let partial = directory.appendingPathComponent(ReciteModel.fileName + ".part")
    do {
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      state = .failed(.storage)
      return
    }
    do {
      try await fetcher.fetch(ReciteModel.current.url, to: partial) { [weak self] value in
        Task { @MainActor in
          guard let self, case .downloading = self.state else { return }
          self.state = .downloading(value)
        }
      }
    } catch {
      try? fm.removeItem(at: partial)
      if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { state = .missing } else { state = .failed(.network) }
      return
    }
    if Task.isCancelled { try? fm.removeItem(at: partial); state = .missing; return }
    state = .verifying
    let expected = injectedSHA ?? ReciteModel.current.sha256
    let digest = await Task.detached(priority: .utility) { Self.sha256(of: partial) }.value
    guard digest == expected else {
      try? fm.removeItem(at: partial)
      state = .failed(.verification)
      return
    }
    do {
      try? fm.removeItem(at: storedURL)
      try fm.moveItem(at: partial, to: storedURL)
      var url = storedURL
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? url.setResourceValues(values)
      state = .ready
    } catch {
      try? fm.removeItem(at: partial)
      state = .failed(.storage)
    }
  }

  /// Dosyayı (yalnız indirileni) siler; hata durumunu da temizler.
  func delete() {
    task?.cancel()
    task = nil
    ReciteEngine.shared.unload()
    try? FileManager.default.removeItem(at: storedURL)
    try? FileManager.default.removeItem(at: directory.appendingPathComponent(ReciteModel.fileName + ".part"))
    state = .missing
    refresh()
  }

  nonisolated static func sha256(of url: URL) -> String? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
      do {
        // Dosya sonunda `read` nil (ya da boş) döner.
        guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
        hasher.update(data: chunk)
      } catch {
        return nil
      }
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
