import CoreImage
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
    switch action(target: target, stored: LocalStore.string(urlKey), fileExists: cachedLogoIsComplete()) {
    case .keep:
      return
    case .remove:
      inFlight = nil
      let removed = OrgLogoShared.remove()
      let hadURL = LocalStore.string(urlKey) != nil
      LocalStore.remove(urlKey)
      if removed || hadURL {
        WidgetCenter.shared.reloadAllTimelines()
        WatchBridge.shared.push()
      }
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
      let png = resized(data), let widget = widgetPNG(data), let container = OrgLogoShared.containerURL,
      inFlight == url.absoluteString
    else { return }
    if LocalStore.string(urlKey) != url.absoluteString {
      try? FileManager.default.removeItem(at: OrgLogoShared.widgetFileURL(in: container))
    }
    do {
      try OrgLogoShared.write(png, in: container)
      try widget.write(to: OrgLogoShared.widgetFileURL(in: container), options: .atomic)
      if let meta = OrgImageMeta.analyze(data) { OrgLogoShared.writeMeta(meta, in: container) }
      if let watch = resized(data, side: OrgLogoShared.watchPixelSize) {
        try? FileManager.default.createDirectory(at: OrgLogoShared.watchFileURL(in: container).deletingLastPathComponent(), withIntermediateDirectories: true)
        try? watch.write(to: OrgLogoShared.watchFileURL(in: container), options: .atomic)
      }
    } catch {
      return
    }
    LocalStore.set(url.absoluteString, for: urlKey)
    WidgetCenter.shared.reloadAllTimelines()
    WatchBridge.shared.push()
  }

  private static func cachedLogoIsComplete() -> Bool {
    guard let container = OrgLogoShared.containerURL else { return false }
    return OrgLogoShared.exists(in: container) && OrgLogoShared.loadMeta(in: container) != nil &&
      FileManager.default.fileExists(atPath: OrgLogoShared.watchFileURL(in: container).path) &&
      FileManager.default.fileExists(atPath: OrgLogoShared.widgetFileURL(in: container).path)
  }

  /// Widget'a logonun doğal oranını koruyan, saydam ve daha yüksek çözünürlüklü kopya.
  static func widgetPNG(_ data: Data) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
    let side = CGFloat(OrgLogoShared.widgetPixelSize)
    let ratio = min(1, side / max(image.size.width, image.size.height))
    let size = CGSize(width: max(1, (image.size.width * ratio).rounded()), height: max(1, (image.size.height * ratio).rounded()))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
  }

  static func watchWatermarkPNG(_ source: OrgLogoShared.WatermarkSource) -> Data? {
    let plate = source.look.plateTone(for: source.tone)
    let dark = plate.map { $0 == .dark } ?? true
    guard let png = source.image.pngData(),
          let toned = bakedWatchWatermark(png, look: source.look, tone: source.tone, dark: dark)
    else { return nil }
    let side = CGFloat(OrgLogoShared.watchPixelSize)
    guard let plate else { return resized(toned, side: Int(side)) }
    guard let image = UIImage(data: toned), image.size.width > 0, image.size.height > 0 else { return nil }
    let scale = side / max(image.size.width, image.size.height)
    let width = image.size.width * scale, height = image.size.height * scale
    let bounds = CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
      let edge = min(width, height)
      (plate == .light ? UIColor.white : UIColor(red: 21 / 255, green: 35 / 255, blue: 29 / 255, alpha: 1)).setFill()
      UIBezierPath(roundedRect: bounds, cornerRadius: edge * 0.16).fill()
      image.draw(in: bounds.insetBy(dx: edge * 0.07, dy: edge * 0.07))
    }
  }

  /// Saat filigranı: ham 160 px logoya `watchSquare` biçimi pişirilir (opaklık pişirilmez; saydam zemin korunur).
  /// `original` değişmez, `gray` gri tonlama, `white`/`black` alfa korunmuş siluet, `auto` gri (+ koyu zeminde koyu logoda ters).
  private static func bakedWatchWatermark(_ png: Data, look: OrgWatermarkLook, tone: OrgPlateTone, dark: Bool) -> Data? {
    guard look.mode != .off else { return nil }
    if look.mode == .original { return png }
    guard let input = CIImage(data: png) else { return nil }
    var output = input
    switch look.mode {
    case .white, .black:
      guard let matrix = CIFilter(name: "CIColorMatrix") else { return nil }
      let level: CGFloat = look.mode == .white ? 1 : 0
      matrix.setValue(input, forKey: kCIInputImageKey)
      matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
      matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
      matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
      matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
      matrix.setValue(CIVector(x: level, y: level, z: level, w: 0), forKey: "inputBiasVector")
      guard let out = matrix.outputImage else { return nil }
      output = out
    default:
      guard let filter = CIFilter(name: "CIColorControls") else { return nil }
      filter.setValue(input, forKey: kCIInputImageKey)
      filter.setValue(0, forKey: kCIInputSaturationKey)
      guard let gray = filter.outputImage else { return nil }
      output = gray
      if look.mode == .auto, orgWatermarkInverts(darkSurface: dark, tone: tone), let invert = CIFilter(name: "CIColorInvert") {
        invert.setValue(output, forKey: kCIInputImageKey)
        if let inverted = invert.outputImage { output = inverted }
      }
    }
    return CIContext().pngRepresentation(of: output, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
  }

  /// Oranı koruyarak `pixelSize` kareye sığdırır; zemin saydam kalır (beyaz zemini görünüm çizer).
  static func resized(_ data: Data, side pixels: Int = OrgLogoShared.pixelSize) -> Data? {
    guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
    let side = CGFloat(pixels)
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
