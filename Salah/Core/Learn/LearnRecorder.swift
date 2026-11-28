import AVFoundation
import Foundation
import Observation

/// "Kaydet ve karşılaştır": kısa kayıt (en fazla 15 sn) geçici dosyaya yazılır, kullanıcı kendini dinler. Hiçbir yere gönderilmez.
/// Adımdan çıkınca (`discard`) dosya silinir.
@MainActor
@Observable
final class LearnRecorder: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
  enum Phase: Equatable { case idle, recording, recorded, playing }
  enum Permission: Equatable { case undetermined, granted, denied }

  static let maxSeconds: TimeInterval = 15

  private(set) var phase: Phase = .idle
  private(set) var permission: Permission = LearnRecorder.currentPermission
  private(set) var failed = false
  @ObservationIgnored private var recorder: AVAudioRecorder?
  @ObservationIgnored private var player: AVAudioPlayer?
  @ObservationIgnored private var file: URL?

  static var currentPermission: Permission {
    switch AVAudioApplication.shared.recordPermission {
    case .granted: .granted
    case .denied: .denied
    default: .undetermined
    }
  }

  /// Kaydı 16 kHz mono float'a çözer ve baştaki/sondaki sessizliği kırpar ("Kelimeleri kontrol et"); dosya dışında bir yere yazılmaz.
  func recordedSamples() -> [Float]? {
    guard let file, let samples = ReciteAudio.decode(url: file) else { return nil }
    return ReciteAudio.trimSilence(samples)
  }

  func refreshPermission() { permission = Self.currentPermission }

  /// İzin sorulmadıysa sorar; verildiyse true.
  func requestPermission() async -> Bool {
    if permission == .undetermined {
      let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
      }
      permission = granted ? .granted : .denied
    }
    return permission == .granted
  }

  func start() async {
    guard phase != .recording, await requestPermission() else { return }
    stopPlayback()
    LearnAudioPlayer.shared.stop()
    QuranAudioPlayer.shared.stop()
    failed = false
    discardFile()
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("learn-rec-\(UUID().uuidString).m4a")
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
    ]
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
      try session.setActive(true)
      let rec = try AVAudioRecorder(url: url, settings: settings)
      rec.delegate = self
      guard rec.record(forDuration: Self.maxSeconds) else { throw CocoaError(.fileWriteUnknown) }
      recorder = rec
      file = url
      phase = .recording
    } catch {
      failed = true
      phase = .idle
    }
  }

  func stopRecording() {
    guard phase == .recording else { return }
    recorder?.stop()
    recorder = nil
    phase = file == nil ? .idle : .recorded
  }

  func play() {
    guard phase == .recorded, let file else { return }
    LearnAudioPlayer.shared.stop()
    QuranAudioPlayer.shared.stop()
    do {
      try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
      let p = try AVAudioPlayer(contentsOf: file)
      p.delegate = self
      guard p.play() else { throw CocoaError(.fileReadUnknown) }
      player = p
      phase = .playing
    } catch {
      failed = true
    }
  }

  func stopPlayback() {
    player?.stop()
    player = nil
    if phase == .playing { phase = .recorded }
  }

  /// Adımdan çıkış: çalmayı ve kaydı durdurur, geçici dosyayı siler.
  func discard() {
    recorder?.stop()
    recorder = nil
    player?.stop()
    player = nil
    discardFile()
    phase = .idle
  }

  private func discardFile() {
    if let file { try? FileManager.default.removeItem(at: file) }
    file = nil
  }

  nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    Task { @MainActor in
      guard phase == .recording else { return }
      self.recorder = nil
      phase = flag && file != nil ? .recorded : .idle
      if !flag { failed = true }
    }
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in
      self.player = nil
      if phase == .playing { phase = .recorded }
    }
  }
}
