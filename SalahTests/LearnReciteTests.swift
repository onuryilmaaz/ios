import Foundation
import Testing
@testable import Salah

/// Kur'an Öğren Faz 3: okuyuş tanıma. Hizalama vektörleri (align.py ile aynı 21 vaka), normalize, model durum makinesi,
/// sonuç özeti. whisper çalıştırılmaz (model dosyası yok); ağ yok.
struct ReciteAlignTests {
  private struct Vectors: Decodable {
    struct Case: Decodable {
      var name: String
      var expected: String
      var recognized: String
      var threshold_milli: Int
      var expected_normalized: [String]
      var recognized_normalized: [String]
      var statuses: [String]
      var extras: [String]
    }
    var cases: [Case]
  }

  private func vectors() throws -> [Vectors.Case] {
    let url = try #require(Bundle(for: BundleToken.self).url(forResource: "align-vectors", withExtension: "json"))
    return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url)).cases
  }

  @Test func alignmentMatchesAllVectors() throws {
    let cases = try vectors()
    #expect(cases.count == 21)
    for c in cases {
      #expect(ReciteAlign.normalize(c.expected) == c.expected_normalized, "normalize expected: \(c.name)")
      #expect(ReciteAlign.normalize(c.recognized) == c.recognized_normalized, "normalize recognized: \(c.name)")
      let result = ReciteAlign.align(expected: c.expected, recognized: c.recognized, thresholdMilli: c.threshold_milli)
      #expect(result.words.map(\.status.rawValue) == c.statuses, "statuses: \(c.name)")
      #expect(result.words.map(\.expected) == c.expected_normalized, "word order: \(c.name)")
      #expect(result.extras == c.extras, "extras: \(c.name)")
    }
  }

  @Test func normalizeRules() {
    #expect(ReciteAlign.normalizeWord("ٱللَّهُ") == "الله")
    #expect(ReciteAlign.normalizeWord("رَحْمَٰنِ") == "رحمن")
    #expect(ReciteAlign.normalizeWord("مُؤْمِنِينَ") == "ءمنين" || ReciteAlign.normalizeWord("مُؤْمِنِينَ") == "مءمنين")
    #expect(ReciteAlign.normalizeWord("هَٰذَا") == "هذا")
    #expect(ReciteAlign.normalizeWord("۝") == "")
    #expect(ReciteAlign.normalize("  قُلْ   ۝  هُوَ ") == ["قل", "هو"])
    #expect(ReciteAlign.normalize("") == [])
  }

  @Test func closeThresholdIsIntegerArithmetic() {
    #expect(ReciteAlign.isClose("ابجد", "ابجه", thresholdMilli: 250))  // 1/4 = 250
    #expect(!ReciteAlign.isClose("ابج", "ابد", thresholdMilli: 250))  // 1/3 > 250
    #expect(ReciteAlign.wordDistanceMilli("ابجد", "ابجه") == 250)
  }

  @Test func summaryCountsAndSourceMapping() {
    // 5 kelime, biri atlanmış; "۝" belirteci kaynaktan elenir (özgün yazımlar korunur).
    let expected = "قُلْ هُوَ ٱللَّهُ أَحَدٌ ۝ ٱلصَّمَدُ"
    let result = ReciteResult.make(expected: expected, heard: "قل هو الله الصمد")
    #expect(result.words.count == 5)
    #expect(result.words.map(\.source).first == "قُلْ" && result.words.map(\.source).last == "ٱلصَّمَدُ")
    #expect(result.summary.expectedCount == 5 && result.summary.skipped == 1 && result.summary.extras == 0)
    #expect(result.summary.matched == 4)
    #expect(result.words[3].status == .skipped && result.words[3].heard == nil)

    // Fazladan duyulan kelime ayrı sayılır.
    let extra = ReciteResult.make(expected: "قل هو الله احد", heard: "قل هو الله احد ثم")
    #expect(extra.summary.matched == 4 && extra.summary.extras == 1 && extra.extras == ["ثم"])

    let different = ReciteResult.make(expected: "قل هو الله احد", heard: "قل هو الله ربك")
    #expect(different.summary.matched == 3 && different.summary.different == 1)
    #expect(different.words[3].heard == "ربك")
    #expect(ReciteAlign.wer(.init(words: [], extras: [], summary: different.summary)) == 0.25)
  }

  @Test func nextTargetFollowsPresetsThenVerses() {
    #expect(ReciteTargets.next(after: TopicRef(s: 1, a: 1), verseCount: 7) == TopicRef(s: 1, a: 2))
    #expect(ReciteTargets.next(after: TopicRef(s: 1, a: 7), verseCount: 7) == TopicRef(s: 112, a: 1, to: 4))
    #expect(ReciteTargets.next(after: TopicRef(s: 2, a: 255), verseCount: 286) == nil)
    #expect(ReciteTargets.next(after: TopicRef(s: 2, a: 10), verseCount: 286) == TopicRef(s: 2, a: 11))
    #expect(ReciteTargets.next(after: TopicRef(s: 3, a: 200), verseCount: 200) == nil)
  }

  @Test func trimSilenceKeepsSpeechWithPadding() {
    let rate = ReciteAudio.sampleRate
    var samples = [Float](repeating: 0, count: Int(rate))  // 1 sn sessizlik
    samples += (0..<Int(rate)).map { 0.3 * sin(Float($0) * 0.05) }  // 1 sn ses
    samples += [Float](repeating: 0, count: Int(rate))  // 1 sn sessizlik
    let trimmed = ReciteAudio.trimSilence(samples)
    #expect(trimmed.count > Int(rate) && trimmed.count < Int(rate * 1.6))
    #expect(ReciteAudio.trimSilence([Float](repeating: 0, count: 32_000)).isEmpty)
  }
}

private final class BundleToken {}

// MARK: - Model durum makinesi

private struct FakeFetcher: ReciteModelFetching {
  enum Mode { case succeed(Data), fail, hang }
  var mode: Mode

  func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
    switch mode {
    case .succeed(let data):
      progress(0.5)
      try data.write(to: destination)
      progress(1)
    case .fail:
      throw URLError(.notConnectedToInternet)
    case .hang:
      try await Task.sleep(for: .seconds(30))
    }
  }
}

@MainActor
struct ReciteModelStoreTests {
  private func makeDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("recite-test-\(UUID().uuidString)", isDirectory: true)
  }

  private func sha(_ data: Data) throws -> String {
    let dir = makeDirectory()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("x")
    try data.write(to: file)
    return try #require(ReciteModelStore.sha256(of: file))
  }

  @Test func sha256IsStreamedCorrectly() throws {
    // "abc" için bilinen SHA-256.
    #expect(try sha(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  @Test func successfulDownloadBecomesReady() async throws {
    let data = Data("model-bytes".utf8)
    let store = ReciteModelStore(directory: makeDirectory(), fetcher: FakeFetcher(mode: .succeed(data)), expectedSHA: try sha(data), debugPath: nil)
    #expect(store.state == .missing && store.path == nil)
    store.download()
    #expect(store.state == .downloading(0))
    await store.waitForDownload()
    #expect(store.state == .ready)
    #expect(store.path == store.storedURL.path)
    #expect(FileManager.default.fileExists(atPath: store.storedURL.path))
    store.delete()
    #expect(store.state == .missing && !FileManager.default.fileExists(atPath: store.storedURL.path))
  }

  @Test func verificationMismatchDeletesFileAndFails() async throws {
    let store = ReciteModelStore(
      directory: makeDirectory(), fetcher: FakeFetcher(mode: .succeed(Data("bad".utf8))), expectedSHA: String(repeating: "0", count: 64), debugPath: nil)
    store.download()
    await store.waitForDownload()
    #expect(store.state == .failed(.verification))
    #expect(!FileManager.default.fileExists(atPath: store.storedURL.path))
    #expect(!FileManager.default.fileExists(atPath: store.directory.appendingPathComponent(ReciteModel.fileName + ".part").path))
    #expect(store.path == nil)
  }

  @Test func networkFailureReportsAndCanRetry() async throws {
    let store = ReciteModelStore(directory: makeDirectory(), fetcher: FakeFetcher(mode: .fail), expectedSHA: String(repeating: "0", count: 64), debugPath: nil)
    store.download()
    await store.waitForDownload()
    #expect(store.state == .failed(.network))
    store.download()  // hata sonrası yeniden denenebilir
    #expect(store.state == .downloading(0))
    store.cancel()
    #expect(store.state == .missing)
  }

  @Test func cancelReturnsToMissing() async throws {
    let store = ReciteModelStore(directory: makeDirectory(), fetcher: FakeFetcher(mode: .hang), expectedSHA: String(repeating: "0", count: 64), debugPath: nil)
    store.download()
    store.cancel()
    await store.waitForDownload()
    #expect(store.state == .missing)
  }

  @Test func debugPathMakesModelReady() throws {
    let dir = makeDirectory()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("local.bin")
    try Data("x".utf8).write(to: file)
    let store = ReciteModelStore(directory: dir, fetcher: FakeFetcher(mode: .fail), debugPath: file.path)
    #expect(store.state == .ready && store.path == file.path)
  }
}
