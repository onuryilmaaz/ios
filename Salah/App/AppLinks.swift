import Foundation

/// `salah://` derin bağlantıları (widget'lar ve bildirimler). RN: App.tsx `handleUrl`.
///   home | prayer → Ana sayfa, qibla, alarms, hutbe → ana sayfa yığını,
///   zikirler[/sabah|/aksam] → sabah ve akşam zikirleri, gunun-okumasi → Günün okuması,
///   istatistik → İbadet sekmesinde istatistikler, tracker/<tür> → ilgili kayıt formu, sure/<n>[/<ayet>] → Kur'an'da sure, mushaf → kalınan Mushaf sayfası, ogren[/<bölüm>] → Kur'an Öğren.
///   https://salah-app.com/d/<slug>?c=<KOD> → dernek katılma önizlemesi.
///   paywall | plus → Salah Plus: üyeye üyelik ekranı, değilse paywall.
@Observable
final class AppLinks {
  static let shared = AppLinks()

  /// İbadet sekmesi açılınca gösterilecek kayıt formu (bir kez tüketilir).
  var pendingForm: ActivityType?
  /// İstatistikler bölümüne kaydırma isteği (bir kez tüketilir).
  var pendingInsights = false
  /// Uygulama içinden açılan bağlantı (ör. Cuma kartından Kehf): RootView işler ve sıfırlar.
  var request: URL?

  enum Target: Equatable {
    case home(HomeRoute?)
    case tracker(ActivityType?, insights: Bool)
    /// Kur'an sekmesinde Mushaf, kalınan sayfadan.
    case mushaf
    /// Kur'an sekmesinde ezber.
    case hifz
    /// Kur'an sekmesinde sure, isteğe bağlı ayet (`sure/18`, `sure/18/10`).
    case surah(Int, Int?)
    /// Kur'an sekmesinde Kur'an Öğren (`ogren`, `ogren/<elifba|tecvid|kelimeler|dinlet>`).
    case learn(LearnSection?)
    case plus
  }

  static func target(for url: URL) -> Target? {
    // Evrensel bağlantı `https://salah-app.com/d/<slug>?c=<KOD>`: Derneğim ekranında katılma önizlemesi.
    if let link = OrgLogic.parse(url: url) {
      MainActor.assumeIsolated { OrganizationStore.shared.pendingLink = link }
      return .home(.organizations)
    }
    guard let scheme = url.scheme?.lowercased(), ["salah", "com.onur6541.salah"].contains(scheme) else { return nil }
    let parts = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }
    switch parts.first?.lowercased() {
    case "home", "prayer": return .home(nil)
    case "paywall", "plus": return .plus
    case "organizations":
      if parts.count == 1 {
        // Dernek panosu bildirimi: `salah://organizations?org=<uuid>&item=<uuid>` → üye alanı öğe ayrıntısı.
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func uuid(_ name: String) -> String? {
          query.first { $0.name == name }?.value.flatMap { UUID(uuidString: $0) }?.uuidString.lowercased()
        }
        if let org = uuid("org"), let item = uuid("item") { return .home(.memberItem(org, item)) }
        return .home(.organizations)
      }
      guard let (org, activity) = OrgLogic.ActivityTarget.parse(Array(parts.dropFirst())) else { return nil }
      return .home(.orgActivity(org, activity))
    case "qibla": return .home(.qibla)
    case "alarms": return .home(.alarms)
    case "hutbe": return .home(.hutbe)
    case "hatim": return .home(.hatimPlan)
    case "imsakiye": return .home(.imsakiye)
    case "oruc": return .home(.fastJournal)
    case "zekat": return .home(.zakat)
    case "kaza": return .home(.kaza)
    case "zikir": return .home(.dhikr)
    case "zikirler": return .home(.ezkar(EzkarSession(link: parts.dropFirst().first)))
    case "gunun-okumasi": return .home(.dailyReading)
    case "defter": return .home(.duaJournal)
    case "yil": return .home(.yearSummary)
    case "mushaf": return .mushaf
    case "ezber": return .hifz
    case "ogren": return .learn(parts.dropFirst().first.flatMap { LearnSection(link: $0) })
    case "sure":
      guard let id = parts.dropFirst().first.flatMap(Int.init), (1...114).contains(id) else { return nil }
      let verse = parts.dropFirst(2).first.flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
      return .surah(id, verse)
    case "seri":
      if let code = parts.dropFirst().first { MainActor.assumeIsolated { StreakCircleAPI.pendingCode = code.uppercased() } }
      return .home(.circles)
    case "grup":
      if let code = parts.dropFirst().first { MainActor.assumeIsolated { HatimGroupAPI.pendingCode = code } }
      return .home(.hatimGroups)
    case "istatistik": return .tracker(nil, insights: true)
    case "tracker": return .tracker(parts.dropFirst().first.flatMap { ActivityType(rawValue: $0) }, insights: false)
    default: return nil
    }
  }
}
