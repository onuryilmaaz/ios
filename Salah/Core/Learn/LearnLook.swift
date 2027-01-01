import SwiftUI

/// Uygulamanın tek görünümü: Tezhip (uygulama vurgu skalası + altın, krem kâğıt). Eski kayıtlı "cini" değeri yok sayılır.
enum LearnLookStyle: String, CaseIterable, Sendable {
  case tezhip
  /// Salah Studio: Plus ekranlarının gece zümrüdü ve altını; tema ve uygulama renginden bağımsız.
  case studio
}

@Observable
final class LearnLookStore {
  static let shared = LearnLookStore()
  var style: LearnLookStyle { .tezhip }
  private init() {}
}

/// Tezhip renkleri; açık/koyu uygulama temasından gelir.
struct LearnLook {
  let style: LearnLookStyle
  let isDark: Bool

  init(style: LearnLookStyle = .tezhip, isDark: Bool) {
    self.style = style
    self.isDark = isDark
  }

  private var studio: Bool { style == .studio }

  var canvas: Color { studio ? StudioInk.night : isDark ? Forest.nightCanvas : Color(hex: 0xf7f3e8) }
  var pattern: Color { isDark ? Gold.s300 : Gold.s500 }
  var patternOpacity: Double { isDark ? 0.07 : 0.09 }
  var ink: Color { studio ? StudioInk.ivory : isDark ? Forest.s50 : Forest.s900 }
  var muted: Color { studio ? StudioInk.quiet : isDark ? Forest.s400 : Color(hex: 0x7c7466) }
  var hero: Color { studio ? StudioInk.night : Accent.s900 }
  /// Kur'an sekmesi hero kartı (Android ile aynı: accent-800).
  var quranHero: Color { studio ? StudioInk.card : Accent.s800 }
  var heroInk: Color { Gold.s100 }
  var gold: Color { studio ? StudioInk.gold : isDark ? Gold.s300 : Gold.s500 }
  var goldLight: Color { Gold.s300 }
  var done: Color { studio ? StudioInk.gold : isDark ? Accent.s500 : Accent.s600 }
  var doneInk: Color { studio ? StudioInk.night : Gold.s50 }
  var current: Color { studio ? StudioInk.card : isDark ? Forest.nightCard : Gold.s50 }
  var lock: Color { studio ? StudioInk.fill : isDark ? Forest.s800 : Color(hex: 0xe4ddcd) }
  var lockInk: Color { studio ? StudioInk.quiet.opacity(0.7) : isDark ? Forest.s600 : Color(hex: 0xa39a88) }
  var pathRest: Color { gold.opacity(0.55) }
  var chip: Color { studio ? StudioInk.chip : isDark ? Forest.s800 : Color(hex: 0xefe7d4) }
  var tab: Color { chip }
  var tabSelected: Color { studio ? StudioInk.gold : isDark ? Gold.s300 : hero }
  var tabSelectedInk: Color { studio ? StudioInk.night : isDark ? Accent.s900 : heroInk }
  var tabInk: Color { studio ? StudioInk.ivory : isDark ? Forest.s200 : Color(hex: 0x4a4438) }
  /// Öğren içi vurgu: uygulama vurgusu.
  var accent: Color { studio ? StudioInk.gold : isDark ? Accent.s400 : Accent.s600 }
  var onAccent: Color { studio ? StudioInk.night : isDark ? Forest.s950 : .white }
  var accentSoft: Color { studio ? StudioInk.chip : isDark ? Forest.s800 : Accent.s50 }
  var card: Color { studio ? StudioInk.card : isDark ? Forest.nightCard : .white }
  var line: Color { studio ? StudioInk.chip : isDark ? Forest.s800 : Forest.s200 }
  /// Kur'an gezinme ekranlarının kart zemini ve kenarı: krem/koyu zümrüt, altın %40 kenar.
  var quranCard: Color { studio ? StudioInk.card : isDark ? Forest.nightCard : Color(hex: 0xfffdf7) }
  var quranLine: Color { studio ? StudioInk.gold.opacity(0.24) : isDark ? Gold.s300.opacity(0.22) : Gold.s500.opacity(0.4) }
  var fill: Color { studio ? StudioInk.fill : isDark ? Forest.s800 : Forest.s100 }
}

extension Tokens {
  /// Öğren ekranlarının görünüm renkleri (seçili görünüme göre).
  var learn: LearnLook { LearnLook(style: style ?? LearnLookStore.shared.style, isDark: isDark) }
}


extension View {
  /// Öğren ekranlarının zemini: görünüm rengi ve çok silik geometrik desen.
  func learnBackground(fullPattern: Bool = false) -> some View {
    modifier(LearnBackgroundModifier(fullPattern: fullPattern))
  }
}

private struct LearnBackgroundModifier: ViewModifier {
  let fullPattern: Bool
  @Environment(\.tokens) private var tokens

  func body(content: Content) -> some View {
    let look = tokens.learn
    content.background {
      ZStack {
        if tokens.style != nil {
          look.canvas
          LearnPatternTile(color: look.pattern, opacity: look.patternOpacity * (fullPattern ? 1 : 0.35))
        } else {
          tokens.canvas
        }
      }.ignoresSafeArea()
    }
  }
}
