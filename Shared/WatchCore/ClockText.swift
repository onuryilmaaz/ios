import Foundation

/// Saat biçimi (12/24). Veri her yerde "HH:mm" kalır; yalnız ekrana yazılırken buradan geçer.
/// Uygulama, widget'lar ve saat uygulaması ortak derler.
nonisolated enum ClockText {
  /// Uygulamanın widget'lara App Group'ta yazdığı çözülmüş değer (yoksa 24).
  static let sharedKey = "salah_time_12h"

  /// Cihaz ayarı 12 saat mi ("j" şablonu gün yarısı işareti üretiyorsa).
  static func deviceUses12Hour(locale: Locale = .current) -> Bool {
    DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale)?.contains("a") == true
  }

  /// `preference`: "12" | "24" | "auto" (ya da nil: cihaz ayarı).
  static func uses12Hour(preference: String?, device: Bool) -> Bool {
    switch preference {
    case "12": true
    case "24": false
    default: device
    }
  }

  /// Dilin öğleden önce / sonra işareti.
  static func marker(am: Bool, language: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: language)
    return am ? f.amSymbol : f.pmSymbol
  }

  /// "17:05" → "5:05 PM" (`marker` false: "5:05"). 24 saatte ya da saat olmayan metinde aynen döner.
  static func format(_ hhmm: String, twelve: Bool, language: String, marker showMarker: Bool = true) -> String {
    guard twelve else { return hhmm }
    let parts = hhmm.split(separator: ":")
    guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]), (0...23).contains(hour), (0...59).contains(minute) else { return hhmm }
    let text = String(format: "%d:%02d", hour % 12 == 0 ? 12 : hour % 12, minute)
    return showMarker ? "\(text) \(marker(am: hour < 12, language: language))" : text
  }
}
