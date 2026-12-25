import Foundation
import Observation

extension DebugLaunch {
  /// -SalahDebugReciteModel <yol>: indirme yerine yerel model dosyası (yalnız Debug).
  static var reciteModel: String? {
    #if DEBUG
      UserDefaults.standard.string(forKey: "SalahDebugReciteModel")
    #else
      nil
    #endif
  }

  /// -SalahDebugReciteWav <yol>: `learn-recite-bench` için 16 kHz mono WAV (yalnız Debug).
  static var reciteWav: String? {
    #if DEBUG
      UserDefaults.standard.string(forKey: "SalahDebugReciteWav")
    #else
      nil
    #endif
  }
}

/// Okuyuş sonucu: ayetin her kelimesi (ekrandaki özgün yazımıyla) durumuyla; fazladan duyulanlar ve özet.
struct ReciteResult: Equatable, Sendable {
  struct Word: Equatable, Sendable {
    var source: String
    var status: ReciteAlign.Status
    /// Duyulan kelime (yalnız "farklı" için).
    var heard: String?
    /// Eşleşti sayılır (tam ya da yakın).
    var matched: Bool { status == .correct || status == .close }
  }

  var words: [Word]
  var extras: [String]
  var summary: ReciteAlign.Summary
  /// Modelin ham çıktısı (yalnız bench gösterir).
  var heardText: String

  /// Beklenen metni (özgün yazımla) ve tanınan metni karşılaştırır.
  static func make(expected: String, heard: String) -> ReciteResult {
    let source = ReciteAlign.normalizedWithSource(expected)
    let alignment = ReciteAlign.align(expectedWords: source.map(\.normalized), recognizedWords: ReciteAlign.normalize(heard))
    let words = zip(source, alignment.words).map { src, word in
      Word(source: src.source, status: word.status, heard: word.status == .different ? word.recognized : nil)
    }
    return ReciteResult(words: words, extras: alignment.extras, summary: alignment.summary, heardText: heard)
  }
}

/// Seçilebilir ayet listesi ve son çalışılanlar.
enum ReciteTargets {
  /// Hazır liste (katalogdaki `recite` ünitesi): bugün Fâtiha 1-7 (ayet ayet), İhlâs, Felak, Nâs, Kevser, Asr (sure bütün), Âyetü'l-Kürsî.
  static var presets: [TopicRef] {
    for unit in LearnCatalogStore.shared.catalog.units(.recite) {
      if case .recite(let list, _) = unit.source { return list.map(\.topic) }
    }
    return []
  }

  private static let recentKey = "@salah_learn_recite_recent"
  private static let recentLimit = 6

  static func recent() -> [TopicRef] { LocalStore.decode([TopicRef].self, recentKey) ?? [] }

  static func remember(_ target: TopicRef) {
    var list = recent().filter { $0 != target }
    list.insert(target, at: 0)
    LocalStore.encode(Array(list.prefix(recentLimit)), for: recentKey)
  }

  /// Sonraki hedef: hazır listedeyse listedeki sonraki, değilse aynı surede sonraki ayet (sure bitince nil).
  static func next(after target: TopicRef, verseCount: Int?) -> TopicRef? {
    if let i = presets.firstIndex(of: target) { return i + 1 < presets.count ? presets[i + 1] : nil }
    guard let verseCount, target.to < verseCount else { return nil }
    return TopicRef(s: target.s, a: target.to + 1)
  }
}

/// Okuma ekranının durumu: ayet metni, kayıt, tanıma, sonuç. Ses kaydedilmez; yalnız bellekte tutulur ve işlemden sonra atılır.
@MainActor
@Observable
final class ReciteReadingModel {
  enum Phase: Equatable { case loading, ready, recording, transcribing, result }
  enum Problem: Equatable { case verse, noSpeech, engine }

  private(set) var target: TopicRef
  private(set) var phase: Phase = .loading
  private(set) var problem: Problem?
  private(set) var expected = ""
  private(set) var result: ReciteResult?
  private(set) var title = ""
  let recorder = ReciteRecorder()
  @ObservationIgnored private var task: Task<Void, Never>?

  init(target: TopicRef) {
    self.target = target
    recorder.onAutoStop = { [weak self] in self?.stopRecording() }
  }

  func setTarget(_ next: TopicRef) {
    cancel()
    target = next
    expected = ""
    result = nil
    problem = nil
    phase = .loading
  }

  func loadVerse() async {
    guard expected.isEmpty else { if phase == .loading { phase = .ready }; return }
    guard let text = await VerseTextCache.load(target, limit: 8), !text.arabic.isEmpty else {
      problem = .verse
      phase = .ready
      return
    }
    expected = text.arabic
    title = text.source
    problem = nil
    phase = .ready
  }

  /// Kayıt düğmesi: başlat / bitir.
  func toggle() {
    switch phase {
    case .recording: stopRecording()
    case .ready, .result:
      guard !expected.isEmpty else { return }
      result = nil
      problem = nil
      Task {
        await recorder.start()
        if recorder.phase == .recording { phase = .recording } else if recorder.failed { problem = .engine }
      }
    default: break
    }
  }

  func stopRecording() {
    guard phase == .recording else { return }
    let samples = recorder.stop()
    process(samples)
  }

  /// Hazır örnekleri (kaydet-karşılaştır kaydı gibi) tanır.
  func process(_ samples: [Float]) {
    guard samples.count >= Int(ReciteAudio.sampleRate * 0.4) else {
      problem = .noSpeech
      phase = .ready
      return
    }
    guard let path = ReciteModelStore.shared.path else { problem = .engine; phase = .ready; return }
    phase = .transcribing
    let expected = expected
    task = Task { [weak self] in
      do {
        let heard = try await ReciteEngine.shared.transcribe(samples, modelPath: path)
        guard let self, !Task.isCancelled else { return }
        let outcome = ReciteResult.make(expected: expected, heard: heard)
        if ReciteAlign.normalize(heard).isEmpty {
          problem = .noSpeech
          phase = .ready
        } else {
          result = outcome
          phase = .result
          ReciteTargets.remember(target)
          Haptics.notify(.success)
        }
      } catch is CancellationError {
      } catch {
        guard let self else { return }
        problem = .engine
        phase = .ready
      }
    }
  }

  func cancel() {
    task?.cancel()
    task = nil
    recorder.cancel()
  }

  /// Arka plana geçiş: süren kayıt atılır, mikrofon kapanır.
  func discardRecording() {
    guard phase == .recording else { return }
    recorder.cancel()
    phase = .ready
  }

  /// Ekrandan çıkış: işlemi iptal eder ve modeli bellekten bırakır.
  func leave() {
    cancel()
    ReciteEngine.shared.unload()
  }
}
