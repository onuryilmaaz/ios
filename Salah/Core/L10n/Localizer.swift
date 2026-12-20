import SwiftUI

enum AppLanguage: String, CaseIterable, Sendable {
  case tr, en, ar, de, fr, id, ur, ru, es, it, ms, bn, hi, th

  var isRTL: Bool { self == .ar || self == .ur }

  /// Eksik metinde düşülecek dil: Türkçe, İngilizce ve Arapça Türkçeye; sonradan eklenen diller İngilizceye.
  var fallback: AppLanguage { [.tr, .en, .ar].contains(self) ? .tr : .en }

  /// Dil seçicide her dil kendi yazımıyla.
  var nativeName: String {
    switch self {
    case .tr: "Türkçe"
    case .en: "English"
    case .ar: "العربية"
    case .de: "Deutsch"
    case .fr: "Français"
    case .id: "Bahasa Indonesia"
    case .ur: "اردو"
    case .ru: "Русский"
    case .es: "Español"
    case .it: "Italiano"
    case .ms: "Bahasa Melayu"
    case .bn: "বাংলা"
    case .hi: "हिन्दी"
    case .th: "ไทย"
    }
  }

  /// Dil seçicideki bayrak (emoji kuralına bilinçli istisna, kullanıcı kararı 2026-11-22).
  var flag: String {
    switch self {
    case .tr: "🇹🇷"
    case .en: "🇬🇧"
    case .ar: "🇸🇦"
    case .de: "🇩🇪"
    case .fr: "🇫🇷"
    case .id: "🇮🇩"
    case .ur: "🇵🇰"
    case .ru: "🇷🇺"
    case .es: "🇪🇸"
    case .it: "🇮🇹"
    case .ms: "🇲🇾"
    case .bn: "🇧🇩"
    case .hi: "🇮🇳"
    case .th: "🇹🇭"
    }
  }

  /// Telefon dili desteklenen dillerden biriyse o, değilse İngilizce.
  static var device: AppLanguage {
    let code = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "" } ?? ""
    return AppLanguage(rawValue: code) ?? .en
  }
}

enum LanguagePreference: Equatable, Sendable {
  case system
  case fixed(AppLanguage)

  init?(raw: String) {
    if raw == "system" {
      self = .system
    } else if let lang = AppLanguage(rawValue: raw) {
      self = .fixed(lang)
    } else {
      return nil
    }
  }

  var raw: String {
    switch self {
    case .system: return "system"
    case .fixed(let lang): return lang.rawValue
    }
  }

  var resolved: AppLanguage {
    switch self {
    case .system: return .device
    case .fixed(let lang): return lang
    }
  }
}

/// Metinler Shared/mobile/src/i18n/locales/{tr,en,ar}.json dosyalarından gelir (RN projesinden alınmış, artık iOS'a ait kopya).
/// Anahtar biçimi (`home.hero.entry`) ve `{{değişken}}` yer tutucuları i18next ile aynıdır.
///
/// SwiftUI gövdesinde `t(...)` çağrısı `language`'ı okuduğu için dil
/// değişince ekranlar kendiliğinden yeniden çizilir.
@Observable
final class Localizer {
  static let shared = Localizer()

  private static let languageKey = "@salah_language"
  /// Onboarding tamamlanmışsa uygulama bu sürümden önce de kullanılıyordu.
  private static let existingInstallKey = "@salah_onboarding_done"

  private(set) var preference: LanguagePreference
  private(set) var language: AppLanguage

  /// Dil tabloları gerektiğinde okunur: açılışta yalnız seçili dil, yedeği ve Türkçe (14 dilin hepsi ~2 MB JSON,
  /// açılışı geciktiriyordu). Kilit: bildirim ve widget metinleri arka planda da istenebilir.
  @ObservationIgnored private var tables: [AppLanguage: [String: Entry]] = [:]
  @ObservationIgnored private let tablesLock = NSLock()

  private enum Entry {
    case text(String)
    case list([String])
  }

  private init() {
    var pref = LanguagePreference.system
    if let saved = LocalStore.string(Self.languageKey), let p = LanguagePreference(raw: saved) {
      pref = p
    } else if LocalStore.string(Self.existingInstallKey) != nil {
      // Güncelleyen kullanıcı: arayüz birden telefon diline dönmesin.
      pref = .fixed(.tr)
      LocalStore.set(pref.raw, for: Self.languageKey)
    } else {
      LocalStore.set(pref.raw, for: Self.languageKey)
    }
    preference = pref
    language = pref.resolved
  }

  func setPreference(_ pref: LanguagePreference) {
    preference = pref
    language = pref.resolved
    LocalStore.set(pref.raw, for: Self.languageKey)
  }

  var layoutDirection: LayoutDirection { language.isRTL ? .rightToLeft : .leftToRight }

  /// Sunucuya giden dil (asistan, dua önerisi, rapor, bildirim kaydı). Almancayı tanımayan eski sunucu isteği reddetmesin
  /// diye `/app/config` `languageDe` bildirmedikçe Almanca yerine İngilizce gider.
  /// Fransızca, Endonezce, Urduca, Rusça, İspanyolca, İtalyanca, Malayca, Bengalce, Hintçe ve Tayca sunucu tanımaz: onlarda İngilizce gider.
  @MainActor var serverLanguage: String {
    switch language {
    case .tr, .en, .ar: language.rawValue
    case .de: AppControlStore.shared.supports("languageDe") ? "de" : "en"
    default: "en"
    }
  }
  /// Tayca'da sistem Budist takvimi (2569) kullanır: Gregoryen takvime sabitlenir.
  var locale: Locale { Locale(identifier: language == .th ? "th@calendar=gregorian" : language.rawValue) }

  /// Çeviri; anahtar yoksa Türkçe'ye, o da yoksa anahtarın kendisine düşer.
  func t(_ key: String, _ vars: [String: any CustomStringConvertible] = [:]) -> String {
    var text = lookup(key) ?? key
    for (name, value) in vars {
      text = text.replacingOccurrences(of: "{{\(name)}}", with: value.description)
    }
    return text
  }

  func list(_ key: String) -> [String] {
    for lang in [language, language.fallback, .tr] {
      if case .list(let items)? = table(lang)[key] { return items }
    }
    return []
  }

  private func lookup(_ key: String) -> String? {
    for lang in [language, language.fallback, .tr] {
      if case .text(let s)? = table(lang)[key] { return s }
    }
    return nil
  }

  private func table(_ lang: AppLanguage) -> [String: Entry] {
    tablesLock.lock()
    defer { tablesLock.unlock() }
    if let t = tables[lang] { return t }
    let t = Self.load(lang)
    tables[lang] = t
    return t
  }

  private static func load(_ lang: AppLanguage) -> [String: Entry] {
    guard
      let url = Bundle.main.url(forResource: lang.rawValue, withExtension: "json", subdirectory: "locales"),
      let data = try? Data(contentsOf: url),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    var out: [String: Entry] = [:]
    flatten(root, prefix: "", into: &out)
    return out
  }

  private static func flatten(_ node: [String: Any], prefix: String, into out: inout [String: Entry]) {
    for (key, value) in node {
      let path = prefix + key
      switch value {
      case let s as String: out[path] = .text(s)
      case let items as [Any]: out[path] = .list(items.compactMap { $0 as? String })
      case let child as [String: Any]: flatten(child, prefix: path + ".", into: &out)
      default: break
      }
    }
  }
}

/// Kısa yol: `t("home.tracker.title")`, `t("home.hero.entry", ["time": "05:12"])`.
func t(_ key: String, _ vars: [String: any CustomStringConvertible] = [:]) -> String {
  Localizer.shared.t(key, vars)
}
