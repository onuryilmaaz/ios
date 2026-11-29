import SwiftUI

/// Kur'an Öğren görünümü: Tezhip (uygulama vurgu skalası + altın) ya da Çini (sabit palet). Yerel ayar, senkrona girmez.
enum LearnLookStyle: String, CaseIterable, Sendable {
  case tezhip, cini
}

@Observable
final class LearnLookStore {
  static let shared = LearnLookStore()
  static let key = "@salah_learn_look_v1"

  var style: LearnLookStyle {
    didSet { LocalStore.set(style == .tezhip ? nil : style.rawValue, for: Self.key) }
  }

  private init() {
    var value = LocalStore.string(Self.key).flatMap(LearnLookStyle.init(rawValue:)) ?? .tezhip
    #if DEBUG
    if let debug = DebugLaunch.learnLook { value = debug }
    #endif
    style = value
  }
}

extension DebugLaunch {
  /// -SalahDebugLearnLook <tezhip|cini>: görünümü zorlar (yalnız Debug, kaydedilmez).
  static var learnLook: LearnLookStyle? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugLearnLook").flatMap { LearnLookStyle(rawValue: $0.lowercased()) }
    #else
    return nil
    #endif
  }
}

/// Öğren ekranlarının tüm renkleri. Tezhip uygulama rengini izler, Çini sabittir; açık/koyu uygulama temasından gelir.
struct LearnLook {
  let style: LearnLookStyle
  let isDark: Bool

  init(style: LearnLookStyle = LearnLookStore.shared.style, isDark: Bool) {
    self.style = style
    self.isDark = isDark
  }

  private var tezhip: Bool { style == .tezhip }

  var canvas: Color {
    tezhip ? (isDark ? Accent.s950 : Color(hex: 0xf7f3e8)) : (isDark ? Color(hex: 0x0d1b2e) : Color(hex: 0xf6f8f8))
  }
  var pattern: Color {
    tezhip ? (isDark ? Gold.s300 : Gold.s500) : (isDark ? Color(hex: 0x3fb2b0) : Color(hex: 0x1e5f8a))
  }
  var patternOpacity: Double { isDark ? 0.07 : 0.09 }
  var ink: Color {
    tezhip ? (isDark ? Gold.s100 : Forest.s900) : (isDark ? Color(hex: 0xe8eef3) : Color(hex: 0x10233a))
  }
  var muted: Color {
    tezhip ? (isDark ? Forest.s400 : Color(hex: 0x7c7466)) : (isDark ? Color(hex: 0x8da0b3) : Color(hex: 0x5c6b78))
  }
  var hero: Color { tezhip ? Accent.s900 : Color(hex: 0x10305a) }
  var heroInk: Color { Gold.s100 }
  var gold: Color { isDark ? Gold.s300 : Gold.s500 }
  var goldLight: Color { Gold.s300 }
  var done: Color {
    tezhip ? (isDark ? Accent.s500 : Accent.s600) : (isDark ? Color(hex: 0x1f9e9b) : Color(hex: 0x14807f))
  }
  var doneInk: Color { tezhip ? Gold.s50 : .white }
  var current: Color {
    tezhip ? (isDark ? Accent.s900 : Gold.s50) : (isDark ? Color(hex: 0x132a45) : .white)
  }
  var lock: Color {
    tezhip ? (isDark ? Accent.s900 : Color(hex: 0xe4ddcd)) : (isDark ? Color(hex: 0x1b2c42) : Color(hex: 0xe1e8ec))
  }
  var lockInk: Color {
    tezhip ? (isDark ? Accent.s700 : Color(hex: 0xa39a88)) : (isDark ? Color(hex: 0x5d7088) : Color(hex: 0x94a3ad))
  }
  var pathRest: Color { gold.opacity(0.55) }
  var chip: Color {
    tezhip ? (isDark ? Accent.s900 : Color(hex: 0xefe7d4)) : (isDark ? Color(hex: 0x14263c) : Color(hex: 0xe6eef1))
  }
  var tab: Color { chip }
  var tabSelected: Color { isDark ? Gold.s300 : hero }
  var tabSelectedInk: Color { isDark ? (tezhip ? Accent.s900 : hero) : heroInk }
  var tabInk: Color {
    tezhip ? (isDark ? Forest.s200 : Color(hex: 0x4a4438)) : (isDark ? Color(hex: 0xb7c4d0) : Color(hex: 0x3b4a57))
  }
  /// Öğren içi vurgu: Tezhip'te uygulama vurgusu, Çini'de turkuaz "bitti" rengi.
  var accent: Color { tezhip ? (isDark ? Accent.s400 : Accent.s600) : done }
  var onAccent: Color { tezhip ? (isDark ? Forest.s950 : .white) : .white }
  var accentSoft: Color { tezhip ? (isDark ? Accent.s900 : Accent.s50) : (isDark ? Color(hex: 0x14263c) : Color(hex: 0xe6eef1)) }
  var card: Color { tezhip ? (isDark ? Forest.s900 : .white) : (isDark ? Color(hex: 0x14263c) : .white) }
  var line: Color { tezhip ? (isDark ? Forest.s800 : Forest.s200) : (isDark ? Color(hex: 0x24384f) : Color(hex: 0xd3dde3)) }
  var fill: Color { tezhip ? (isDark ? Forest.s800 : Forest.s100) : (isDark ? Color(hex: 0x1b2c42) : Color(hex: 0xe1e8ec)) }
}

extension Tokens {
  /// Öğren ekranlarının görünüm renkleri (seçili görünüme göre).
  var learn: LearnLook { LearnLook(style: LearnLookStore.shared.style, isDark: isDark) }
}


extension View {
  /// Öğren ekranlarının zemini: görünüm rengi ve çok silik geometrik desen.
  func learnBackground() -> some View { modifier(LearnBackgroundModifier()) }
}

private struct LearnBackgroundModifier: ViewModifier {
  @Environment(\.tokens) private var tokens

  func body(content: Content) -> some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    content.background {
      ZStack {
        look.canvas
        LearnPatternTile(color: look.pattern, opacity: look.patternOpacity)
      }.ignoresSafeArea()
    }
  }
}
