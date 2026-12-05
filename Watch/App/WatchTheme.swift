import SwiftUI

/// Derin Orman, saat zemini siyah: accent uygulama rengi (koyu zeminde accent-400, düğmede accent-600),
/// gold şimdiki vakit. Gradyan ve gölge yok.
struct WatchTheme {
  let accent: Color
  let accentStrong: Color
  /// Düğme zemini (slate-900, Wear OS'taki tonlu düğmeyle aynı).
  let surface: Color
  let gold = Color(red: 0.902, green: 0.741, blue: 0.384)
  let text = Color.white
  let secondary = Color.white.opacity(0.72)
  let tertiary = Color.white.opacity(0.5)
  let hairline = Color.white.opacity(0.14)

  init(_ info: WatchState.AppColorInfo?) {
    let scales = WatchColorScales.scales(preset: info?.preset ?? "forest", custom: info?.custom ?? "")
    let accent = scales.accent
    self.accent = Color(rgb: accent[4])
    self.accentStrong = Color(rgb: accent[6])
    self.surface = Color(rgb: scales.neutral[9])
  }
}

extension Color {
  init(rgb: UInt32) {
    self.init(red: Double((rgb >> 16) & 0xff) / 255, green: Double((rgb >> 8) & 0xff) / 255, blue: Double(rgb & 0xff) / 255)
  }
}
