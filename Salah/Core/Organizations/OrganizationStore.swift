import Foundation
import Observation
import WidgetKit

/// Üyeliğim (tek dernek) ve "Dernek görünümü" ayarı. Üyelikler önbelleğe yazılır (renk açılışta hazır olsun);
/// ayar cihazda tutulur, varsayılan kapalı.
@MainActor
@Observable
final class OrganizationStore {
  static let shared = OrganizationStore()
  private static let cacheKey = "@salah_org_memberships_v1"
  private static let viewKey = "@salah_org_view_v1"

  private(set) var memberships: [OrgModels.Membership]
  private(set) var orgView: Bool
  /// "Dernek logosunu uygulamada göster" (cihaz tercihi, App Group; widget okur). Varsayılan açık.
  private(set) var logoVisible: Bool
  /// Filigran anahtarları (cihaz tercihi, App Group; widget okur, saate gönderilir). Varsayılan açık.
  private(set) var watermarkWidgets: Bool
  private(set) var watermarkWatch: Bool

  /// Derneğim ekranı açılınca katılma önizlemesine gidecek bağlantı (bir kez tüketilir).
  var pendingLink: OrgLogic.Link?

  private init() {
    memberships = LocalStore.decode([OrgModels.Membership].self, Self.cacheKey) ?? []
    orgView = LocalStore.string(Self.viewKey) == "1"
    logoVisible = OrgLogoShared.isVisible()
    watermarkWidgets = OrgLogoShared.isWatermarkWidgets()
    watermarkWatch = OrgLogoShared.isWatermarkWatch()
  }

  /// Üyelik (aktif ya da bekleyen); yoksa nil.
  var current: OrgModels.Membership? { OrgLogic.current(memberships) }

  /// Aktif üyelik: ana sayfa logosu, widget ve paylaşım kartları bunu kullanır. Modül kapalıysa ya da oturum yoksa nil.
  var active: OrgModels.Membership? { enabled ? OrgLogic.active(memberships) : nil }

  /// Modül görünür ve oturum açık.
  var enabled: Bool { OrganizationAPI.available && AuthStore.shared.isAuthenticated }

  /// Dernek görünümü açıkken uygulama rengini belirleyen dernek rengi.
  var orgColor: AppColor? {
    guard let active else { return nil }
    return OrgLogic.color(active.org.color)
  }

  /// Ayarlardaki seçim ile dernek renginden çıkan taban renk (Ramazan tonu `AppColorStore`da üstüne biner).
  func baseColor(choice: AppColor) -> AppColor {
    OrgLogic.effectiveColor(choice: choice, org: orgColor, viewOn: orgView, ramadan: nil)
  }

  func setOrgView(_ on: Bool) {
    orgView = on
    LocalStore.set(on ? "1" : "0", for: Self.viewKey)
    AppColorStore.shared.refresh()
  }

  func setLogoVisible(_ on: Bool) {
    logoVisible = on
    OrgLogoShared.setVisible(on)
    WidgetCenter.shared.reloadAllTimelines()
    WatchBridge.shared.push()
  }

  func setWatermarkWidgets(_ on: Bool) {
    watermarkWidgets = on
    OrgLogoShared.setWatermarkWidgets(on)
    WidgetCenter.shared.reloadAllTimelines()
  }

  func setWatermarkWatch(_ on: Bool) {
    watermarkWatch = on
    OrgLogoShared.setWatermarkWatch(on)
    WatchBridge.shared.push()
  }

  /// Üyeliği yeniler; oturum ya da modül kapalıysa temizler (widget logosu da silinir).
  func refresh() async {
    guard enabled else {
      if !memberships.isEmpty { apply([]) } else { OrgLogoSync.sync([], enabled: false) }
      return
    }
    do {
      apply(try await OrganizationAPI.list())
    } catch {
      return
    }
  }

  func replace(_ list: [OrgModels.Membership]) {
    apply(list)
  }

  /// Üyelik değişti (katıl, paylaşım izni). Tek üyelik: yeni kayıt eskisinin yerine geçer.
  func update(_ membership: OrgModels.Membership) {
    replace([membership])
  }

  func remove(_ id: String) {
    replace(memberships.filter { $0.id != id })
  }

  private func apply(_ list: [OrgModels.Membership]) {
    memberships = list
    if let data = try? JSONEncoder().encode(list), let text = String(data: data, encoding: .utf8) {
      LocalStore.set(text, for: Self.cacheKey)
    }
    OrgLogoSync.sync(list, enabled: enabled)
    if !DebugLaunch.isIsolated, OrgLogoShared.storeDisplay(active?.org.display) {
      WidgetCenter.shared.reloadAllTimelines()
      WatchBridge.shared.push()
    }
    AppColorStore.shared.refresh()
  }
}
