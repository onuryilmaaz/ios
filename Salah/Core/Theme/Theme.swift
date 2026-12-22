import SwiftUI

/// Anlamsal renkler; mobile/src/theme/tokens.ts ile aynı değerler.
/// Ek olarak sık kullanılan `x / dark:y` sınıf çiftleri adlandırıldı.
struct Tokens {
  let isDark: Bool
  /// Seçili görünüm (Tezhip / Çini). nil: klasik "Derin Orman" renkleri (sure okuma ve mushaf kâğıdı).
  let style: LearnLookStyle?

  init(isDark: Bool, style: LearnLookStyle? = nil) {
    self.isDark = isDark
    self.style = style
  }

  private var look: LearnLook? { style.map { LearnLook(style: $0, isDark: isDark) } }

  var canvas: Color { look?.canvas ?? (isDark ? Forest.nightCanvas : Forest.s50) }
  var surface: Color { look?.quranCard ?? (isDark ? Forest.nightCard : .white) }
  var line: Color { look?.quranLine ?? (isDark ? Forest.s800 : Forest.s200) }
  var panelLine: Color { ink.opacity(isDark ? 0.13 : 0.09) }
  var ink: Color { look?.ink ?? (isDark ? Forest.s50 : Forest.s900) }
  var inkMuted: Color { look?.muted ?? (isDark ? Forest.s400 : Forest.s600) }
  var inkSubtle: Color { look?.muted.opacity(0.75) ?? (isDark ? Forest.s600 : Forest.s400) }
  var accent: Color { look?.accent ?? (isDark ? Accent.s400 : Accent.s600) }
  var accentSoft: Color { look?.accentSoft ?? (isDark ? Accent.s900 : Accent.s50) }
  var onAccent: Color { look?.onAccent ?? (isDark ? Forest.s950 : .white) }
  var gold: Color { look?.gold ?? (isDark ? Gold.s400 : Gold.s500) }
  var danger: Color { isDark ? Color(hex: 0xf87171) : Color(hex: 0xdc2626) }

  /// `text-slate-900 dark:text-slate-50`
  var textPrimary: Color { look?.ink ?? (isDark ? Forest.s50 : Forest.s900) }
  /// `text-slate-500 dark:text-slate-400`
  var textSecondary: Color { look?.muted ?? (isDark ? Forest.s400 : Forest.s500) }
  /// `bg-slate-100 dark:bg-slate-800`
  var fill: Color { look?.fill ?? (isDark ? Forest.s800 : Forest.s100) }
  /// Ana sayfa üst alanı: `bg-accent-900 dark:bg-accent-950`
  var hero: Color { look?.hero ?? (isDark ? Accent.s950 : Accent.s900) }

  /// Klasik değer (koyu, açık) ya da seçili görünümde `styled`. Adlandırılmış token'ı olmayan çiftler için.
  func pick(_ dark: Color, _ light: Color, styled: Color) -> Color {
    style == nil ? (isDark ? dark : light) : styled
  }
  /// İkincil metin: `slate-300 / slate-600`
  var inkSecondary: Color { pick(Forest.s300, Forest.s600, styled: inkMuted) }
  /// Silik metin/ikon: `slate-500 / slate-400`
  var inkFaint: Color { pick(Forest.s500, Forest.s400, styled: inkSubtle) }
  /// Gövde metni: `slate-300 / slate-700`
  var inkBody: Color { pick(Forest.s300, Forest.s700, styled: inkMuted) }
  /// Güçlü metin: `white / slate-900`
  var inkStrong: Color { pick(.white, Forest.s900, styled: ink) }
  /// Başlık metni: `slate-100 / slate-900`
  var inkHeading: Color { pick(Forest.s100, Forest.s900, styled: ink) }
  /// Dolgulu vurgu (düğme, seçili hücre): `accent-500 / accent-600`
  var accentFill: Color { pick(Accent.s500, Accent.s600, styled: accent) }
  /// Vurgu metni: `accent-400 / accent-700`
  var accentText: Color { pick(Accent.s400, Accent.s700, styled: accent) }
  /// Hafif vurgu zemini: `accent-500/10 / accent-50`
  var accentTint: Color { pick(Accent.s500.opacity(0.1), Accent.s50, styled: accentSoft) }
  /// Sabit orta vurgu (`accent-500`).
  var accentMid: Color { style == nil ? Accent.s500 : accent }
  /// Güçlü çizgi (kenar): `slate-700 / slate-200`
  var lineStrong: Color { pick(Forest.s700, Forest.s200, styled: line) }
  /// Hero bandı: `accent-900 / accent-800`
  var heroBand: Color { pick(Accent.s900, Accent.s800, styled: hero) }
  /// Koyu kart (hero kart, sabit `accent-800`).
  var heroCard: Color { look?.quranHero ?? Accent.s800 }
  /// Hero/altın zemin üstündeki koyu yazı (`accent-900`).
  var onGold: Color { look?.hero ?? Accent.s900 }
  /// Sabit `slate-400` (yer tutucu, silik etiket).
  var inkPlaceholder: Color { style == nil ? Forest.s400 : inkSubtle }
  /// Sabit `accent-600` (yükleme göstergesi, seçili sekme zemini).
  var accentSolid: Color { style == nil ? Accent.s600 : accent }
  /// Hero zemin üstündeki ana yazı.
  var onHero: Color { look?.heroInk ?? .white }
  /// Hero kart üstünde ikincil yazı (`accent-200`).
  var heroMuted: Color { look.map { $0.heroInk.opacity(0.8) } ?? Accent.s200 }
  /// Yazı alanı zemini: koyu `slate-900/0.7`, açık beyaz.
  var fieldFill: Color { pick(Forest.s900.opacity(0.7), .white, styled: surface) }
}

extension EnvironmentValues {
  @Entry var tokens = Tokens(isDark: true)
}

/// Kullanıcının tema seçimi. RN ile aynı anahtar ve varsayılan (koyu).
@Observable
final class ThemeStore {
  static let shared = ThemeStore()
  private static let key = "@salah_theme_mode"

  private(set) var isDark: Bool

  private init() {
    isDark = LocalStore.string(Self.key).map { $0 == "dark" } ?? true
  }

  func setDark(_ value: Bool) {
    isDark = value
    LocalStore.set(value ? "dark" : "light", for: Self.key)
  }

  func toggle() { setDark(!isDark) }

  var tokens: Tokens { Tokens(isDark: isDark, style: LearnLookStore.shared.style) }
}
