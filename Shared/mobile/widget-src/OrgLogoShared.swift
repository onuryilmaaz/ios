import Foundation
import UIKit

/// Dernek logosunun App Group kapsayıcısındaki küçük PNG kopyası. Uygulama (`OrgLogoSync`) yazar; ana ekran widget'ları
/// ve paylaşım kartları okur. Üyelik yoksa, ayrılınca, çıkışta ya da modül kapanınca dosya silinir.
nonisolated enum OrgLogoShared {
  static let suite = "group.com.onur6541.salah.shared"
  static let directory = "OrgLogo"
  static let fileName = "org_logo.png"
  /// Kenar uzunluğu (piksel); widget'ta 16-18 pt, kartta 20 pt çizilir.
  static let pixelSize = 96

  /// Kapsayıcı içindeki dosya yolu (saf; testte geçici klasörle denenir).
  static func fileURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(fileName)
  }

  static var containerURL: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite) }

  static func load(in container: URL? = containerURL) -> UIImage? {
    guard let container, let data = try? Data(contentsOf: fileURL(in: container)) else { return nil }
    return UIImage(data: data)
  }

  static func write(_ png: Data, in container: URL) throws {
    let url = fileURL(in: container)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: url, options: .atomic)
  }

  /// Dosya yoksa da sessizce geçer. Silindiyse true.
  @discardableResult
  static func remove(in container: URL? = containerURL) -> Bool {
    guard let container else { return false }
    let url = fileURL(in: container)
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    try? FileManager.default.removeItem(at: metaURL(in: container))
    return (try? FileManager.default.removeItem(at: url)) != nil
  }

  static func exists(in container: URL? = containerURL) -> Bool {
    guard let container else { return false }
    return FileManager.default.fileExists(atPath: fileURL(in: container).path)
  }

  // MARK: Kap tonu ve oran (logonun dosyasıyla birlikte saklanır)

  static let metaFileName = "org_logo.json"

  static func metaURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(metaFileName)
  }

  static func writeMeta(_ meta: OrgImageMeta, in container: URL) {
    OrgImageMeta.write(meta, to: metaURL(in: container))
  }

  static func loadMeta(in container: URL? = containerURL) -> OrgImageMeta? {
    guard let container else { return nil }
    return OrgImageMeta.read(from: metaURL(in: container))
  }

  /// Kap tonu: dosya yoksa ya da bilgi okunamazsa beyaz (bugünkü davranış).
  static func tone(in container: URL? = containerURL) -> OrgPlateTone { loadMeta(in: container)?.tone ?? .light }

  // MARK: "Logoyu göster" anahtarı (kullanıcı tercihi; widget'lar da okur)

  static let visibleKey = "@salah_org_logo_visible"

  /// Anahtar App Group UserDefaults'ta; yoksa true.
  static func isVisible(defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> Bool {
    guard let defaults, defaults.object(forKey: visibleKey) != nil else { return true }
    return defaults.bool(forKey: visibleKey)
  }

  static func setVisible(_ on: Bool, defaults: UserDefaults? = UserDefaults(suiteName: suite)) {
    defaults?.set(on, forKey: visibleKey)
  }

  /// Widget rozeti için: anahtar açık ve logo dosyası var.
  static func badgeShown(in container: URL? = containerURL) -> Bool { isVisible() && exists(in: container) }
}

/// Kap zemini: `light` beyaz kap, `dark` koyu kap (slate-900 jetonu, kenarlık yok).
nonisolated enum OrgPlateTone: String, Codable, Equatable {
  case light, dark
}

/// Başlıkta, paylaşım imzasında, duvar kağıdında ne gösterilir.
nonisolated enum OrgHeaderVisual: Equatable {
  case banner, wideLogo, logo
}

/// Logo en/boy oranı bu değer ve üstündeyse (banner yokken) geniş logo sayılır.
nonisolated let orgWideLogoAspect: Double = 1.8
/// Bu bağıl parlaklığın üstündeki logo "açık" sayılır, kabı koyu olur.
nonisolated let orgLightLogoThreshold: Double = 0.82

/// `pixels`: satır satır RGBA, 8 bit, düz (premultiplied değil) alfa; uzunluk w*h*4. Alfa > 0.5 piksellerin ortalama
/// bağıl parlaklığı > 0.82 ise logo açıktır ve kap koyu olur. Opak piksel yoksa beyaz kap.
nonisolated func orgPlateTone(pixels: [UInt8], width: Int, height: Int) -> OrgPlateTone {
  guard width > 0, height > 0, pixels.count >= width * height * 4 else { return .light }
  var sum = 0.0
  var count = 0
  for i in 0..<(width * height) {
    let o = i * 4
    guard Double(pixels[o + 3]) / 255 > 0.5 else { continue }
    sum += 0.2126 * Double(pixels[o]) / 255 + 0.7152 * Double(pixels[o + 1]) / 255 + 0.0722 * Double(pixels[o + 2]) / 255
    count += 1
  }
  guard count > 0 else { return .light }
  return sum / Double(count) > orgLightLogoThreshold ? .dark : .light
}

/// Banner varsa banner; yoksa oran >= 1.8 ise geniş logo; değilse yuvarlak logo.
nonisolated func orgHeaderVisual(hasBanner: Bool, logoAspect: Double?) -> OrgHeaderVisual {
  if hasBanner { return .banner }
  if let logoAspect, logoAspect >= orgWideLogoAspect { return .wideLogo }
  return .logo
}

/// Görselin dosyasıyla yan yana saklanan bilgi: kap tonu ve en/boy oranı (genişlik / yükseklik).
nonisolated struct OrgImageMeta: Codable, Equatable {
  var tone: OrgPlateTone
  var aspect: Double

  static func write(_ meta: OrgImageMeta, to url: URL) {
    guard let data = try? JSONEncoder().encode(meta) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: url, options: .atomic)
  }

  static func read(from url: URL) -> OrgImageMeta? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(OrgImageMeta.self, from: data)
  }

  /// Görseli 32x32'ye küçültüp tonu hesaplar; oran özgün piksel boyutundan.
  static func analyze(_ data: Data) -> OrgImageMeta? {
    guard let image = UIImage(data: data), let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return nil }
    let side = 32
    var raw = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = raw.withUnsafeMutableBytes { buffer -> Bool in
      guard let ctx = CGContext(
        data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      ctx.interpolationQuality = .medium
      ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drawn else { return nil }
    // Premultiplied -> düz alfa.
    for i in 0..<(side * side) {
      let o = i * 4
      let a = Int(raw[o + 3])
      guard a > 0, a < 255 else { continue }
      for c in 0..<3 { raw[o + c] = UInt8(min(255, Int(raw[o + c]) * 255 / a)) }
    }
    return OrgImageMeta(tone: orgPlateTone(pixels: raw, width: side, height: side), aspect: Double(cg.width) / Double(cg.height))
  }
}
