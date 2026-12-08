import Foundation
import Observation

/// Üyeliklerim, vitrin dernek ve "Dernek görünümü" ayarı. Üyelikler önbelleğe yazılır (renk açılışta hazır olsun);
/// ayar cihazda tutulur, varsayılan kapalı.
@MainActor
@Observable
final class OrganizationStore {
  static let shared = OrganizationStore()
  private static let cacheKey = "@salah_org_memberships_v1"
  private static let viewKey = "@salah_org_view_v1"

  private(set) var memberships: [OrgModels.Membership]
  /// Vitrin derneğin sayfası (ana sayfa kartı).
  private(set) var showcasePage: OrgModels.Page?
  private(set) var orgView: Bool

  /// Derneğim ekranı açılınca katılma önizlemesine gidecek bağlantı (bir kez tüketilir).
  var pendingLink: OrgLogic.Link?

  private init() {
    memberships = LocalStore.decode([OrgModels.Membership].self, Self.cacheKey) ?? []
    orgView = LocalStore.string(Self.viewKey) == "1"
  }

  var showcase: OrgModels.Membership? { OrgLogic.showcase(memberships) }

  /// Modül görünür ve oturum açık.
  var enabled: Bool { OrganizationAPI.available && AuthStore.shared.isAuthenticated }

  /// Dernek görünümü açıkken uygulama rengini belirleyen vitrin rengi.
  var showcaseColor: AppColor? {
    guard enabled, let showcase else { return nil }
    return OrgLogic.color(showcase.org.color)
  }

  /// Ayarlardaki seçim ile vitrin renginden çıkan taban renk (Ramazan tonu `AppColorStore`da üstüne biner).
  func baseColor(choice: AppColor) -> AppColor {
    OrgLogic.effectiveColor(choice: choice, showcase: showcaseColor, viewOn: orgView, ramadan: nil)
  }

  func setOrgView(_ on: Bool) {
    orgView = on
    LocalStore.set(on ? "1" : "0", for: Self.viewKey)
    AppColorStore.shared.refresh()
  }

  /// Üyelikleri ve vitrin sayfasını yeniler; oturum ya da modül kapalıysa temizler.
  func refresh() async {
    guard enabled else {
      if !memberships.isEmpty || showcasePage != nil { apply([]) }
      return
    }
    do {
      apply(try await OrganizationAPI.list())
    } catch {
      return
    }
    await loadShowcasePage()
  }

  func loadShowcasePage() async {
    guard let showcase else {
      showcasePage = nil
      return
    }
    if let page = try? await OrganizationAPI.page(showcase.id) { showcasePage = page }
  }

  func replace(_ list: [OrgModels.Membership]) {
    apply(list)
    Task { await loadShowcasePage() }
  }

  /// Tek üyelik değişti (katıl, paylaşım izni).
  func update(_ membership: OrgModels.Membership) {
    var list = memberships
    if let index = list.firstIndex(where: { $0.id == membership.id }) { list[index] = membership } else { list.append(membership) }
    replace(list)
  }

  func remove(_ id: String) {
    replace(memberships.filter { $0.id != id })
  }

  private func apply(_ list: [OrgModels.Membership]) {
    memberships = list
    if list.isEmpty { showcasePage = nil }
    if let data = try? JSONEncoder().encode(list), let text = String(data: data, encoding: .utf8) {
      LocalStore.set(text, for: Self.cacheKey)
    }
    AppColorStore.shared.refresh()
  }
}
