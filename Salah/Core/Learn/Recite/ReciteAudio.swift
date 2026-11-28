import AVFoundation
import Foundation

/// Tanıma sesi: 16 kHz mono float. Yeniden örnekleme, sessizlik kırpma, dosyadan çözme. Hepsi bellekte.
nonisolated enum ReciteAudio {
  static let sampleRate: Double = 16_000
  /// En uzun kayıt (saniye).
  static let maxSeconds: Double = 60

  /// Baştaki ve sondaki sessizliği kırpar (20 ms'lik çerçeveler, tepe enerjinin yüzde 5'i eşik, 0,2 sn pay bırakılır).
  /// Hiç ses yoksa (eşik altı) boş döner.
  static func trimSilence(_ samples: [Float], sampleRate: Double = ReciteAudio.sampleRate) -> [Float] {
    let frame = max(1, Int(sampleRate * 0.02))
    guard samples.count >= frame else { return [] }
    var energies: [Float] = []
    var i = 0
    while i + frame <= samples.count {
      var sum: Float = 0
      for k in i..<(i + frame) { sum += samples[k] * samples[k] }
      energies.append((sum / Float(frame)).squareRoot())
      i += frame
    }
    let peak = energies.max() ?? 0
    guard peak >= 0.004 else { return [] }
    let threshold = max(0.003, peak * 0.05)
    guard let first = energies.firstIndex(where: { $0 >= threshold }), let last = energies.lastIndex(where: { $0 >= threshold }) else { return [] }
    let pad = Int(sampleRate * 0.2)
    let from = max(0, first * frame - pad)
    let to = min(samples.count, (last + 1) * frame + pad)
    return Array(samples[from..<to])
  }

  /// Bir ses tamponunu 16 kHz mono float'a çevirir.
  static func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter, to format: AVAudioFormat) -> [Float] {
    let ratio = format.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return [] }
    var supplied = false
    var error: NSError?
    converter.convert(to: out, error: &error) { _, status in
      if supplied { status.pointee = .noDataNow; return nil }
      supplied = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, let channel = out.floatChannelData?[0] else { return [] }
    return Array(UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
  }

  static var targetFormat: AVAudioFormat { AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)! }

  /// Ses dosyasını (kaydet-karşılaştır kaydı gibi) 16 kHz mono float'a çözer.
  static func decode(url: URL) -> [Float]? {
    guard let file = try? AVAudioFile(forReading: url) else { return nil }
    let format = targetFormat
    guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else { return nil }
    var all: [Float] = []
    let chunk: AVAudioFrameCount = 16_384
    while file.framePosition < file.length {
      guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { return nil }
      do { try file.read(into: buffer, frameCount: chunk) } catch { return nil }
      if buffer.frameLength == 0 { break }
      all += convert(buffer, using: converter, to: format)
    }
    return all.isEmpty ? nil : Array(all.prefix(Int(maxSeconds * sampleRate)))
  }
}
