import SwiftUI

/// Bir Kur'an Öğren bölümünün (Elif-Ba, Tecvid, Kelimeler, Dinletme) ortak çatıya bağlanma sözleşmesi.
/// Faz 2+ bölümleri `LearnProviders.register` ile kendini kaydeder; hub kartı o zaman "Yakında" olmaktan çıkar.
///
/// - Ders sırası `lessonOrder` ile verilir; kilit (`LearnProgressStore.isUnlocked`) bu sıraya göre çalışır.
/// - Ders içeriğini `lesson(id:)` üretir; ekran `LearnLessonView` ve ilerleme kaydı çatıdadır.
/// - Tekrar kartı kimlikleri `section.cardPrefix` ile başlar; içeriğini `reviewCard(id:)` verir (nil ise kart atlanır).
@MainActor
protocol LearnSectionProvider {
  var section: LearnSection { get }
  /// Bölümün ders kimlikleri, sıralı.
  var lessonOrder: [String] { get }
  func lesson(id: String) async -> LearnLesson?
  func reviewCard(id: String) async -> LearnReviewCard?
  /// Bölüm ana ekranı (ders listesi); hub kartına ve `salah://ogren/<bölüm>` bağlantısına dokunulunca açılır.
  func rootView() -> AnyView
}

@MainActor
@Observable
final class LearnProviders {
  static let shared: LearnProviders = {
    let providers = LearnProviders()
    // Elif-Ba da kayıtlı; ses dosyaları pakette olana kadar hub'da "Yakında" kalır (`isAvailable`).
    providers.register(LearnElifbaProvider())
    providers.register(LearnTajweedProvider())
    providers.register(LearnWordsProvider())
    providers.register(LearnReciteProvider())
    return providers
  }()
  @ObservationIgnored private var providers: [LearnSection: any LearnSectionProvider] = [:]
  /// Kayıt değişince hub'ın yenilenmesi için.
  private(set) var revision = 0

  func register(_ provider: any LearnSectionProvider) {
    providers[provider.section] = provider
    revision += 1
  }

  func provider(for section: LearnSection) -> (any LearnSectionProvider)? { providers[section] }

  /// Kart kimliğinin önekine göre sağlayıcı.
  func provider(forCard id: String) -> (any LearnSectionProvider)? {
    LearnSection.allCases.first { id.hasPrefix($0.cardPrefix) }.flatMap { providers[$0] }
  }

  /// Bölüm kartı açılabilir mi: sağlayıcı kayıtlı ve (Elif-Ba için) ses dosyaları pakette.
  func isAvailable(_ section: LearnSection) -> Bool {
    guard providers[section] != nil else { return false }
    return section != .elifba || LearnCatalog.elifbaAudioAvailable || DebugLaunch.elifbaReady
  }
}
