import Foundation

/// Saatin uygulama rengi ölçekleri (50...950, 11 adım). Değerler Salah/Core/Theme/Palette.swift `AppColor`
/// ile aynı olmalı (WatchTests eşitliği doğrular); orası UIKit'e bağlı olduğundan saf kopya burada.
nonisolated enum WatchColorScales {
  static func scales(preset: String, custom: String) -> (accent: [UInt32], neutral: [UInt32]) {
    switch preset {
    case "navy":
      return (accent: [0xf2f4f8, 0xe1e6f0, 0xc4cee0, 0xa5b2ca, 0x8594b2, 0x637baa, 0x4b6698, 0x3a517d, 0x2c416a, 0x10203f, 0x0e1c37],
              neutral: [0xf6f6f8, 0xeff0f2, 0xe2e4e7, 0xcbced3, 0x9ca0a8, 0x6f737c, 0x53575e, 0x4b5059, 0x32363f, 0x272b33, 0x161920])
    case "purple":
      return (accent: [0xf5f4f8, 0xe7e5ef, 0xd0cade, 0xb4adc7, 0x988faf, 0x8174a4, 0x6d5d97, 0x57497d, 0x473a6a, 0x2a1e4a, 0x251a41],
              neutral: [0xf7f6f8, 0xf0eff3, 0xe4e3e8, 0xcfcdd5, 0xa29faa, 0x75717e, 0x585561, 0x524e5c, 0x383442, 0x2c2936, 0x1a1822])
    case "burgundy":
      return (accent: [0xf8f3f4, 0xf0e3e7, 0xdfc7ce, 0xc9a9b2, 0xb18a94, 0xa66a7b, 0x955164, 0x7a3f50, 0x67303f, 0x3f1420, 0x37121c],
              neutral: [0xf8f6f7, 0xf3eff0, 0xe8e2e4, 0xd4ccce, 0xa99da0, 0x7d7074, 0x5f5357, 0x5b4c50, 0x403337, 0x34272b, 0x201719])
    case "custom":
      return CustomPalette.scales(seed: CustomPalette.parse(custom) ?? CustomPalette.defaultSeed)
    default:
      return (accent: [0xeef6f2, 0xd6ebe1, 0xaed6c3, 0x7fbea2, 0x4fa383, 0x2e8a6a, 0x1f7356, 0x195c46, 0x154a39, 0x113c2f, 0x0f3a2b],
              neutral: [0xf5f7f5, 0xedf1ee, 0xdfe5e1, 0xc7d0ca, 0x97a39c, 0x6a766f, 0x4e5953, 0x46534c, 0x2d3933, 0x222d28, 0x131b17])
    }
  }
}

/// Durum paketinin saatteki kalıcı deposu (uygulama ve komplikasyon ortak okur).
nonisolated enum WatchStore {
  static let groupID = "group.com.onur6541.salah.watch"
  private static let stateKey = "salah_watch_state"

  static var defaults: UserDefaults { UserDefaults(suiteName: groupID) ?? .standard }

  static func loadState() -> WatchState? {
    let state = defaults.data(forKey: stateKey).flatMap(WatchState.decode)
    state?.applyPrayerZone()
    return state
  }

  private static let watermarkKey = "salah_watch_org_watermark"

  /// Telefondan gelen dernek filigranı (gri tonlamalı PNG); yoksa nil. Komplikasyon da aynı gruptan okur.
  static func loadWatermark() -> Data? { defaults.data(forKey: watermarkKey) }

  /// nil: filigran kapandı ya da üyelik bitti, görsel silinir.
  static func saveWatermark(_ data: Data?) {
    if let data { defaults.set(data, forKey: watermarkKey) } else { defaults.removeObject(forKey: watermarkKey) }
    if data == nil { saveWatermarkStyle(opacity: nil, size: nil) }
  }

  private static let watermarkOpacityKey = "salah_watch_org_watermark_opacity"
  private static let watermarkSizeKey = "salah_watch_org_watermark_size"
  static let defaultWatermarkOpacity = 0.22

  /// Filigran opaklığı (telefondan; eski sürümde gelmezse 0.22).
  static func loadWatermarkOpacity() -> Double {
    guard defaults.object(forKey: watermarkOpacityKey) != nil else { return defaultWatermarkOpacity }
    let value = defaults.double(forKey: watermarkOpacityKey)
    return (0.04...0.40).contains(value) ? value : defaultWatermarkOpacity
  }

  /// Filigran boyutu: genişliğin %50 / %70 / %90'ı (`s` / `m` / `l`; eksik ya da bilinmeyen `m`).
  static func loadWatermarkWidthFraction() -> Double {
    switch defaults.string(forKey: watermarkSizeKey) {
    case "s": return 0.5
    case "l": return 0.9
    default: return 0.7
    }
  }

  static func saveWatermarkStyle(opacity: Double?, size: String?) {
    if let opacity { defaults.set(opacity, forKey: watermarkOpacityKey) } else { defaults.removeObject(forKey: watermarkOpacityKey) }
    if let size { defaults.set(size, forKey: watermarkSizeKey) } else { defaults.removeObject(forKey: watermarkSizeKey) }
  }

  static func saveState(_ state: WatchState) {
    guard let data = WatchState.encode(state) else { return }
    defaults.set(data, forKey: stateKey)
  }
}
