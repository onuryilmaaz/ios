import SwiftUI

/// Vaktin ikon adı (anahtar: prayerKeyFromName çıktısı). Uygulamadaki çizimlerin aynısı:
/// PrayerSymbols.xcassets, `swift scripts/gen-prayer-symbols.swift` ile SalahIcons.json'dan üretilir.
func prayerIcon(_ key: String) -> String {
  switch key {
  case "sabah", "gunes", "ogle", "ikindi", "aksam", "yatsi": return "prayer-" + key
  default: return "clock.fill"
  }
}

/// `prayerIcon` sonucu ya da SF Symbol adı; vakit çizimleri uzantının kendi sembolüdür.
func iconImage(_ name: String) -> Image {
  name.hasPrefix("prayer-") ? Image(name) : Image(systemName: name)
}
