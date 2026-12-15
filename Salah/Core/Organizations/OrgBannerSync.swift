import UIKit
import WidgetKit

extension OrgBannerShared {
  /// Dernekte banner adresi varsa (boş değilse) o; yoksa nil (her yerde logoya düşülür).
  static func bannerURL(_ org: OrgModels.Summary) -> URL? {
    guard let raw = org.bannerUrl, !raw.isEmpty else { return nil }
    return URL(string: raw)
  }

  /// Paylaşım imzası için: banner tanımlı ve yerel kopya hazırsa görsel; değilse nil (logo + ad çizilir).
  static func display(for org: OrgModels.Summary) -> UIImage? {
    bannerURL(org) == nil ? nil : load()
  }
}

/// Aktif derneğin banner'ını yerel PNG olarak tutar (`OrgLogoSync` kalıbı); kaldırılınca, ayrılınca, çıkışta silinir.
@MainActor
enum OrgBannerSync {
  private static let urlKey = "@salah_org_banner_url_v1"
  private static var inFlight: String?

  static func target(_ list: [OrgModels.Membership], enabled: Bool) -> String? {
    guard enabled, let banner = OrgLogic.active(list)?.org.bannerUrl, !banner.isEmpty else { return nil }
    return banner
  }

  static func sync(_ list: [OrgModels.Membership], enabled: Bool) {
    let target = target(list, enabled: enabled)
    switch OrgLogoSync.action(target: target, stored: LocalStore.string(urlKey), fileExists: OrgBannerShared.exists() && OrgBannerShared.hasMeta()) {
    case .keep:
      return
    case .remove:
      inFlight = nil
      if OrgBannerShared.remove() { refreshSurfaces() }
      LocalStore.remove(urlKey)
    case .download(let url):
      guard inFlight != url.absoluteString else { return }
      inFlight = url.absoluteString
      if LocalStore.string(urlKey) != url.absoluteString, OrgBannerShared.remove() { refreshSurfaces() }
      Task { await download(url) }
    }
  }

  private static func download(_ url: URL) async {
    defer { if inFlight == url.absoluteString { inFlight = nil } }
    guard let (data, response) = try? await URLSession.shared.data(from: url),
      (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
      let png = resized(data), let container = OrgBannerShared.containerURL,
      inFlight == url.absoluteString
    else { return }
    do {
      try OrgBannerShared.write(png, in: container)
      if let meta = OrgImageMeta.analyze(data) { OrgImageMeta.write(meta, to: OrgBannerShared.metaURL(in: container)) }
    } catch {
      return
    }
    LocalStore.set(url.absoluteString, for: urlKey)
    refreshSurfaces()
  }

  private static func refreshSurfaces() {
    WidgetCenter.shared.reloadAllTimelines()
    WatchBridge.shared.push()
  }

  /// En/boy korunur; genişlik `maxWidth` pikselden büyükse küçülür (küçük görsel büyütülmez). Zemin saydam kalır.
  static func resized(_ data: Data) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
    let pixelW = image.size.width * image.scale
    let pixelH = image.size.height * image.scale
    let ratio = min(1, CGFloat(OrgBannerShared.maxWidth) / pixelW)
    let size = CGSize(width: (pixelW * ratio).rounded(), height: max(1, (pixelH * ratio).rounded()))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
  }
}
