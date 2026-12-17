import Foundation
import Testing
import UIKit
@testable import Salah

/// Dernekler: rol yetkisi, renk seçimi, bağlantı ayrıştırma, konum eşleme, model çözümleme.
@MainActor
struct OrganizationTests {
  func membership(role: String = "member", status: String = "active", color: String = "navy") -> OrgModels.Membership {
    .init(
      org: .init(id: "o1", slug: "yildiz", name: "Yıldız Derneği", logoUrl: nil, color: color, city: "Kocaeli", district: "Gebze", joinMode: "open"),
      role: role, status: status, shareLearn: false, joinedAt: nil)
  }

  @Test func rolePermissions() {
    #expect(OrgLogic.canManage("owner") && OrgLogic.canManage("admin"))
    #expect(!OrgLogic.canManage("teacher") && !OrgLogic.canManage("member"))
    #expect(OrgLogic.canSeeLearners("teacher") && OrgLogic.canSeeLearners("owner") && OrgLogic.canSeeLearners("admin"))
    #expect(!OrgLogic.canSeeLearners("member"))
    #expect(OrgLogic.canCreateHatim("teacher") && OrgLogic.canCreateHatim("owner") && OrgLogic.canCreateHatim("admin"))
    #expect(!OrgLogic.canCreateHatim("member"))
    #expect(!OrgLogic.canLeave("owner") && OrgLogic.canLeave("member"))
  }

  @Test func colorChoice() {
    #expect(OrgLogic.color("burgundy") == .burgundy)
    #expect(OrgLogic.color("custom") == nil)
    #expect(OrgLogic.color("red") == nil)
    // Görünüm kapalı: kullanıcının seçimi. Açık: vitrin rengi. Ramazan her ikisinden önce.
    #expect(OrgLogic.effectiveColor(choice: .forest, org: .navy, viewOn: false, ramadan: nil) == .forest)
    #expect(OrgLogic.effectiveColor(choice: .forest, org: .navy, viewOn: true, ramadan: nil) == .navy)
    #expect(OrgLogic.effectiveColor(choice: .forest, org: .navy, viewOn: true, ramadan: .burgundy) == .burgundy)
    #expect(OrgLogic.effectiveColor(choice: .custom, org: nil, viewOn: true, ramadan: nil) == .custom)
  }

  @Test func singleMembership() {
    let active = membership()
    var pending = membership(status: "pending")
    pending.org.id = "p"
    #expect(OrgLogic.current([]) == nil && OrgLogic.active([]) == nil)
    #expect(OrgLogic.active([active])?.id == "o1")
    // Bekleyen üyelikte ana sayfa logosu, widget ve kart imzası yok; ama Derneğim ekranı bekleme durumunu gösterir.
    #expect(OrgLogic.active([pending]) == nil)
    #expect(OrgLogic.current([pending])?.id == "p")
    // Bir hesap yalnız bir derneğe katılır (bekleyen dahil); ayrılınca yeniden katılabilir.
    #expect(OrgLogic.canJoin([]))
    #expect(!OrgLogic.canJoin([active]) && !OrgLogic.canJoin([pending]))
  }

  @Test func alreadyInOrgErrorMapsToText() {
    let body = Data(#"{"error":"already_in_org"}"#.utf8)
    #expect(OrganizationAPI.errorText(APIError.http(status: 409, body: body)) == t("orgs.error.alreadyInOrg"))
    #expect(t("orgs.error.alreadyInOrg") != "orgs.error.alreadyInOrg")
  }

  @Test func logoSyncDecisions() {
    var withLogo = membership()
    withLogo.org.logoUrl = "https://cdn.example.com/yildiz.png"
    var pending = withLogo
    pending.status = "pending"
    #expect(OrgLogoSync.target([withLogo], enabled: true) == "https://cdn.example.com/yildiz.png")
    // Modül kapalı / oturum yok, bekleyen üyelik, logosuz dernek: kopya tutulmaz.
    #expect(OrgLogoSync.target([withLogo], enabled: false) == nil)
    #expect(OrgLogoSync.target([pending], enabled: true) == nil)
    #expect(OrgLogoSync.target([membership()], enabled: true) == nil)
    #expect(OrgLogoSync.target([], enabled: true) == nil)

    let url = "https://cdn.example.com/yildiz.png"
    #expect(OrgLogoSync.action(target: nil, stored: url, fileExists: true) == .remove)
    #expect(OrgLogoSync.action(target: url, stored: url, fileExists: true) == .keep)
    // Dosya silinmişse ya da logo değiştiyse yeniden indirilir.
    #expect(OrgLogoSync.action(target: url, stored: url, fileExists: false) == .download(URL(string: url)!))
    let next = "https://cdn.example.com/yeni.png"
    #expect(OrgLogoSync.action(target: next, stored: url, fileExists: true) == .download(URL(string: next)!))
    #expect(OrgLogoSync.action(target: "http://cdn.example.com/a.png", stored: nil, fileExists: false) == .remove)
  }

  @Test func plateToneFollowsLuminance() {
    func px(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255, n: Int = 4) -> [UInt8] {
      Array((0..<n).map { _ in [r, g, b, a] }.joined())
    }
    #expect(orgPlateTone(pixels: px(255, 255, 255), width: 2, height: 2) == .dark)
    #expect(orgPlateTone(pixels: px(0, 0, 0), width: 2, height: 2) == .light)
    #expect(orgPlateTone(pixels: px(255, 255, 255, 0), width: 2, height: 2) == .light)
    // Saydam pikseller sayılmaz: opak beyaz + saydam siyah => açık logo.
    #expect(orgPlateTone(pixels: px(255, 255, 255, 255, n: 2) + px(0, 0, 0, 0, n: 2), width: 2, height: 2) == .dark)
    // Eşik: 0.82'nin altı beyaz kap (210/255 ~ 0.82).
    #expect(orgPlateTone(pixels: px(200, 200, 200), width: 2, height: 2) == .light)
    #expect(orgPlateTone(pixels: px(215, 215, 215), width: 2, height: 2) == .dark)
    #expect(orgPlateTone(pixels: [], width: 0, height: 0) == .light)
  }

  @Test func headerVisualRules() {
    #expect(orgHeaderVisual(hasBanner: true, logoAspect: 3) == .banner)
    #expect(orgHeaderVisual(hasBanner: false, logoAspect: 1.8) == .wideLogo)
    #expect(orgHeaderVisual(hasBanner: false, logoAspect: 1.79) == .logo)
    #expect(orgHeaderVisual(hasBanner: false, logoAspect: 1) == .logo)
    #expect(orgHeaderVisual(hasBanner: false, logoAspect: nil) == .logo)
  }

  @Test func resolveLookDefaults() {
    let d = OrgLook()
    #expect(d == OrgLook(visual: .auto, plate: .auto, size: .m))
    #expect(resolveOrgLook(nil, theme: .light) == d && resolveOrgLook(nil, theme: .dark) == d)
    // Eksik alan: yalnız o alan varsayılan; eksik tema: varsayılan.
    let partial = OrgDisplay(light: .init(visual: "none"), dark: nil)
    #expect(resolveOrgLook(partial, theme: .light) == OrgLook(visual: .none, plate: .auto, size: .m))
    #expect(resolveOrgLook(partial, theme: .dark) == d)
    // Bilinmeyen değer varsayılana düşer, geçerli olanlar korunur.
    let odd = OrgDisplay(light: .init(visual: "hologram", plate: "dark", size: "xl"))
    #expect(resolveOrgLook(odd, theme: .light) == OrgLook(visual: .auto, plate: .dark, size: .m))
    // Açık ve koyu ayrı.
    let both = OrgDisplay(light: .init(visual: "logo", plate: "white", size: "s"), dark: .init(visual: "banner", plate: "none", size: "l"))
    #expect(resolveOrgLook(both, theme: .light) == OrgLook(visual: .logo, plate: .white, size: .s))
    #expect(resolveOrgLook(both, theme: .dark) == OrgLook(visual: .banner, plate: .none, size: .l))
  }

  @Test func lookSizes() {
    #expect(OrgLookSize.s.headerHeight == 26 && OrgLookSize.m.headerHeight == 32 && OrgLookSize.l.headerHeight == 38)
    #expect(OrgLookSize.s.headerMaxWidth == 80 && OrgLookSize.m.headerMaxWidth == 96 && OrgLookSize.l.headerMaxWidth == 120)
    #expect(OrgLookSize.s.badge == 22 && OrgLookSize.m.badge == 26 && OrgLookSize.l.badge == 30)
    #expect(OrgLookSize.s.signatureScale == 0.85 && OrgLookSize.m.signatureScale == 1 && OrgLookSize.l.signatureScale == 1.2)
  }

  @Test func lookVisualAndPlateRules() {
    func vis(_ v: OrgLookVisual, banner: Bool, aspect: Double?) -> OrgHeaderVisual? {
      orgHeaderVisual(look: OrgLook(visual: v, plate: .auto, size: .m), hasBanner: banner, logoAspect: aspect)
    }
    #expect(vis(.auto, banner: true, aspect: 1) == .banner)
    #expect(vis(.none, banner: true, aspect: 3) == nil)
    #expect(vis(.logo, banner: true, aspect: 1) == .logo)
    #expect(vis(.logo, banner: true, aspect: 2) == .wideLogo)
    #expect(vis(.banner, banner: true, aspect: 1) == .banner)
    #expect(vis(.banner, banner: false, aspect: 2) == .wideLogo)
    #expect(vis(.banner, banner: false, aspect: 1) == .logo)
    func plate(_ p: OrgLookPlate, _ tone: OrgPlateTone) -> OrgPlateTone? {
      orgPlate(look: OrgLook(visual: .auto, plate: p, size: .m), tone: tone)
    }
    #expect(plate(.auto, .dark) == .dark && plate(.auto, .light) == .light)
    #expect(plate(.white, .dark) == .light && plate(.dark, .light) == .dark)
    #expect(plate(.none, .dark) == nil)
  }

  @Test func displayJSONDecoding() throws {
    let decode = { (json: String) throws -> OrgModels.Summary in
      try JSONDecoder().decode(OrgModels.Summary.self, from: Data(json.utf8))
    }
    let base = #""id":"o1","slug":"y","name":"Y","color":"navy","joinMode":"open""#
    #expect(try decode("{\(base)}").display == nil)
    #expect(try decode("{\(base),\"display\":null}").display == nil)
    let full = try decode("{\(base),\"display\":{\"light\":{\"visual\":\"logo\",\"plate\":\"white\",\"size\":\"s\"},\"dark\":{\"visual\":\"none\"},\"extra\":1}}")
    #expect(resolveOrgLook(full.display, theme: .light) == OrgLook(visual: .logo, plate: .white, size: .s))
    #expect(resolveOrgLook(full.display, theme: .dark) == OrgLook(visual: .none, plate: .auto, size: .m))
    // Beklenmeyen biçimler çözümlemeyi bozmaz.
    for bad in [#""display":"x""#, #""display":[1]"#, #""display":{"light":"x","dark":{"size":5}}"#] {
      let org = try decode("{\(base),\(bad)}")
      #expect(resolveOrgLook(org.display, theme: .light) == OrgLook() && resolveOrgLook(org.display, theme: .dark) == OrgLook())
    }
  }

  @Test func displayStoredInDefaults() throws {
    let defaults = try #require(UserDefaults(suiteName: "org.display.test.\(UUID().uuidString)"))
    #expect(OrgLogoShared.loadDisplay(defaults: defaults) == nil)
    let display = OrgDisplay(light: .init(visual: "logo", plate: "none", size: "l"))
    #expect(OrgLogoShared.storeDisplay(display, defaults: defaults))
    #expect(!OrgLogoShared.storeDisplay(display, defaults: defaults))
    #expect(OrgLogoShared.look(dark: false, defaults: defaults) == OrgLook(visual: .logo, plate: .none, size: .l))
    #expect(OrgLogoShared.look(dark: true, defaults: defaults) == OrgLook())
    #expect(OrgLogoShared.storeDisplay(nil, defaults: defaults))
    #expect(OrgLogoShared.loadDisplay(defaults: defaults) == nil)
  }

  @Test func logoVisibleKeyDefaultsToTrue() throws {
    let name = "orglogo-visible-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(OrgLogoShared.visibleKey == "@salah_org_logo_visible")
    #expect(OrgLogoShared.isVisible(defaults: defaults))
    OrgLogoShared.setVisible(false, defaults: defaults)
    #expect(!OrgLogoShared.isVisible(defaults: defaults))
    OrgLogoShared.setVisible(true, defaults: defaults)
    #expect(OrgLogoShared.isVisible(defaults: defaults))
  }

  @Test func watermarkKeysDefaultToTrue() throws {
    let name = "orglogo-watermark-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(OrgLogoShared.watermarkWidgetsKey == "@salah_org_watermark_widgets")
    #expect(OrgLogoShared.watermarkWatchKey == "@salah_org_watermark_watch")
    #expect(OrgLogoShared.isWatermarkWidgets(defaults: defaults))
    #expect(OrgLogoShared.isWatermarkWatch(defaults: defaults))
    OrgLogoShared.setWatermarkWidgets(false, defaults: defaults)
    #expect(!OrgLogoShared.isWatermarkWidgets(defaults: defaults))
    #expect(OrgLogoShared.isWatermarkWatch(defaults: defaults))
    OrgLogoShared.setWatermarkWatch(false, defaults: defaults)
    #expect(!OrgLogoShared.isWatermarkWatch(defaults: defaults))
  }

  @Test func resolveWatermarkWatchSurfacesAndFallback() throws {
    // Hiçbiri yoksa varsayılan.
    for surface in [OrgWatermarkSurface.watchRound, .watchSquare] {
      #expect(resolveWatermark(nil, surface: surface) == OrgWatermarkLook(mode: .auto, opacity: 0.22, size: .m))
    }
    // Yeni yüzey yoksa watchDark.
    let legacy = OrgDisplay(watermark: .init(watchDark: .init(mode: "gray", opacity: 0.3, size: "l")))
    #expect(resolveWatermark(legacy, surface: .watchSquare) == OrgWatermarkLook(mode: .gray, opacity: 0.3, size: .l))
    #expect(resolveWatermark(legacy, surface: .watchRound) == OrgWatermarkLook(mode: .gray, opacity: 0.3, size: .l))
    // Yeni yüzey watchDark'ı geçer; ikisi birbirinden bağımsız.
    let both = OrgDisplay(watermark: .init(watchDark: .init(mode: "gray"), watchRound: .init(mode: "white", size: "s"), watchSquare: .init(mode: "black", opacity: 0.1)))
    #expect(resolveWatermark(both, surface: .watchRound) == OrgWatermarkLook(mode: .white, opacity: 0.22, size: .s))
    #expect(resolveWatermark(both, surface: .watchSquare) == OrgWatermarkLook(mode: .black, opacity: 0.1, size: .m))
    let json = try JSONDecoder().decode(OrgDisplay.self, from: Data(#"{"watermark":{"watchSquare":{"mode":"off"},"watchRound":"x"}}"#.utf8))
    #expect(resolveWatermark(json, surface: .watchSquare).mode == .off)
    #expect(resolveWatermark(json, surface: .watchRound).mode == .auto)
    #expect(OrgWatermarkLook(opacity: 0.2, size: .s).watchWidthFraction == 0.5)
    #expect(OrgWatermarkLook(opacity: 0.2, size: .m).watchWidthFraction == 0.7)
    #expect(OrgWatermarkLook(opacity: 0.2, size: .l).watchWidthFraction == 0.9)
  }

  @Test func resolveCardLookRules() throws {
    let display = OrgDisplay(
      light: .init(visual: "logo", plate: "white", size: "s"), dark: .init(visual: "banner", plate: "dark", size: "l"),
      cards: .init(orman: .init(visual: "none"), gece: .init(visual: "logo", plate: "none", size: "bogus")))
    // Tasarım ayarı varsa o (zemin parlaklığı önemsiz); bilinmeyen alan varsayılana düşer.
    #expect(resolveCardLook(display, design: .orman, bgIsDark: false) == OrgLook(visual: .none, plate: .auto, size: .m))
    #expect(resolveCardLook(display, design: .gece, bgIsDark: false) == OrgLook(visual: .logo, plate: .none, size: .m))
    // Tasarım ayarı yoksa luminance kuralı.
    #expect(resolveCardLook(display, design: .kagit, bgIsDark: false) == OrgLook(visual: .logo, plate: .white, size: .s))
    #expect(resolveCardLook(display, design: .sade, bgIsDark: true) == OrgLook(visual: .banner, plate: .dark, size: .l))
    // Tasarımı olmayan yüzey.
    #expect(resolveCardLook(display, design: nil, bgIsDark: true) == OrgLook(visual: .banner, plate: .dark, size: .l))
    #expect(resolveCardLook(nil, design: .orman, bgIsDark: true) == OrgLook())
    let decoded = try JSONDecoder().decode(OrgDisplay.self, from: Data(#"{"cards":{"kagit":{"visual":"banner"},"sade":"x"}}"#.utf8))
    #expect(resolveCardLook(decoded, design: .kagit, bgIsDark: true).visual == .banner)
    #expect(resolveCardLook(decoded, design: .sade, bgIsDark: true) == OrgLook())
    let bad = try JSONDecoder().decode(OrgDisplay.self, from: Data(#"{"cards":[1]}"#.utf8))
    #expect(resolveCardLook(bad, design: .orman, bgIsDark: false) == OrgLook())
  }

  @Test func watermarkShownRule() {
    let auto = OrgLook()
    #expect(watermarkShown(logoVisible: true, toggle: true, look: auto))
    #expect(!watermarkShown(logoVisible: false, toggle: true, look: auto))
    #expect(!watermarkShown(logoVisible: true, toggle: false, look: auto))
    #expect(!watermarkShown(logoVisible: true, toggle: true, look: OrgLook(visual: .none)))
    #expect(watermarkShown(logoVisible: true, toggle: true, look: OrgLook(visual: .banner)))
  }

  @Test func resolveWatermarkDefaultsAndSurfaces() {
    let surfaces: [OrgWatermarkSurface] = [.widgetLight, .widgetDark, .watchDark, .watchLight]
    let opacities = [0.10, 0.14, 0.22, 0.22]
    for display in [nil, OrgDisplay(), OrgDisplay(watermark: .init())] {
      for (surface, opacity) in zip(surfaces, opacities) {
        #expect(resolveWatermark(display, surface: surface) == OrgWatermarkLook(mode: .auto, opacity: opacity, size: .m))
      }
    }
    let wm = OrgDisplay.Watermark(
      widgetLight: .init(mode: "white", opacity: 0.3, size: "l"), widgetDark: .init(mode: "off"),
      watchDark: .init(mode: "gray", opacity: 0.04, size: "s"), watchLight: .init(mode: "original", opacity: 0.4))
    let display = OrgDisplay(watermark: wm)
    #expect(resolveWatermark(display, surface: .widgetLight) == OrgWatermarkLook(mode: .white, opacity: 0.3, size: .l))
    #expect(resolveWatermark(display, surface: .widgetDark) == OrgWatermarkLook(mode: .off, opacity: 0.14, size: .m))
    #expect(resolveWatermark(display, surface: .watchDark) == OrgWatermarkLook(mode: .gray, opacity: 0.04, size: .s))
    #expect(resolveWatermark(display, surface: .watchLight) == OrgWatermarkLook(mode: .original, opacity: 0.4, size: .m))
  }

  @Test func watermarkSelectsBannerIndependentlyOfTheHeader() throws {
    let name = "org-watermark-banner-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    let container = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    defer {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: container)
    }
    let banner = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 30)).pngData {
      UIColor.red.setFill()
      $0.fill(CGRect(x: 0, y: 0, width: 90, height: 30))
    }
    try OrgBannerShared.write(banner, in: container)
    let display = OrgDisplay(
      light: .init(visual: "none"), dark: .init(visual: "none"),
      watermark: .init(
        widgetLight: .init(size: "l", visual: "banner", plate: "white"),
        watchSquare: .init(size: "s", visual: "auto", plate: "dark")))
    OrgLogoShared.storeDisplay(display, defaults: defaults)
    let widget = try #require(OrgLogoShared.watermarkSource(surface: .widgetLight, dark: false, in: container, defaults: defaults))
    #expect(widget.image.size.width == widget.image.size.height * 3)
    #expect(widget.look.plateTone(for: widget.tone) == .light)
    #expect(widget.look.size == .l)
    let watch = try #require(OrgLogoShared.watermarkSource(surface: .watchSquare, dark: true, in: container, defaults: defaults))
    #expect(watch.look.plateTone(for: watch.tone) == .dark)
    #expect(watch.look.size == .s)
    #expect(OrgLogoShared.watermarkSource(surface: .widgetDark, dark: true, in: container, defaults: defaults) == nil)
  }

  @Test func resolveWatermarkInvalidValues() {
    for bad in [Double.nan, Double.infinity] {
      let d = OrgDisplay(watermark: .init(watchDark: .init(mode: "bogus", opacity: bad, size: "xl")))
      #expect(resolveWatermark(d, surface: .watchDark) == OrgWatermarkLook(mode: .auto, opacity: 0.22, size: .m))
    }
    // Aralık dışı sınıra kırpılır.
    for (value, expected) in [(0.0, 0.04), (0.039, 0.04), (-0.2, 0.04), (0.401, 0.40), (1, 0.40)] {
      let d = OrgDisplay(watermark: .init(watchDark: .init(opacity: value)))
      #expect(resolveWatermark(d, surface: .watchDark).opacity == expected)
    }
    let edge = OrgDisplay(watermark: .init(widgetLight: .init(opacity: 0.40), widgetDark: .init(opacity: 0.04)))
    #expect(resolveWatermark(edge, surface: .widgetDark).opacity == 0.04)
    #expect(resolveWatermark(edge, surface: .widgetLight).opacity == 0.40)
  }

  @Test func watermarkSizeFractionsAndInvert() {
    #expect(OrgWatermarkLook(opacity: 0.1, size: .s).widgetWidthFraction == 0.45)
    #expect(OrgWatermarkLook(opacity: 0.1, size: .m).widgetWidthFraction == 0.60)
    #expect(OrgWatermarkLook(opacity: 0.1, size: .l).widgetWidthFraction == 0.75)
    #expect(OrgWatermarkLook(opacity: 0.1, size: .s).widgetHeightFraction == 0.55)
    #expect(OrgWatermarkLook(opacity: 0.1, size: .l).widgetHeightFraction == 0.85)
    #expect(orgWatermarkInverts(darkSurface: true, tone: .light))
    #expect(!orgWatermarkInverts(darkSurface: true, tone: .dark))
    #expect(orgWatermarkInverts(darkSurface: false, tone: .dark))
    #expect(!orgWatermarkInverts(darkSurface: false, tone: .light))
  }

  @Test func watermarkJSONDecoding() throws {
    let decode = { (json: String) throws -> OrgDisplay in try JSONDecoder().decode(OrgDisplay.self, from: Data(json.utf8)) }
    let full = try decode(#"{"watermark":{"widgetLight":{"mode":"black","opacity":0.12,"size":"s"},"watchDark":{"mode":"gray"},"x":1}}"#)
    #expect(resolveWatermark(full, surface: .widgetLight) == OrgWatermarkLook(mode: .black, opacity: 0.12, size: .s))
    #expect(resolveWatermark(full, surface: .watchDark) == OrgWatermarkLook(mode: .gray, opacity: 0.22, size: .m))
    #expect(resolveWatermark(full, surface: .widgetDark) == OrgWatermarkLook(mode: .auto, opacity: 0.14, size: .m))
    for bad in [#"{"watermark":null}"#, #"{"watermark":"x"}"#, #"{"watermark":[1]}"#, #"{"watermark":{"widgetLight":"x","watchDark":{"opacity":"hi","mode":5}}}"#] {
      let d = try decode(bad)
      #expect(resolveWatermark(d, surface: .widgetLight) == OrgWatermarkLook(mode: .auto, opacity: 0.10, size: .m))
      #expect(resolveWatermark(d, surface: .watchDark) == OrgWatermarkLook(mode: .auto, opacity: 0.22, size: .m))
    }
    // Biçim korunur (kodla/çöz).
    let defaults = try #require(UserDefaults(suiteName: "org.wm.test.\(UUID().uuidString)"))
    #expect(OrgLogoShared.storeDisplay(full, defaults: defaults))
    #expect(OrgLogoShared.loadDisplay(defaults: defaults) == full)
  }

  @Test func imageMetaAnalyzeAndStore() throws {
    let white = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100)).pngData { context in
      UIColor.white.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    }
    let meta = try #require(OrgImageMeta.analyze(white))
    #expect(meta.tone == .dark && meta.aspect == 2)
    let container = FileManager.default.temporaryDirectory.appendingPathComponent("orgmeta-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: container) }
    OrgLogoShared.writeMeta(meta, in: container)
    #expect(OrgLogoShared.loadMeta(in: container) == meta)
    #expect(OrgLogoShared.tone(in: container) == .dark)
    try OrgLogoShared.write(Data([0]), in: container)
    #expect(OrgLogoShared.remove(in: container))
    #expect(OrgLogoShared.loadMeta(in: container) == nil && OrgLogoShared.tone(in: container) == .light)
  }

  @Test func logoFileWriteAndCleanup() throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent("orglogo-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: container) }
    #expect(OrgLogoShared.fileURL(in: container).path.hasSuffix("OrgLogo/org_logo.png"))
    #expect(!OrgLogoShared.exists(in: container) && !OrgLogoShared.remove(in: container))

    // Büyük, dikdörtgen kaynak 96x96 kareye küçülür.
    let source = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).pngData { context in
      UIColor.red.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    }
    let png = try #require(OrgLogoSync.resized(source))
    let image = try #require(UIImage(data: png))
    #expect(Int(image.size.width * image.scale) == OrgLogoShared.pixelSize)
    #expect(Int(image.size.height * image.scale) == OrgLogoShared.pixelSize)
    #expect(OrgLogoSync.resized(Data("not an image".utf8)) == nil)

    try OrgLogoShared.write(png, in: container)
    #expect(OrgLogoShared.exists(in: container) && OrgLogoShared.load(in: container) != nil)
    #expect(OrgLogoShared.loadWidget(in: container)?.size == image.size)
    let largeSource = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 600)).pngData { context in
      UIColor.red.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
    }
    let widget = try #require(OrgLogoSync.widgetPNG(largeSource))
    try widget.write(to: OrgLogoShared.widgetFileURL(in: container), options: .atomic)
    let largeLogo = try #require(OrgLogoShared.loadWidget(in: container))
    #expect(Int(largeLogo.size.width * largeLogo.scale) == OrgLogoShared.widgetPixelSize)
    #expect(largeLogo.size.width == 2 * largeLogo.size.height)
    #expect(OrgLogoShared.remove(in: container))
    #expect(OrgLogoShared.loadWidget(in: container) == nil)
    #expect(!OrgLogoShared.exists(in: container) && OrgLogoShared.load(in: container) == nil)
  }

  @Test func bannerSelectionAndSync() throws {
    var org = membership().org
    #expect(OrgBannerShared.bannerURL(org) == nil)
    org.bannerUrl = ""
    #expect(OrgBannerShared.bannerURL(org) == nil)
    org.bannerUrl = "https://cdn.example.com/b.png"
    #expect(OrgBannerShared.bannerURL(org) == URL(string: "https://cdn.example.com/b.png"))
    // Eski yanıtta bannerUrl yok: çözülür, nil kalır.
    let old = Data(#"{"id":"o1","slug":"y","name":"Y","logoUrl":null,"color":"navy","city":null,"district":null,"joinMode":"open"}"#.utf8)
    #expect(try JSONDecoder().decode(OrgModels.Summary.self, from: old).bannerUrl == nil)

    var withBanner = membership()
    withBanner.org.bannerUrl = "https://cdn.example.com/b.png"
    var pending = withBanner
    pending.status = "pending"
    #expect(OrgBannerSync.target([withBanner], enabled: true) == "https://cdn.example.com/b.png")
    #expect(OrgBannerSync.target([withBanner], enabled: false) == nil)
    #expect(OrgBannerSync.target([pending], enabled: true) == nil)
    #expect(OrgBannerSync.target([membership()], enabled: true) == nil)

    // Dar ekranda banner SALAH yazısına çarpmaz, geniş ekranda 96'yı geçmez.
    #expect(HomeHeader.bannerMaxWidth(headerWidth: 343) < 96)
    #expect(HomeHeader.bannerMaxWidth(headerWidth: 800) == 96)
    #expect(HomeHeader.bannerMaxWidth(headerWidth: 288) >= 48)
  }

  @Test func bannerFileLifecycle() throws {
    let container = FileManager.default.temporaryDirectory.appendingPathComponent("orgbanner-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: container) }
    #expect(OrgBannerShared.fileURL(in: container).path.hasSuffix("OrgBanner/org_banner.png"))
    #expect(!OrgBannerShared.exists(in: container) && !OrgBannerShared.remove(in: container))

    // 1200x400 kaynak: oran korunarak 600x200.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 400), format: format).pngData { context in
      UIColor.red.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 1200, height: 400))
    }
    let png = try #require(OrgBannerSync.resized(source))
    let image = try #require(UIImage(data: png))
    #expect(Int(image.size.width * image.scale) == 600 && Int(image.size.height * image.scale) == 200)
    #expect(OrgBannerSync.resized(Data("not an image".utf8)) == nil)

    try OrgBannerShared.write(png, in: container)
    #expect(OrgBannerShared.exists(in: container) && OrgBannerShared.load(in: container) != nil)
    #expect(OrgBannerShared.remove(in: container))
    #expect(!OrgBannerShared.exists(in: container) && OrgBannerShared.load(in: container) == nil)
  }

  @Test func parsesLinksAndCodes() {
    #expect(OrgLogic.parse("https://salah-app.com/d/yildiz?c=k7m2qpxa") == .init(slug: "yildiz", code: "K7M2QPXA"))
    #expect(OrgLogic.parse(url: URL(string: "salah://d/yildiz?c=K7M2QPXA")!) == .init(slug: "yildiz", code: "K7M2QPXA"))
    #expect(OrgLogic.parse(url: URL(string: "salah://example.com/d/yildiz?c=K7M2QPXA")!) == nil)
    #expect(OrgLogic.parse("https://salah-app.com/d/yildiz") == .init(slug: "yildiz", code: nil))
    #expect(OrgLogic.parse("https://www.salah-app.com/d/yildiz-2?c=BADCODE0") == .init(slug: "yildiz-2", code: nil))
    #expect(OrgLogic.parse("k7m2qpxa") == .init(slug: nil, code: "K7M2QPXA"))
    #expect(OrgLogic.parse("  K7M2-QPXA ") == .init(slug: nil, code: "K7M2QPXA"))
    #expect(OrgLogic.parse("https://example.com/d/yildiz?c=K7M2QPXA") == nil)
    #expect(OrgLogic.parse("https://salah-app.com/legal") == nil)
    #expect(OrgLogic.parse("http://salah-app.com/d/yildiz") == nil || OrgLogic.parse("http://salah-app.com/d/yildiz")?.slug == nil)
    #expect(OrgLogic.parse("hello") == nil)
    #expect(OrgLogic.inviteLink(slug: "yildiz", code: "K7M2QPXA") == "https://salah-app.com/d/yildiz?c=K7M2QPXA")
  }

  @Test func universalLinkRoutesToOrganizations() {
    let store = OrganizationStore.shared
    store.pendingLink = nil
    #expect(AppLinks.target(for: URL(string: "https://salah-app.com/d/yildiz?c=K7M2QPXA")!) == .home(.organizations))
    #expect(store.pendingLink == .init(slug: "yildiz", code: "K7M2QPXA"))
    store.pendingLink = nil
    #expect(AppLinks.target(for: URL(string: "https://salah-app.com/legal")!) == nil)
  }

  @Test func locationMatchesProvinceAndDistrict() throws {
    let match = try #require(OrgLogic.location(city: "Kocaeli", district: "Gebze"))
    #expect(Locations.state(match.stateId) != nil)
    #expect(Locations.district(match.districtId)?.state_id == match.stateId)
    #expect(Locations.foldKey(Locations.district(match.districtId)?.name ?? "") == "GEBZE")
    // İlçe bilinmiyorsa ilin merkezi.
    let center = try #require(OrgLogic.location(city: "Kocaeli", district: "Yok"))
    #expect(center.stateId == match.stateId)
    #expect(OrgLogic.location(city: nil, district: "Gebze") == nil)
    #expect(OrgLogic.location(city: "Atlantis", district: nil) == nil)
  }

  @Test func decodesContractPayloads() throws {
    let json = """
      {"membership":{"org":{"id":"o1","slug":"yildiz","name":"Yıldız","logoUrl":null,"color":"navy","city":null,"district":null,"joinMode":"approval"},
      "role":"admin","status":"active","isShowcase":true,"shareLearn":false,"joinedAt":"2026-12-07T10:00:00.000Z"},
      "announcements":[{"id":"a","title":"T","body":"B","startsAt":"2026-12-07T10:00:00.000Z","endsAt":null}],
      "events":[{"id":"e","title":"Sohbet","description":null,"startsAt":"2026-12-10T18:00:00.000Z","place":null,"kind":"sohbet"}],
      "hatims":[{"id":"h","inviteCode":"K7M2QPXA","takenJuz":3,"completedJuz":1}],
      "stats":{"members":12,"todayPrayers":40,"weekPrayers":200},"pendingCount":2}
      """
    let page = try JSONDecoder().decode(OrgModels.Page.self, from: Data(json.utf8))
    #expect(page.membership.role == "admin" && page.membership.org.joinMode == "approval")
    #expect(page.events.first?.kind == "sohbet" && page.hatims.first?.takenJuz == 3)
    #expect(page.stats.members == 12 && page.pendingCount == 2)
    #expect(OrgLogic.date(page.membership.joinedAt) != nil)
    #expect(page.displayedSections.contains { $0.type == "leadership" })

    var payload = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    payload["leadershipDirectory"] = [["id": "external:1", "name": "Ufuk Kaya", "title": "custom", "titleLabel": "Danışman"]]
    payload["pageSections"] = [["id": "new", "type": "text", "heading": "Gönüllülük", "enabled": true],
                               ["id": "about", "type": "about", "body": "Örnek metin", "enabled": true]]
    let published = try JSONDecoder().decode(OrgModels.Page.self, from: JSONSerialization.data(withJSONObject: payload))
    #expect(published.displayedSections.map(\.id) == ["new", "about"])
    #expect(published.hasAbout && published.aboutText == "Örnek metin")
    #expect(published.feedSections.map(\.id) == ["new"])
    #expect(published.displayedLeaders.isEmpty)
    var directory = published
    directory.pageSections = [.init(id: "leadership", type: "leadership")]
    #expect(directory.hasAbout && directory.feedSections.isEmpty)
    #expect(directory.displayedLeaders.first?.titleLabel == "Danışman")
    payload["pageSections"] = [] as [String]
    let hidden = try JSONDecoder().decode(OrgModels.Page.self, from: JSONSerialization.data(withJSONObject: payload))
    #expect(hidden.displayedSections.isEmpty && !hidden.hasAbout)
  }

  @Test func qrImageIsGenerated() {
    #expect(OrgQR.image(OrgLogic.inviteLink(slug: "yildiz", code: "K7M2QPXA")) != nil)
  }

  @Test func wallpaperSignatureStyle() {
    #expect(WallpaperSignatureStyle.forLuminance(0) == .onDark)
    #expect(WallpaperSignatureStyle.forLuminance(0.49) == .onDark)
    #expect(WallpaperSignatureStyle.forLuminance(0.5) == .onLight)
    #expect(WallpaperSignatureStyle.forLuminance(1) == .onLight)
    #expect(WallpaperSignatureStyle.onDark.nameAlpha == 0.85)
    #expect(WallpaperSignatureStyle.onLight.nameAlpha == 0.8)
    #expect(!WallpaperSignatureStyle.onDark.hasBorder && WallpaperSignatureStyle.onLight.hasBorder)
    #expect(WallpaperSignatureStyle.luminance(red: 0, green: 0, blue: 0) == 0)
    #expect(abs(WallpaperSignatureStyle.luminance(red: 1, green: 1, blue: 1) - 1) < 0.0001)
    #expect(WallpaperSignatureStyle.forLuminance(WallpaperSignatureStyle.luminance(of: CardDesign.sade.background)) == .onDark)
    #expect(WallpaperSignatureStyle.forLuminance(WallpaperSignatureStyle.luminance(of: CardDesign.kagit.background)) == .onLight)
  }

  @Test func contactItemsOrderAndUrls() {
    let c = OrgContact(
      address: "Atatürk Cad. 5, Gebze", phone: "+905321234567", whatsapp: "+905321234567", email: "a@b.org",
      website: "https://yildiz.org", instagram: "yildiz", x: "yildiz", facebook: "yildiz", youtube: "yildiz", tiktok: "yildiz", telegram: "yildiz")
    let items = OrgContactLogic.contactItems(c)
    #expect(items.map(\.kind) == OrgContactKind.allCases)
    #expect(items[0].url.absoluteString == "https://www.google.com/maps/search/?api=1&query=Atat%C3%BCrk%20Cad.%205%2C%20Gebze")
    #expect(items[1].url.absoluteString == "tel:+905321234567")
    #expect(items[2].url.absoluteString == "https://wa.me/905321234567")
    #expect(items[3].url.absoluteString == "mailto:a@b.org")
    #expect(items[4].url.absoluteString == "https://yildiz.org")
    #expect(items[5].text == "@yildiz" && items[5].url.absoluteString == "https://instagram.com/yildiz")
    #expect(items[6].url.absoluteString == "https://x.com/yildiz")
    #expect(items[7].url.absoluteString == "https://facebook.com/yildiz")
    #expect(items[8].url.absoluteString == "https://youtube.com/@yildiz")
    #expect(items[9].url.absoluteString == "https://tiktok.com/@yildiz")
    #expect(items[10].url.absoluteString == "https://t.me/yildiz")
  }

  @Test func contactLocationDirections() throws {
    let both = OrgContactLogic.contactItems(OrgContact(address: "Gebze", location: "40.765432,29.940123"))
    #expect(both.count == 1 && both[0].kind == .address && both[0].text == "Gebze")
    #expect(both[0].url.absoluteString == "https://www.google.com/maps/search/?api=1&query=40.765432,29.940123")
    let only = OrgContactLogic.contactItems(OrgContact(location: " 40.7 , -29.9 "))
    #expect(only.count == 1 && only[0].kind == .address && only[0].text == t("orgs.contactDirections"))
    #expect(only[0].url.absoluteString == "https://www.google.com/maps/search/?api=1&query=40.7,-29.9")
    let bad = OrgContactLogic.contactItems(OrgContact(address: "Gebze", location: "95,10"))
    #expect(bad.count == 1 && bad[0].url.absoluteString.hasSuffix("query=Gebze"))
    #expect(OrgContactLogic.contactItems(OrgContact(location: "abc")).isEmpty)
    let decoded = try JSONDecoder().decode(OrgContact.self, from: Data(#"{"location":"40.1,29.2","unknown":"z"}"#.utf8))
    #expect(decoded.location == "40.1,29.2")
  }

  @Test func contactEmptyAndDecode() throws {
    #expect(OrgContactLogic.contactItems(nil).isEmpty)
    #expect(OrgContactLogic.contactItems(OrgContact(phone: "  ", email: "")).isEmpty)
    let base = #"{"id":"o1","slug":"yildiz","name":"Y","color":"navy","joinMode":"open","#
    let ok = try JSONDecoder().decode(OrgModels.Summary.self, from: Data((base + #""contact":{"phone":"+905321234567","email":5}}"#).utf8))
    #expect(ok.contact?.phone == "+905321234567" && ok.contact?.email == nil)
    let none = try JSONDecoder().decode(OrgModels.Summary.self, from: Data((base + #""x":1}"#).utf8))
    #expect(none.contact == nil)
    let bad = try JSONDecoder().decode(OrgModels.Summary.self, from: Data((base + #""contact":"oops"}"#).utf8))
    #expect(OrgContactLogic.contactItems(bad.contact).isEmpty)
  }
}
