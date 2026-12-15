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
  static let widgetPixelSize = 768

  static func widgetFileURL(in container: URL) -> URL {
    fileURL(in: container).deletingLastPathComponent().appendingPathComponent("org_logo_widget.png")
  }

  static func loadWidget(in container: URL? = containerURL) -> UIImage? {
    if let container, let data = try? Data(contentsOf: widgetFileURL(in: container)), let image = UIImage(data: data) {
      return image
    }
    return load(in: container)
  }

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
    let widgetRemoved = (try? FileManager.default.removeItem(at: widgetFileURL(in: container))) != nil
    try? FileManager.default.removeItem(at: metaURL(in: container))
    try? FileManager.default.removeItem(at: watchFileURL(in: container))
    return (try? FileManager.default.removeItem(at: url)) != nil || widgetRemoved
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

  // MARK: Filigran (widget ve saat; kullanıcı tercihi, varsayılan açık)

  static let watermarkWidgetsKey = "@salah_org_watermark_widgets"
  static let watermarkWatchKey = "@salah_org_watermark_watch"
  /// Saate giden gri tonlamalı logo: kenar uzunluğu (piksel) ve dosya adı.
  static let watchPixelSize = 160
  /// v3: biçimi pişirilmemiş, 160 px kareye sığdırılmış logo (biçim gönderirken `watchDark` ayarına göre pişirilir).
  static let watchFileName = "org_logo_watch_v3.png"

  static func watchFileURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(watchFileName)
  }

  static func isWatermarkWidgets(defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> Bool {
    flag(watermarkWidgetsKey, defaults: defaults)
  }

  static func isWatermarkWatch(defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> Bool {
    flag(watermarkWatchKey, defaults: defaults)
  }

  static func setWatermarkWidgets(_ on: Bool, defaults: UserDefaults? = UserDefaults(suiteName: suite)) {
    defaults?.set(on, forKey: watermarkWidgetsKey)
  }

  static func setWatermarkWatch(_ on: Bool, defaults: UserDefaults? = UserDefaults(suiteName: suite)) {
    defaults?.set(on, forKey: watermarkWatchKey)
  }

  private static func flag(_ key: String, defaults: UserDefaults?) -> Bool {
    guard let defaults, defaults.object(forKey: key) != nil else { return true }
    return defaults.bool(forKey: key)
  }

  struct WatermarkSource {
    var image: UIImage
    var tone: OrgPlateTone
    var look: OrgWatermarkLook
  }

  static func watermarkSource(
    surface: OrgWatermarkSurface,
    dark: Bool,
    in container: URL? = containerURL,
    defaults: UserDefaults? = UserDefaults(suiteName: suite)
  ) -> WatermarkSource? {
    let widget = surface == .widgetDark || surface == .widgetLight
    guard isVisible(defaults: defaults), widget ? isWatermarkWidgets(defaults: defaults) : isWatermarkWatch(defaults: defaults) else { return nil }
    let display = loadDisplay(defaults: defaults)
    let wm = resolveWatermark(display, surface: surface)
    guard wm.mode != .off else { return nil }
    let legacyVisual: OrgLookVisual = resolveOrgLook(display, theme: dark ? .dark : .light).visual == .none ? .none : .logo
    let visual = wm.visual ?? legacyVisual
    if visual == .none { return nil }
    if visual != .logo, let banner = OrgBannerShared.load(in: container) {
      return WatermarkSource(image: banner, tone: OrgBannerShared.tone(in: container), look: wm)
    }
    let watchLogo = widget ? nil : container.flatMap { try? Data(contentsOf: watchFileURL(in: $0)) }.flatMap { UIImage(data: $0) }
    guard let logo = watchLogo ?? loadWidget(in: container) else { return nil }
    return WatermarkSource(image: logo, tone: tone(in: container), look: wm)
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

nonisolated enum OrgBannerShared {
  static let directory = "OrgBanner"
  static let fileName = "org_banner.png"
  /// En/boy korunarak en çok bu genişlik (piksel).
  static let maxWidth = 600

  static func fileURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(fileName)
  }

  static var containerURL: URL? { OrgLogoShared.containerURL }

  static func metaURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent("org_banner.json")
  }

  static func hasMeta(in container: URL? = containerURL) -> Bool {
    guard let container else { return false }
    return FileManager.default.fileExists(atPath: metaURL(in: container).path)
  }

  /// Banner kabının tonu; bilgi yoksa beyaz.
  static func tone(in container: URL? = containerURL) -> OrgPlateTone {
    guard let container else { return .light }
    return OrgImageMeta.read(from: metaURL(in: container))?.tone ?? .light
  }

  static func load(in container: URL? = containerURL) -> UIImage? {
    guard let container, let data = try? Data(contentsOf: fileURL(in: container)) else { return nil }
    return UIImage(data: data)
  }

  static func write(_ png: Data, in container: URL) throws {
    let url = fileURL(in: container)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: url, options: .atomic)
  }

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

}

/// Filigran gösterilir mi: "logoyu uygulamada göster" açık, filigran anahtarı açık ve o temada görsel `none` değil.
nonisolated func watermarkShown(logoVisible: Bool, toggle: Bool, look: OrgLook) -> Bool {
  logoVisible && toggle && look.visual != .none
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

  /// Filigran ayarı: dört yüzey (`widgetLight`, `widgetDark`, `watchDark`, `watchLight`), her biri `{ mode, opacity, size }`.
  struct Watermark: Codable, Hashable {
    struct Setting: Codable, Hashable {
      var visual: String?
      var plate: String?
      var mode: String?
      var opacity: Double?
      var size: String?

      enum CodingKeys: String, CodingKey { case visual, plate, mode, opacity, size }

      init(mode: String? = nil, opacity: Double? = nil, size: String? = nil, visual: String? = nil, plate: String? = nil) {
        self.visual = visual
        self.plate = plate
        self.mode = mode
        self.opacity = opacity
        self.size = size
      }

      init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        visual = (try? c.decodeIfPresent(String.self, forKey: .visual)) ?? nil
        plate = (try? c.decodeIfPresent(String.self, forKey: .plate)) ?? nil
        mode = (try? c.decodeIfPresent(String.self, forKey: .mode)) ?? nil
        opacity = (try? c.decodeIfPresent(Double.self, forKey: .opacity)) ?? nil
        size = (try? c.decodeIfPresent(String.self, forKey: .size)) ?? nil
      }
    }

    var widgetLight: Setting?
    var widgetDark: Setting?
    var watchDark: Setting?
    var watchLight: Setting?
    var watchRound: Setting?
    var watchSquare: Setting?

    enum CodingKeys: String, CodingKey { case widgetLight, widgetDark, watchDark, watchLight, watchRound, watchSquare }

    init(widgetLight: Setting? = nil, widgetDark: Setting? = nil, watchDark: Setting? = nil, watchLight: Setting? = nil, watchRound: Setting? = nil, watchSquare: Setting? = nil) {
      self.widgetLight = widgetLight
      self.widgetDark = widgetDark
      self.watchDark = watchDark
      self.watchLight = watchLight
      self.watchRound = watchRound
      self.watchSquare = watchSquare
    }

    init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      widgetLight = (try? c.decodeIfPresent(Setting.self, forKey: .widgetLight)) ?? nil
      widgetDark = (try? c.decodeIfPresent(Setting.self, forKey: .widgetDark)) ?? nil
      watchDark = (try? c.decodeIfPresent(Setting.self, forKey: .watchDark)) ?? nil
      watchLight = (try? c.decodeIfPresent(Setting.self, forKey: .watchLight)) ?? nil
      watchRound = (try? c.decodeIfPresent(Setting.self, forKey: .watchRound)) ?? nil
      watchSquare = (try? c.decodeIfPresent(Setting.self, forKey: .watchSquare)) ?? nil
    }
  }

  /// Paylaşım kartı ve duvar kağıdı imzası: tasarım başına görünüm (`orman`, `gece`, `kagit`, `sade`).
  struct Cards: Codable, Hashable {
    var orman: Look?
    var gece: Look?
    var kagit: Look?
    var sade: Look?

    enum CodingKeys: String, CodingKey { case orman, gece, kagit, sade }

    init(orman: Look? = nil, gece: Look? = nil, kagit: Look? = nil, sade: Look? = nil) {
      self.orman = orman
      self.gece = gece
      self.kagit = kagit
      self.sade = sade
    }

    init(from decoder: Decoder) throws {
      guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
      orman = (try? c.decodeIfPresent(Look.self, forKey: .orman)) ?? nil
      gece = (try? c.decodeIfPresent(Look.self, forKey: .gece)) ?? nil
      kagit = (try? c.decodeIfPresent(Look.self, forKey: .kagit)) ?? nil
      sade = (try? c.decodeIfPresent(Look.self, forKey: .sade)) ?? nil
    }
  }

  var light: Look?
  var dark: Look?
  var watermark: Watermark?
  var cards: Cards?

  enum CodingKeys: String, CodingKey { case light, dark, watermark, cards }

  init(light: Look? = nil, dark: Look? = nil, watermark: Watermark? = nil, cards: Cards? = nil) {
    self.light = light
    self.dark = dark
    self.watermark = watermark
    self.cards = cards
  }

  init(from decoder: Decoder) throws {
    guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
    light = (try? c.decodeIfPresent(Look.self, forKey: .light)) ?? nil
    dark = (try? c.decodeIfPresent(Look.self, forKey: .dark)) ?? nil
    watermark = (try? c.decodeIfPresent(Watermark.self, forKey: .watermark)) ?? nil
    cards = (try? c.decodeIfPresent(Cards.self, forKey: .cards)) ?? nil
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

// MARK: - Filigran ayarı (panel, karar 2026-12-10)

nonisolated enum OrgWatermarkSurface: Equatable { case widgetLight, widgetDark, watchDark, watchLight, watchRound, watchSquare }
nonisolated enum OrgWatermarkMode: String, Equatable { case auto, original, gray, white, black, off }

nonisolated struct OrgWatermarkLook: Equatable {
  var mode: OrgWatermarkMode = .auto
  var opacity: Double
  var size: OrgLookSize = .m
  var visual: OrgLookVisual?
  var plate: OrgLookPlate?

  func plateTone(for imageTone: OrgPlateTone) -> OrgPlateTone? {
    orgPlate(look: OrgLook(plate: plate ?? .none), tone: imageTone)
  }

  /// Widget: logo kutusunun genişlik (%45-60-75) ve yükseklik (%55-70-85) oranı.
  var widgetWidthFraction: CGFloat { size == .s ? 0.45 : (size == .l ? 0.75 : 0.60) }
  var widgetHeightFraction: CGFloat { size == .s ? 0.55 : (size == .l ? 0.85 : 0.70) }
  /// Saat: logo genişliği ekranın tamamına göre %50-70-90.
  var watchWidthFraction: CGFloat { size == .s ? 0.50 : (size == .l ? 0.90 : 0.70) }
}

nonisolated let orgWatermarkOpacityRange: ClosedRange<Double> = 0.04...0.40

nonisolated func orgWatermarkDefaultOpacity(_ surface: OrgWatermarkSurface) -> Double {
  switch surface {
  case .widgetLight: return 0.10
  case .widgetDark: return 0.14
  case .watchDark, .watchLight, .watchRound, .watchSquare: return 0.22
  }
}

/// Yüzeyin filigran ayarı; `display` nil, alan eksik ya da geçersizse (bilinmeyen biçim/boyut, aralık dışı ya da sayı olmayan opaklık)
/// varsayılan: `auto`, yüzeye göre opaklık, `m`.
nonisolated func resolveWatermark(_ display: OrgDisplay?, surface: OrgWatermarkSurface) -> OrgWatermarkLook {
  let wm = display?.watermark
  let raw: OrgDisplay.Watermark.Setting?
  switch surface {
  case .widgetLight: raw = wm?.widgetLight
  case .widgetDark: raw = wm?.widgetDark
  case .watchDark: raw = wm?.watchDark
  case .watchLight: raw = wm?.watchLight
  // Geri uyum: yeni yüzey yoksa `watchDark`, o da yoksa varsayılan.
  case .watchRound: raw = wm?.watchRound ?? wm?.watchDark
  case .watchSquare: raw = wm?.watchSquare ?? wm?.watchDark
  }
  var opacity = orgWatermarkDefaultOpacity(surface)
  // Backend, web ve Android ile aynı: aralık dışı değer sınıra kırpılır, iki ondalığa yuvarlanır.
  if let value = raw?.opacity, value.isFinite {
    opacity = (min(orgWatermarkOpacityRange.upperBound, max(orgWatermarkOpacityRange.lowerBound, value)) * 100).rounded() / 100
  }
  return OrgWatermarkLook(
    mode: raw?.mode.flatMap(OrgWatermarkMode.init(rawValue:)) ?? .auto,
    opacity: opacity,
    size: raw?.size.flatMap(OrgLookSize.init(rawValue:)) ?? .m,
    visual: raw?.visual.flatMap(OrgLookVisual.init(rawValue:)),
    plate: raw?.plate.flatMap(OrgLookPlate.init(rawValue:)))
}

nonisolated enum OrgCardDesign: String, Equatable, CaseIterable { case orman, gece, kagit, sade }

/// Paylaşım kartı / duvar kağıdı imzasının görünümü. `cards.<tasarım>` varsa o; yoksa (ya da tasarım bilinmiyorsa)
/// kart zemini koyuysa `dark`, açıksa `light` Look.
nonisolated func resolveCardLook(_ display: OrgDisplay?, design: OrgCardDesign?, bgIsDark: Bool) -> OrgLook {
  var raw: OrgDisplay.Look?
  if let design, let cards = display?.cards {
    switch design {
    case .orman: raw = cards.orman
    case .gece: raw = cards.gece
    case .kagit: raw = cards.kagit
    case .sade: raw = cards.sade
    }
  }
  guard let raw else { return resolveOrgLook(display, theme: bgIsDark ? .dark : .light) }
  return OrgLook(
    visual: raw.visual.flatMap(OrgLookVisual.init(rawValue:)) ?? .auto,
    plate: raw.plate.flatMap(OrgLookPlate.init(rawValue:)) ?? .auto,
    size: raw.size.flatMap(OrgLookSize.init(rawValue:)) ?? .m)
}

/// `auto` için ters çevirme: zemin koyu ve logo koyuysa (kap tonu light) ya da zemin açık ve logo açıksa (kap tonu dark).
nonisolated func orgWatermarkInverts(darkSurface: Bool, tone: OrgPlateTone) -> Bool {
  darkSurface ? tone == .light : tone == .dark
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
