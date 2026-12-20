import Lottie
import SwiftUI

/// Soğuk açılışta ~4 sn'lik marka animasyonu (Lottie, `scripts/gen-splash-lottie.py`): cami çizgiyle
/// çizilir, hilal belirir ve yakınlaşarak uygulama simgesindeki logoya dönüşür. Statik açılış ekranıyla
/// aynı zümrüt zeminden başlar (LaunchScreen.storyboard), bitince hafifçe büyüyerek kaybolur.
/// "Hareketi azalt" açıksa yalnız son kare (logo) kısa süre görünür.
struct SplashView: View {
  var onFinish: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var playing = false
  @State private var brand = false
  @State private var leaving = false
  @State private var finished = false

  private var motionReduced: Bool { reduceMotion || DebugLaunch.splashReduceMotion }

  private var mode: LottiePlaybackMode {
    if brand { return .paused(at: .progress(1)) }
    if playing { return .playing(.fromProgress(0, toProgress: 1, loopMode: .playOnce)) }
    return .paused(at: .progress(0))
  }

  var body: some View {
    ZStack {
      // Her zaman Orman yeşili: sistem açılış ekranıyla (LaunchScreen) aynı renk, seçilen renge geçiş ana ekranda olur.
      Color(hex: AppColor.forest.scales.accent[9]).ignoresSafeArea()

      LottieView(animation: .named("splash", subdirectory: "lottie"))
        // Core Animation motoru animasyonu sistemin render sürecinde oynatır: altta ana ekran kurulurken
        // ana iş parçacığı meşgul olsa da kare düşmez (.mainThread açılışta kasıyordu). Desteklenmeyen
        // bir özellik eklenirse .automatic kendiliğinden ana iş parçacığı motoruna döner.
        .configuration(LottieConfiguration(renderingEngine: .automatic))
        .resizable()
        .playbackMode(mode)
        .ignoresSafeArea()
    }
    .scaleEffect(leaving && !motionReduced ? 1.08 : 1)
    .opacity(leaving ? 0 : 1)
    .statusBar(.light, priority: 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: "Salah"))
    .task { await run() }
  }

  private func run() async {
    // Sabit kareler yalnız Debug'da, canlı API kapalı görsel kontrol içindir.
    if let frame = DebugLaunch.splashFrame {
      if frame == "brand" { brand = true }
      return
    }
    do {
      try await SplashSequence.run(reduceMotion: motionReduced) { event in
        switch event {
        case .play: playing = true
        case .showBrand: brand = true
        case .fade:
          withAnimation(.easeOut(duration: motionReduced ? 0.25 : 0.4)) { leaving = true }
        case .finish:
          guard !finished else { return }
          finished = true
          onFinish()
        }
      }
    } catch {
      // SwiftUI .task iptali: kaybolan görünüm yeni ekranın durumunu değiştirmemeli.
    }
  }
}
