import SwiftUI

/// RN quranSettings.store.ts ve constants/mushafThemes.ts okuma yüzeyleri.
struct QuranReadingPalette {
  var canvas: Color
  var surface: Color
  var line: Color
  var primary: Color
  var secondary: Color
  var arabic: Color
  var accent: Color

  init(theme: QuranReadingTheme, tokens: Tokens) {
    switch theme {
    case .light:
      // Tezhip: krem/koyu zümrüt kart, altın kenar; uygulama temasını izler.
      let look = LearnLook(isDark: tokens.isDark)
      canvas = look.canvas; surface = look.quranCard; line = look.quranLine
      primary = look.ink; secondary = look.muted
      arabic = look.ink; accent = look.accent
    case .sepia:
      canvas = Color(hex: 0xf8efdb); surface = Color(hex: 0xfbf5e3); line = Color(hex: 0xe8dcb6)
      primary = Color(hex: 0x3b2a17); secondary = Color(hex: 0x6b5634); arabic = Color(hex: 0x2c1d0a); accent = Color(hex: 0xa06c2a)
    }
  }
}

extension QuranReadingPalette {
  /// Basılı kâğıt yüzeyi (akış kipi, koyu temada): Mushaf renkleri.
  init(paper m: MushafPalette) {
    canvas = m.canvas; surface = m.canvas; line = m.border
    primary = m.ink; secondary = m.muted; arabic = m.ink; accent = m.accent
  }
}

struct MushafPalette {
  var canvas: Color
  var ink: Color
  var muted: Color
  var gold: Color
  var accent: Color
  var header: Color
  var border: Color
  var mark: Color
  /// Mushaf her zaman açık kağıt; koyu varyant kalktı.
  let isDark = false

  init(theme: MushafTheme) {
    if theme == .sepia {
      canvas = Color(hex: 0xf2e8d5); ink = Color(hex: 0x3a2e20); muted = Color(hex: 0x8a7a62)
      gold = Color(hex: 0xa0721e); accent = Color(hex: 0x5f6b2c); header = Color(hex: 0xeadcc0)
      border = Color(hex: 0xc9a464); mark = Color(hex: 0xe6d3a8)
    } else {
      // Basılı Mushaf kağıdı: krem zemin, koyu mürekkep, tezhip altını.
      canvas = Color(hex: 0xfaf5e8); ink = Color(hex: 0x1c1813); muted = Color(hex: 0x8b7f6c)
      gold = Color(hex: 0xb3832a); accent = Accent.s600; header = Color(hex: 0xf2e6c8)
      border = Color(hex: 0xd2ad62); mark = Color(hex: 0xf3e4bf)
    }
  }
}

enum TajweedColors {
  static let values: [String: UInt32] = [
    "ham_wasl": 0x9ca3af, "laam_shamsiyah": 0x9ca3af, "slnt": 0x9ca3af, "idgham_mutajanisayn": 0x9ca3af,
    "madda_normal": 0x3b82f6, "madda_permissible": 0x2563eb, "madda_obligatory": 0x1d4ed8, "madda_necessary": 0x1e3a8a,
    "ghunnah": 0xf97316, "ikhafa": 0xa21caf, "ikhafa_shafawi": 0xc026d3, "idgham_ghunnah": 0x16a34a,
    "idgham_wo_ghunnah": 0x15803d, "idgham_shafawi": 0x22c55e, "iqlab": 0x0ea5e9, "qalaqah": 0xdc2626,
  ]
  static let legend: [(String, UInt32)] = [("madd", 0x3b82f6), ("ghunnah", 0xf97316), ("qalqalah", 0xdc2626), ("ikhfa", 0xa21caf), ("idgham", 0x16a34a), ("iqlab", 0x0ea5e9), ("silent", 0x9ca3af)]
}
