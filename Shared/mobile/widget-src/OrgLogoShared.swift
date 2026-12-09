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

  /// Widget rozeti için: anahtar açık, logo dosyası var ve widget'ın temasındaki görünüm ayarı `none` değil.
  static func badgeShown(dark: Bool, in container: URL? = containerURL, defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> Bool {
    isVisible(defaults: defaults) && exists(in: container) && look(dark: dark, defaults: defaults).visual != .none
  }

  /// Rozetin kare kenarı (görünüm ayarının boyutundan); rozet yoksa 0.
  static func badgeSize(dark: Bool, in container: URL? = containerURL, defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> CGFloat {
    badgeShown(dark: dark, in: container, defaults: defaults) ? look(dark: dark, defaults: defaults).size.badge : 0
  }

  // MARK: Görünüm ayarı (panelden gelen `display`; widget da okur)

  static let displayKey = "@salah_org_display_v1"

  static func loadDisplay(defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> OrgDisplay? {
    guard let data = defaults?.data(forKey: displayKey) else { return nil }
    return try? JSONDecoder().decode(OrgDisplay.self, from: data)
  }

  /// `display` yazılır (nil: silinir). Değiştiyse true (çağıran widget'ları yeniler).
  @discardableResult
  static func storeDisplay(_ display: OrgDisplay?, defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> Bool {
    guard let defaults else { return false }
    let before = defaults.data(forKey: displayKey)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    if let display, let data = try? encoder.encode(display) {
      guard before != data else { return false }
      defaults.set(data, forKey: displayKey)
    } else {
      guard before != nil else { return false }
      defaults.removeObject(forKey: displayKey)
    }
    return true
  }

  static func look(dark: Bool, defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> OrgLook {
    resolveOrgLook(loadDisplay(defaults: defaults), theme: dark ? .dark : .light)
  }
}

// MARK: - Görünüm ayarı

/// Panelden gelen `display`: `{ light: Look, dark: Look }`. Alanlar ham metin; bilinmeyen değer ya da beklenmeyen biçim
/// çözümlemeyi bozmaz, `resolveOrgLook` varsayılana çevirir.
nonisolated struct OrgDisplay: Codable, Hashable {
  struct Look: Codable, Hashable {
    var visual: String?
    var plate: String?
    var size: String?

    enum CodingKeys: String, CodingKey { case visual, plate, size }

    init(visual: String? = nil, plate: String? = nil, size: String? = nil) {
      self.visual = visual
      self.plate = plate
      self.size = size
    }

    init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      visual = (try? c.decodeIfPresent(String.self, forKey: .visual)) ?? nil
      plate = (try? c.decodeIfPresent(String.self, forKey: .plate)) ?? nil
      size = (try? c.decodeIfPresent(String.self, forKey: .size)) ?? nil
    }
  }

  var light: Look?
  var dark: Look?

  enum CodingKeys: String, CodingKey { case light, dark }

  init(light: Look? = nil, dark: Look? = nil) {
    self.light = light
    self.dark = dark
  }

  init(from decoder: Decoder) throws {
    guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
    light = (try? c.decodeIfPresent(Look.self, forKey: .light)) ?? nil
    dark = (try? c.decodeIfPresent(Look.self, forKey: .dark)) ?? nil
  }
}

nonisolated enum OrgLookTheme: Equatable { case light, dark }

nonisolated enum OrgLookVisual: String, Equatable { case auto, logo, banner, none }
nonisolated enum OrgLookPlate: String, Equatable { case auto, white, dark, none }
nonisolated enum OrgLookSize: String, Equatable {
  case s, m, l

  /// Ana sayfa başlığı: kap yüksekliği.
  var headerHeight: CGFloat { self == .s ? 26 : (self == .l ? 38 : 32) }
  /// Ana sayfa başlığı: kapsülün en çok genişliği.
  var headerMaxWidth: CGFloat { self == .s ? 80 : (self == .l ? 120 : 96) }
  /// Widget rozeti kenarı.
  var badge: CGFloat { self == .s ? 22 : (self == .l ? 30 : 26) }
  /// Paylaşım ve duvar kağıdı imzası ölçeği.
  var signatureScale: CGFloat { self == .s ? 0.85 : (self == .l ? 1.2 : 1) }
}

nonisolated struct OrgLook: Equatable {
  var visual: OrgLookVisual = .auto
  var plate: OrgLookPlate = .auto
  var size: OrgLookSize = .m
}

/// Seçili tema için görünüm; `display` nil, alan eksik ya da değer bilinmiyorsa `{ auto, auto, m }`.
nonisolated func resolveOrgLook(_ display: OrgDisplay?, theme: OrgLookTheme) -> OrgLook {
  guard let raw = theme == .dark ? display?.dark : display?.light else { return OrgLook() }
  return OrgLook(
    visual: raw.visual.flatMap(OrgLookVisual.init(rawValue:)) ?? .auto,
    plate: raw.plate.flatMap(OrgLookPlate.init(rawValue:)) ?? .auto,
    size: raw.size.flatMap(OrgLookSize.init(rawValue:)) ?? .m)
}

/// Görünüm ayarına göre başlık görseli; nil: `none`, hiçbir yerde gösterilmez.
/// `auto`: banner > geniş logo > logo. `logo`: banner olsa da logo (geniş logoysa kapsülde). `banner`: banner, yoksa `auto`.
nonisolated func orgHeaderVisual(look: OrgLook, hasBanner: Bool, logoAspect: Double?) -> OrgHeaderVisual? {
  switch look.visual {
  case .none: return nil
  case .auto: return orgHeaderVisual(hasBanner: hasBanner, logoAspect: logoAspect)
  case .logo: return orgHeaderVisual(hasBanner: false, logoAspect: logoAspect)
  case .banner: return orgHeaderVisual(hasBanner: hasBanner, logoAspect: logoAspect)
  }
}

/// Kap zemini: `white`/`dark` zorlar, `auto` hesaplanan ton; nil: kap yok (`none`).
nonisolated func orgPlate(look: OrgLook, tone: OrgPlateTone) -> OrgPlateTone? {
  switch look.plate {
  case .auto: return tone
  case .white: return .light
  case .dark: return .dark
  case .none: return nil
  }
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
