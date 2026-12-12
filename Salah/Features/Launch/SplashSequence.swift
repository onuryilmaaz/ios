import Foundation

/// Ağdan bağımsız, iptal edilebilir açılış akışı. Bekleyen görev iptal olursa ekranı kapatmaz.
/// Kapanış Lottie'nin bitiş geri çağrısına değil sabit süreye bağlıdır: animasyon yüklenemese de ekran kapanır.
@MainActor
enum SplashSequence {
  enum Event: Equatable {
    case play, showBrand, fade, finish
  }

  /// `splash.json` süresi (285 kare / 78 fps, scripts/gen-splash-lottie.py) ve kaybolmadan önce logonun ek duruşu.
  static let animationMs = 3650 + 1100

  static func run(
    reduceMotion: Bool,
    sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
    update: @MainActor (Event) -> Void
  ) async throws {
    let steps: [(Duration, Event)] = reduceMotion ? [
      (.zero, .showBrand), (.milliseconds(450), .fade), (.milliseconds(250), .finish)
    ] : [
      (.zero, .play), (.milliseconds(animationMs), .fade), (.milliseconds(400), .finish)
    ]
    for (delay, event) in steps {
      try Task.checkCancellation()
      if delay > .zero { try await sleep(delay) }
      try Task.checkCancellation()
      update(event)
    }
  }
}
