#if DEBUG
import AVFoundation
import SwiftUI

/// Yalnız Debug: `-SalahDebugRoute learn-recite-bench -SalahDebugReciteModel <model> -SalahDebugReciteWav <a.wav,b.wav,...>`.
/// Model yüklü iken 16 kHz mono WAV dosyalarını tanır; süreyi, metni ve hizalamayı ekrana ve stdout'a yazar.
/// Beklenen metin dosya adındaki `_SSSAAA__` anahtarından: önce tanıma ölçüm klasöründeki metin dosyası, yoksa uygulamanın ayet kaynağı.
struct LearnReciteBenchView: View {
  @Environment(\.tokens) private var tokens
  @State private var lines: [String] = ["..."]

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: "learn-recite-bench")
      ScrollView {
        Text(lines.joined(separator: "\n")).font(.system(size: 12, design: .monospaced)).foregroundStyle(tokens.textPrimary)
          .frame(maxWidth: .infinity, alignment: .leading).padding(16).textSelection(.enabled)
      }
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .task { await run() }
  }

  private func emit(_ line: String) {
    print("[recite-bench] \(line)"); fflush(stdout)
    if lines == ["..."] { lines = [] }
    lines.append(line)
  }

  static func readWav(_ path: String) -> [Float]? {
    guard let data = FileManager.default.contents(atPath: path), data.count > 44 else { return nil }
    var pos = 12
    while pos + 8 <= data.count {
      let id = String(decoding: data[pos..<pos + 4], as: UTF8.self)
      let size = Int(data[pos + 4..<pos + 8].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
      if id == "data" {
        let end = min(data.count, pos + 8 + size)
        let bytes = data[pos + 8..<end]
        return stride(from: bytes.startIndex, to: bytes.endIndex - 1, by: 2).map { i in
          Float(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8)) / 32768
        }
      }
      pos += 8 + size + (size & 1)
    }
    return nil
  }

  private func expectedText(_ name: String) async -> String? {
    guard let range = name.range(of: #"_(\d{3})(\d{3})__"#, options: .regularExpression) else { return nil }
    let key = name[range].dropFirst().dropLast(2)
    guard let s = Int(key.prefix(3)), let a = Int(key.suffix(3)) else { return nil }
    let local = "/Users/onur/Desktop/salah/scratchpad-learn/tanima/text/\(s)-\(a).json"
    if let data = FileManager.default.contents(atPath: local),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let verses = json["verses"] as? [[String: Any]],
      let text = verses.first?["text_imlaei"] as? String
    { return text }
    return await VerseTextCache.load(TopicRef(s: s, a: a))?.arabic
  }

  private func run() async {
    guard let model = ReciteModelStore.shared.path else { emit("model yok (-SalahDebugReciteModel)"); return }
    guard let list = DebugLaunch.reciteWav?.split(separator: ",").map(String.init), !list.isEmpty else { emit("wav yok (-SalahDebugReciteWav)"); return }
    emit("model: \(model)")
    #if targetEnvironment(simulator)
      emit("ortam: simulator (CPU, Metal kapali)")
    #else
      emit("ortam: cihaz (Metal)")
    #endif
    for path in list {
      let name = (path as NSString).lastPathComponent
      guard let pcm = Self.readWav(path) else { emit("\(name): WAV okunamadi"); continue }
      do {
        let heard = try await ReciteEngine.shared.transcribe(pcm, modelPath: model)
        let timing = ReciteEngine.shared.timing
        emit(String(format: "%@: ses %.1f sn, yukleme %.2f sn, tanima %.2f sn", name, Double(pcm.count) / 16000, timing.loadSeconds, timing.transcribeSeconds))
        emit("  duyulan: \(heard)")
        if let expected = await expectedText(name) {
          let result = ReciteResult.make(expected: expected, heard: heard)
          let s = result.summary
          emit(String(format: "  WER %.1f%% (yakin tolerans %.1f%%), eslesen %d/%d, yakin %d, farkli %d, atlanan %d, fazla %d",
            ReciteAlign.wer(.init(words: [], extras: [], summary: s)) * 100, ReciteAlign.wer(.init(words: [], extras: [], summary: s), lenient: true) * 100,
            s.matched, s.expectedCount, s.close, s.different, s.skipped, s.extras))
          emit("  durumlar: " + result.words.map { "\($0.source):\($0.status.rawValue)" }.joined(separator: " "))
        } else {
          emit("  beklenen metin bulunamadi")
        }
      } catch {
        emit("\(name): hata \(error)")
      }
    }
    emit("bitti")
  }
}
#endif
