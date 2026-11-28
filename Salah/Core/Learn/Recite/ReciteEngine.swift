import Foundation
import os
import whisper

/// Cihaz içi tanıma (whisper.cpp). Ses yalnız bellekte işlenir, hiçbir yere gönderilmez.
/// Parametreler ölçümdekiyle aynı: dil `ar`, çeviri yok, greedy, başlangıç metni yok, zaman damgası yok, iş parçacığı min(4, çekirdek).
nonisolated final class ReciteEngine: @unchecked Sendable {
  static let shared = ReciteEngine()

  enum EngineError: Error { case modelLoad, run, noAudio }

  struct Timing: Sendable {
    var loadSeconds: Double
    var transcribeSeconds: Double
  }

  private let queue = DispatchQueue(label: "com.onur6541.salah.recite", qos: .userInitiated)
  private var context: OpaquePointer?
  private var loadedPath: String?
  private let cancelled = OSAllocatedUnfairLock(initialState: false)
  /// Son çağrının süreleri (bench için).
  private let lastTiming = OSAllocatedUnfairLock(initialState: Timing(loadSeconds: 0, transcribeSeconds: 0))

  var timing: Timing { lastTiming.withLock { $0 } }

  /// Modeli (gerekirse) yükler ve 16 kHz mono float örnekleri metne çevirir. İptal edilirse `CancellationError`.
  func transcribe(_ pcm16kMono: [Float], modelPath: String) async throws -> String {
    guard !pcm16kMono.isEmpty else { throw EngineError.noAudio }
    cancelled.withLock { $0 = false }
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        queue.async { [self] in
          do { continuation.resume(returning: try run(pcm16kMono, modelPath: modelPath)) } catch { continuation.resume(throwing: error) }
        }
      }
    } onCancel: {
      cancelled.withLock { $0 = true }
    }
  }

  func unload() {
    queue.async { [self] in
      if let context { whisper_free(context) }
      context = nil
      loadedPath = nil
    }
  }

  private func run(_ pcm: [Float], modelPath: String) throws -> String {
    if cancelled.withLock({ $0 }) { throw CancellationError() }
    var loadSeconds = 0.0
    if loadedPath != modelPath || context == nil {
      if let context { whisper_free(context) }
      context = nil
      let start = DispatchTime.now()
      var cparams = whisper_context_default_params()
      #if targetEnvironment(simulator)
        cparams.use_gpu = false
      #else
        cparams.use_gpu = true
      #endif
      guard let ctx = whisper_init_from_file_with_params(modelPath, cparams) else { throw EngineError.modelLoad }
      context = ctx
      loadedPath = modelPath
      loadSeconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    }
    guard let ctx = context else { throw EngineError.modelLoad }
    if cancelled.withLock({ $0 }) { throw CancellationError() }

    var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
    params.translate = false
    params.n_threads = Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))
    params.print_progress = false
    params.print_realtime = false
    params.print_timestamps = false
    params.print_special = false
    params.no_timestamps = true
    params.greedy.best_of = 1
    // İptal: whisper_full her adımda bu geri çağrıyı sorar (true dönerse durur).
    params.abort_callback = { userData in
      guard let userData else { return false }
      return Unmanaged<OSAllocatedUnfairLockBox>.fromOpaque(userData).takeUnretainedValue().lock.withLock { $0 }
    }
    let box = OSAllocatedUnfairLockBox(cancelled)
    let boxPointer = Unmanaged.passRetained(box).toOpaque()
    params.abort_callback_user_data = boxPointer
    defer { Unmanaged<OSAllocatedUnfairLockBox>.fromOpaque(boxPointer).release() }

    let load = loadSeconds
    let start = DispatchTime.now()
    let status = "ar".withCString { language -> Int32 in
      params.language = language
      return pcm.withUnsafeBufferPointer { whisper_full(ctx, params, $0.baseAddress, Int32($0.count)) }
    }
    let transcribeSeconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
    lastTiming.withLock { $0 = Timing(loadSeconds: load, transcribeSeconds: transcribeSeconds) }
    if cancelled.withLock({ $0 }) { throw CancellationError() }
    guard status == 0 else { throw EngineError.run }
    var text = ""
    for i in 0..<whisper_full_n_segments(ctx) {
      if i > 0 { text += " " }
      if let c = whisper_full_get_segment_text(ctx, i) { text += String(cString: c) }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// `OSAllocatedUnfairLock` örneğini C geri çağrısına taşımak için sınıf kutusu.
nonisolated final class OSAllocatedUnfairLockBox {
  let lock: OSAllocatedUnfairLock<Bool>
  init(_ lock: OSAllocatedUnfairLock<Bool>) { self.lock = lock }
}
