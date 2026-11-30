import Lottie
import SwiftUI

/// Kur'an Öğren Lottie animasyonu (`Shared/mobile/assets/lottie/learn_*.json`, üretici `scripts/gen-learn-lottie.py`).
/// `accent` ve `gold` katmanları o anki Öğren görünümünden boyanır (Tezhip uygulama rengi, Çini sabit palet); `onDark`: koyu hero zemin.
/// Döngü animasyonu `still` işaretli karede, tek seferlik son karede durur ("Hareketi azalt" açıkken ya da `play == false` iken).
struct LearnLottie: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable private var lookStore = LearnLookStore.shared
  let name: String
  var loop = false
  /// Oynatma izni (ör. kart görününce); false iken ilk karede bekler.
  var play = true
  var onDark = false

  private var mode: LottiePlaybackMode {
    if reduceMotion { return loop ? .paused(at: .marker("still")) : .paused(at: .progress(1)) }
    if !play { return .paused(at: loop ? .marker("still") : .progress(0)) }
    return .playing(.fromProgress(0, toProgress: 1, loopMode: loop ? .loop : .playOnce))
  }

  var body: some View {
    let look = LearnLook(style: lookStore.style, isDark: tokens.isDark)
    LottieView(animation: .named(name, subdirectory: "lottie"))
      .configuration(LottieConfiguration(renderingEngine: .mainThread))
      .playbackMode(mode)
      .valueProvider(Self.provider(onDark ? look.heroInk : look.accent), for: AnimationKeypath(keypath: "**.accent.**.Color"))
      .valueProvider(Self.provider(onDark ? look.goldLight : look.gold), for: AnimationKeypath(keypath: "**.gold.**.Color"))
      .id("\(name)-\(lookStore.style.rawValue)-\(tokens.isDark)-\(onDark)-\(String(describing: AppColorStore.shared.current))-\(AppColorStore.shared.customHex)")
      .accessibilityHidden(true)
  }

  private static func provider(_ color: Color) -> ColorValueProvider {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    return ColorValueProvider(LottieColor(r: Double(r), g: Double(g), b: Double(b), a: Double(a)))
  }
}

/// Kurs kartı simgesi: durağan (ilk kare) başlar, kart göründükten kısa süre sonra bir kez oynar.
struct LearnCourseLottie: View {
  let section: LearnSection
  @State private var played = false

  var body: some View {
    LearnLottie(name: "learn_course_\(Self.names[section] ?? "elifba")", play: played)
      .task {
        try? await Task.sleep(for: .milliseconds(250))
        played = true
      }
  }

  private static let names: [LearnSection: String] = [.elifba: "elifba", .tajweed: "tajweed", .words: "words", .recite: "recite"]
}
