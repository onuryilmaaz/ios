import AVFoundation
import Foundation
import Observation

/// Okuyuşu dinletmek için mikrofon yakalama: 16 kHz mono float, yalnız bellekte (dosya yazılmaz), en fazla 60 sn.
@MainActor
@Observable
final class ReciteRecorder {
  enum Phase: Equatable { case idle, recording }

  private(set) var phase: Phase = .idle
  private(set) var permission: LearnRecorder.Permission = LearnRecorder.currentPermission
  private(set) var failed = false
  /// 0...1 seviye göstergesi.
  private(set) var level: Double = 0
  private(set) var elapsed: TimeInterval = 0
  /// Süre dolunca kendiliğinden durduğunda çağrılır.
  @ObservationIgnored var onAutoStop: (() -> Void)?

  @ObservationIgnored private let engine = AVAudioEngine()
  @ObservationIgnored private let store = SampleStore()
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var startedAt: Date?

  func refreshPermission() { permission = LearnRecorder.currentPermission }

  func requestPermission() async -> Bool {
    if permission == .undetermined {
      let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
      }
      permission = granted ? .granted : .denied
    }
    return permission == .granted
  }

  private var starting = false

  func start() async {
    guard phase == .idle, !starting else { return }
    starting = true
    defer { starting = false }
    guard await requestPermission(), phase == .idle else { return }
    LearnAudioPlayer.shared.stop()
    QuranAudioPlayer.shared.stop()
    failed = false
    store.reset()
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
      try session.setActive(true)
      let input = engine.inputNode
      let inputFormat = input.outputFormat(forBus: 0)
      let target = ReciteAudio.targetFormat
      guard inputFormat.sampleRate > 0, let converter = AVAudioConverter(from: inputFormat, to: target) else { throw CocoaError(.featureUnsupported) }
      let store = self.store
      input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat, block: Self.tapBlock(converter: converter, target: target, store: store))
      engine.prepare()
      try engine.start()
      phase = .recording
      level = 0
      elapsed = 0
      startedAt = Date()
      timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.tick() }
      }
    } catch {
      engine.inputNode.removeTap(onBus: 0)
      failed = true
      phase = .idle
    }
  }

  /// Ses iş parçacığında çalışır; ana aktöre bağlı olmamalı.
  private nonisolated static func tapBlock(converter: AVAudioConverter, target: AVAudioFormat, store: SampleStore) -> AVAudioNodeTapBlock {
    nonisolated(unsafe) let converter = converter
    return { buffer, _ in
      store.append(ReciteAudio.convert(buffer, using: converter, to: target))
    }
  }

  private func tick() {
    guard phase == .recording, let startedAt else { return }
    elapsed = Date().timeIntervalSince(startedAt)
    // Konuşma seviyesi yaklaşık -50...-10 dB aralığına yayılır.
    let rms = Double(store.recentRMS())
    let db = 20 * log10(max(rms, 0.000_01))
    level = min(1, max(0, (db + 50) / 40))
    if elapsed >= ReciteAudio.maxSeconds {
      onAutoStop?()
    }
  }

  /// Kaydı bitirir; sessizliği kırpılmış 16 kHz mono örnekleri döndürür (ses yoksa boş).
  func stop() -> [Float] {
    guard phase == .recording else { return [] }
    finish()
    return ReciteAudio.trimSilence(Array(store.samples().prefix(Int(ReciteAudio.maxSeconds * ReciteAudio.sampleRate))))
  }

  /// Kaydı atar (ekrandan çıkış).
  func cancel() {
    if phase == .recording { finish() }
    store.reset()
  }

  private func finish() {
    timer?.invalidate()
    timer = nil
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    phase = .idle
    level = 0
  }
}

/// Ses iş parçacığından yazılan örnek deposu.
private nonisolated final class SampleStore: @unchecked Sendable {
  private let lock = NSLock()
  private var data: [Float] = []

  nonisolated func reset() { lock.lock(); data.removeAll(keepingCapacity: false); lock.unlock() }
  nonisolated func append(_ samples: [Float]) {
    lock.lock()
    if data.count < Int(ReciteAudio.maxSeconds * ReciteAudio.sampleRate) + 16_000 { data += samples }
    lock.unlock()
  }
  nonisolated func samples() -> [Float] { lock.lock(); defer { lock.unlock() }; return data }
  nonisolated func recentRMS() -> Float {
    lock.lock(); defer { lock.unlock() }
    let n = min(data.count, 1600)
    guard n > 0 else { return 0 }
    var sum: Float = 0
    for k in (data.count - n)..<data.count { sum += data[k] * data[k] }
    return (sum / Float(n)).squareRoot()
  }
}
