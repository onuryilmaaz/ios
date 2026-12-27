import Foundation

/// Akademi içerik çevirisi: `learn-academy-<dil>.json` düz sözlüğü (anahtar Türkçe metnin kendisi; `tr` için dosya yok).
/// Dosya seçili dil için bir kez okunur, dil değişince yenilenir. Ekran yazıları buradan değil `academy.*` anahtarlarından gelir.
struct AcademyText {
  let language: AppLanguage
  let table: [String: String]

  private static var cached: AcademyText?

  static var current: AcademyText {
    let language = Localizer.shared.language
    if let cached, cached.language == language { return cached }
    let fresh = AcademyText(language: language, table: load(language) ?? [:])
    cached = fresh
    return fresh
  }

  static func text(_ tr: String) -> String { current.text(tr) }

  static func load(_ language: AppLanguage, bundle: Bundle = .main) -> [String: String]? {
    guard language != .tr else { return nil }
    return LearnCatalog.load([String: String].self, "learn-academy-" + language.rawValue, bundle: bundle)
  }

  /// Sözlükte yoksa Türkçe metin.
  func text(_ tr: String) -> String { language == .tr ? tr : lookup(tr) ?? tr }

  /// Ezber satırı (`@m.`, `@r.`) ve kelime (`@w.`): sözlükte yoksa boş; boş metin çizilmez.
  func value(_ key: String, _ tr: String) -> String { language == .tr ? tr : lookup(key) ?? "" }

  /// Ezber satırının anlamı. Duada `@m` yoksa Türkçe anlamın sözlükteki karşılığı denenir.
  func meaning(lesson: String, line: Int, _ tr: String, dua: Bool) -> String {
    if language == .tr { return tr }
    return lookup("@m.\(lesson).\(line)") ?? (dua ? lookup(tr) : nil) ?? ""
  }

  private func lookup(_ key: String) -> String? {
    table[key].flatMap { $0.isEmpty ? nil : $0 }
  }

  /// HadeethEnc bağlantıları okuyanın dilinde açılır (İtalyanca yok: İngilizce).
  static func localizedURL(_ url: String, language: AppLanguage) -> String {
    guard language != .tr else { return url }
    let code = language == .it ? "en" : language.rawValue
    return url.replacingOccurrences(of: "hadeethenc.com/tr/", with: "hadeethenc.com/\(code)/")
  }
}
