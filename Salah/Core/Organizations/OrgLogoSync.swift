import UIKit
import WidgetKit

/// Aktif derneğin logosunu App Group kapsayıcısına küçük PNG olarak indirir (widget'lar ve paylaşım kartları okur).
/// Logo değişince güncellenir; üyelik bitince, çıkışta ya da modül kapanınca silinir.
@MainActor
enum OrgLogoSync {
  enum Action: Equatable {
    case remove
    case keep
    case download(URL)
  }

  private static let urlKey = "@salah_org_logo_url_v1"
  private static var inFlight: String?

  /// Kopyalanacak logo adresi: modül açık ve oturum varken aktif üyeliğin logosu; yoksa nil.
  static func target(_ list: [OrgModels.Membership], enabled: Bool) -> String? {
    guard enabled, let logo = OrgLogic.active(list)?.org.logoUrl, !logo.isEmpty else { return nil }
    return logo
  }

  /// Hedef ile kayıtlı kopya karşılaştırılır: hedef yoksa sil, aynıysa ve dosya duruyorsa dokunma, değilse indir.
  static func action(target: String?, stored: String?, fileExists: Bool) -> Action {
    guard let target, let url = URL(string: target), url.scheme?.lowercased() == "https" else { return .remove }
    return stored == target && fileExists ? .keep : .download(url)
  }

  static func sync(_ list: [OrgModels.Membership], enabled: Bool) {
    guard !DebugLaunch.isIsolated else { return }
    OrgBannerSync.sync(list, enabled: enabled)
    let target = target(list, enabled: enabled)
    switch action(target: target, stored: LocalStore.string(urlKey), fileExists: OrgLogoShared.exists() && OrgLogoShared.loadMeta() != nil) {
    case .keep:
      return
    case .remove:
      inFlight = nil
      let removed = OrgLogoShared.remove()
      let hadURL = LocalStore.string(urlKey) != nil
      LocalStore.remove(urlKey)
      if removed || hadURL { WidgetCenter.shared.reloadAllTimelines() }
    case .download(let url):
      guard inFlight != url.absoluteString else { return }
      inFlight = url.absoluteString
      Task { await download(url) }
    }
  }

  private static func download(_ url: URL) async {
    defer { if inFlight == url.absoluteString { inFlight = nil } }
    guard let (data, response) = try? await URLSession.shared.data(from: url),
      (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
      let png = resized(data), let container = OrgLogoShared.containerURL,
      inFlight == url.absoluteString
    else { return }
    do {
      try OrgLogoShared.write(png, in: container)
      if let meta = OrgImageMeta.analyze(data) { OrgLogoShared.writeMeta(meta, in: container) }
    } catch {
      return
    }
    LocalStore.set(url.absoluteString, for: urlKey)
    WidgetCenter.shared.reloadAllTimelines()
  }

  /// Oranı koruyarak `pixelSize` kareye sığdırır; zemin saydam kalır (beyaz zemini görünüm çizer).
  static func resized(_ data: Data) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
    let side = CGFloat(OrgLogoShared.pixelSize)
    let ratio = min(side / image.size.width, side / image.size.height)
    let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
      image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
    }
  }
}
