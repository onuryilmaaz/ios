@preconcurrency import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

extension OrgPlateTone {
  /// Kap zemini: açık logoda koyu (slate-900 jetonu), değilse beyaz.
  var color: Color { self == .dark ? Forest.s900 : .white }
}

/// Dernek banner'ı: tona göre beyaz ya da koyu kapsül (yatay 8, dikey 4 dolgu), banner aspect fit; kapsül en çok `maxWidth` olur. Kırpma yok.
struct OrgBanner: View {
  @Environment(\.tokens) private var tokens
  let url: URL?
  var height: CGFloat = 32
  var maxWidth: CGFloat = 96
  /// nil: kap yok (görünüm ayarı `none`), görsel doğrudan çizilir.
  var tone: OrgPlateTone? = .light

  var body: some View {
    RemoteImage(url: url, fit: true) { Color.clear }
      .frame(maxWidth: maxWidth - 16, maxHeight: height - 8)
      .padding(.horizontal, 8).padding(.vertical, 4)
      .frame(height: height)
      .background(tone?.color ?? .clear, in: .capsule)
      .overlay { if tone == .light { Capsule().stroke(tokens.line, lineWidth: 1) } }
      .accessibilityLabel(t("orgs.logo"))
  }
}

/// Dernek logosu: yuvarlak kapta; koyu temada beyaz zemin. Logo yoksa adın baş harfi.
struct OrgLogo: View {
  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  var size: CGFloat = 44
  /// Koyu zümrüt kart üstünde her temada beyaz zemin.
  var onDark = false
  /// Açık logoda koyu kap (yerel kopyadan hesaplanan ton); nil ya da `light`: eski davranış.
  /// nil: kap yok (görünüm ayarı `none`), logo doğrudan çizilir.
  var tone: OrgPlateTone? = .light

  var body: some View {
    let url = org.logoUrl.flatMap { URL(string: $0) }
    RemoteImage(url: url, fit: true) {
      Text(String(org.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
        .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(tokens.accent)
    }
    // Aspect fit, kırpma yok: logo kabın %92'sine sığar.
    .frame(width: size * 0.92, height: size * 0.92)
    .frame(width: size, height: size)
    .background(tone == nil ? .clear : (tone == .dark ? Forest.s900 : (onDark || tokens.isDark ? Color.white : tokens.accentSoft)), in: .circle)
    .clipShape(.circle)
    .overlay { if tone == .light { Circle().stroke(tokens.line, lineWidth: 1) } }
    .accessibilityLabel(t("orgs.logo"))
  }
}

enum OrgFormat {
  /// Başlık görseli: banner adresi varsa banner; yoksa yerel logonun oranına göre geniş logo ya da yuvarlak logo.
  static func headerVisual(_ org: OrgModels.Summary) -> OrgHeaderVisual {
    orgHeaderVisual(hasBanner: OrgBannerShared.bannerURL(org) != nil, logoAspect: OrgLogoShared.loadMeta()?.aspect)
  }

  /// Seçili temanın görünüm ayarı (`display`; yoksa varsayılan).
  static func look(_ org: OrgModels.Summary, dark: Bool) -> OrgLook {
    resolveOrgLook(org.display, theme: dark ? .dark : .light)
  }

  /// Paylaşım kartı / duvar kağıdı imzası: `cards.<tasarım>`; tasarım yoksa ya da ayar eksikse zemin luminansına göre `dark`/`light`.
  static func cardLook(_ org: OrgModels.Summary, design: OrgCardDesign?, bgIsDark: Bool) -> OrgLook {
    resolveCardLook(org.display, design: design, bgIsDark: bgIsDark)
  }

  /// Görünüm ayarına göre başlık görseli; nil: `none`.
  static func headerVisual(_ org: OrgModels.Summary, look: OrgLook) -> OrgHeaderVisual? {
    orgHeaderVisual(look: look, hasBanner: OrgBannerShared.bannerURL(org) != nil, logoAspect: OrgLogoShared.loadMeta()?.aspect)
  }

  /// Görselin cihazda hesaplanan tonu ile görünüm ayarının `plate` seçimi; nil: kap yok.
  static func plate(_ visual: OrgHeaderVisual, look: OrgLook) -> OrgPlateTone? {
    orgPlate(look: look, tone: visual == .banner ? OrgBannerShared.tone() : OrgLogoShared.tone())
  }

  static func date(_ iso: String?, time: Bool = false) -> String {
    guard let date = OrgLogic.date(iso) else { return "" }
    let formatter = DateFormatter()
    formatter.locale = Localizer.shared.locale
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return time ? formatter.string(from: date) + " " + clockText(date) : formatter.string(from: date)
  }

  /// "İlçe, İl" (Android ile aynı sıra); tamamı büyük harfse uygulama diline göre baş harfler büyütülür.
  static func place(_ org: OrgModels.Summary) -> String {
    [org.district, org.city].compactMap { $0 }.filter { !$0.isEmpty }.map(titleCased).joined(separator: ", ")
  }

  /// Tamamı büyük harfli metni kelime başları büyük yazar (tr için I/İ kuralı dahil); karışık harfli metne dokunmaz.
  static func titleCased(_ text: String) -> String {
    let locale = Localizer.shared.locale
    guard text == text.uppercased(with: locale), text != text.lowercased(with: locale) else { return text }
    var result = ""
    var start = true
    for ch in text {
      let s = String(ch)
      result += start ? s.uppercased(with: locale) : s.lowercased(with: locale)
      start = ch == " " || ch == "-" || ch == "'" || ch == "("
    }
    return result
  }

  static func name(_ raw: String?) -> String { raw?.isEmpty == false ? raw! : "?" }

  static func initials(_ name: String) -> String {
    String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
  }
}

/// Davet bağlantısının QR görüntüsü (CoreImage).
enum OrgQR {
  static func image(_ text: String) -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
      let cg = CIContext().createCGImage(output, from: output.extent)
    else { return nil }
    return UIImage(cgImage: cg)
  }
}

/// QR görüntüsü: her temada beyaz zemin (okunabilirlik).
struct OrgQRSheet: View {
  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  let code: String

  var body: some View {
    VStack(spacing: 14) {
      Text(t("orgs.qr.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
      if let image = OrgQR.image(OrgLogic.inviteLink(slug: org.slug, code: code)) {
        Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
          .frame(width: 240, height: 240)
          .padding(14).background(Color.white, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
          .accessibilityLabel(t("orgs.qr.title"))
      }
      Text(code).font(.system(size: 22, weight: .semibold, design: .monospaced)).foregroundStyle(tokens.textPrimary).textSelection(.enabled)
      Text(t("orgs.qr.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
      Spacer(minLength: 0)
    }
    .padding(20).padding(.top, 8)
  }
}

/// Kamera izni: ilk dokunuşta sorar, reddedilmişse Ayarlar'a yönlendirir.
enum OrgCameraAccess {
  @MainActor static func request() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
    default:
      AppAlert.confirm(t("orgs.scan.title"), t("orgs.scan.denied"), confirmText: t("qibla.openSettings")) {
        if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
      }
      return false
    }
  }
}

/// Küçük QR tarayıcı (AVFoundation). `onCode` metni kabul ederse true döner; reddederse tarama kısa süre sonra sürer.
struct QRScannerView: UIViewControllerRepresentable {
  let onCode: (String) -> Bool

  func makeUIViewController(context: Context) -> QRScannerController {
    let controller = QRScannerController()
    controller.onCode = onCode
    return controller
  }

  func updateUIViewController(_ controller: QRScannerController, context: Context) {
    controller.onCode = onCode
  }
}

final class QRScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
  var onCode: ((String) -> Bool)?
  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "salah.org.qr")
  private var previewLayer: AVCaptureVideoPreviewLayer?
  private var paused = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device),
      session.canAddInput(input)
    else { return }
    session.addInput(input)
    let output = AVCaptureMetadataOutput()
    guard session.canAddOutput(output) else { return }
    session.addOutput(output)
    output.setMetadataObjectsDelegate(self, queue: .main)
    output.metadataObjectTypes = [.qr]
    let layer = AVCaptureVideoPreviewLayer(session: session)
    layer.videoGravity = .resizeAspectFill
    view.layer.addSublayer(layer)
    previewLayer = layer
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    previewLayer?.frame = view.bounds
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    let session = session
    queue.async { if !session.isRunning { session.startRunning() } }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    let session = session
    queue.async { if session.isRunning { session.stopRunning() } }
  }

  nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
    let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue
    MainActor.assumeIsolated {
      guard !paused, let text else { return }
      paused = true
      if onCode?(text) != true {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.paused = false }
      }
    }
  }
}

/// Paylaşım kartlarının alt köşesindeki dernek imzası: küçük yuvarlak beyaz zeminli logo ve dernek adı. Aktif üyelik
/// yoksa hiçbir şey çizilmez. Logo App Group'taki küçük PNG'den okunur (paylaşım anında ağ beklenmez); yoksa baş harf.
/// Görünüm ayarı kartın zeminine göre seçilir: yazı rengi açıksa zemin koyudur (`dark`), değilse `light`.
struct OrgShareSignature: View {
  var color: Color = Forest.s200
  /// Kartın tasarımı (orman/gece/kagit/sade); tasarım seçimi olmayan kartlarda nil (luminance kuralı).
  var design: OrgCardDesign?

  var body: some View {
    if !OrganizationStore.shared.logoVisible {
      EmptyView()
    } else if let membership = OrganizationStore.shared.active {
      content(membership.org)
    }
  }

  @ViewBuilder
  private func content(_ org: OrgModels.Summary) -> some View {
    let look = OrgFormat.cardLook(org, design: design, bgIsDark: WallpaperSignatureStyle.luminance(of: color) > WallpaperSignatureStyle.threshold)
    let k = look.size.signatureScale
    let visual = OrgFormat.headerVisual(org, look: look)
    if visual == nil {
      EmptyView()
    } else if visual == .banner, let banner = OrgBannerShared.display(for: org) {
      // Banner varsa yalnız banner (tona göre kapsülde, logonun eski yüksekliğinde), ad yazılmaz.
      capsule(banner, plate: OrgFormat.plate(.banner, look: look), scale: k, name: org.name)
    } else if visual == .wideLogo, let logo = OrgLogoShared.load() {
      // Geniş logo banner gibi: kapsülde, ad yazılmaz.
      capsule(logo, plate: OrgFormat.plate(.wideLogo, look: look), scale: k, name: org.name)
    } else {
      let plate = OrgFormat.plate(.logo, look: look)
      HStack(spacing: 6 * k) {
        Group {
          if let image = OrgLogoShared.load() {
            Image(uiImage: image).resizable().scaledToFit().padding(plate == nil ? 0 : 2 * k)
          } else {
            Text(String(org.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
              .font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(Accent.s800)
          }
        }
        .frame(width: 20 * k, height: 20 * k)
        .background(plate?.color ?? .clear, in: .circle)
        .clipShape(.circle)
        Text(org.name).font(.system(size: 11 * k)).foregroundStyle(color).lineLimit(1)
      }
      // Kart üstündeki SALAH başlığı gibi yön sabit: imza sağ altta.
      .environment(\.layoutDirection, .leftToRight)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .padding(.top, 14)
      .accessibilityElement(children: .combine)
    }
  }

  private func capsule(_ image: UIImage, plate: OrgPlateTone?, scale k: CGFloat, name: String) -> some View {
    Image(uiImage: image).resizable().scaledToFit()
      .frame(height: (20 - 6) * k).padding(.horizontal, 6 * k).padding(.vertical, 3 * k)
      .background(plate?.color ?? .clear, in: .capsule)
      .environment(\.layoutDirection, .leftToRight)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .padding(.top, 14)
      .accessibilityLabel(name)
  }
}

/// Duvar kağıdındaki dernek imzasının zemine göre stili (Android `WallpaperSignatureStyle` ile aynı kural).
/// Göreli luminans 0.5'in altı koyu zemin: beyaz ad (%85), kenarsız beyaz logo kabı. Üstü açık zemin: koyu ad (slate-900, %80),
/// ince slate-300 kenarlı beyaz logo kabı.
enum WallpaperSignatureStyle {
  case onDark, onLight

  static let threshold = 0.5
  /// Logo çapı, imzanın kısayol alanı (alt %12) üstündeki boşluğu ve içerik için ayrılan yükseklik (390 genişlikli birim).
  static let logo: CGFloat = 30
  static let gap: CGFloat = 8
  static let reserve: CGFloat = 62

  static func forLuminance(_ luminance: Double) -> WallpaperSignatureStyle { luminance < threshold ? .onDark : .onLight }

  /// WCAG göreli luminans (sRGB doğrusallaştırılmış).
  static func luminance(red: Double, green: Double, blue: Double) -> Double {
    func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
  }

  static func luminance(of color: Color) -> Double {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    return luminance(red: r, green: g, blue: b)
  }

  var nameAlpha: Double { self == .onDark ? 0.85 : 0.8 }
  var hasBorder: Bool { self == .onLight }
}

/// Duvar kağıdının alt ortası: yuvarlak logo ve altında dernek adı. Aktif üyelik yoksa hiçbir şey çizilmez; logo yoksa baş harf.
/// Görünüm ayarı zemine göre seçilir (koyu zemin = `dark`, açık zemin = `light`).
struct WallpaperOrgSignature: View {
  let style: WallpaperSignatureStyle
  let scale: CGFloat
  var design: OrgCardDesign?

  var body: some View {
    if !OrganizationStore.shared.logoVisible {
      EmptyView()
    } else if let membership = OrganizationStore.shared.active {
      content(membership.org)
    }
  }

  @ViewBuilder
  private func content(_ org: OrgModels.Summary) -> some View {
    let look = OrgFormat.cardLook(org, design: design, bgIsDark: style == .onDark)
    let scale = scale * look.size.signatureScale
    let visual = OrgFormat.headerVisual(org, look: look)
    if visual == nil {
      EmptyView()
    } else if visual == .banner, let banner = OrgBannerShared.display(for: org) {
      capsule(banner, plate: OrgFormat.plate(.banner, look: look), scale: scale, name: org.name)
    } else if visual == .wideLogo, let logo = OrgLogoShared.load() {
      capsule(logo, plate: OrgFormat.plate(.wideLogo, look: look), scale: scale, name: org.name)
    } else {
      let name = org.name
      let plate = OrgFormat.plate(.logo, look: look)
      let ink = style == .onDark ? Color.white : Forest.s900
      VStack(spacing: 4 * scale) {
        Group {
          if let image = OrgLogoShared.load() {
            Image(uiImage: image).resizable().scaledToFit().padding(plate == nil ? 0 : WallpaperSignatureStyle.logo * 0.12 * scale)
          } else {
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
              .font(.system(size: WallpaperSignatureStyle.logo * 0.36 * scale, weight: .semibold)).foregroundStyle(Accent.s700)
          }
        }
        .frame(width: WallpaperSignatureStyle.logo * scale, height: WallpaperSignatureStyle.logo * scale)
        .background(plate?.color ?? .clear, in: .circle)
        .clipShape(.circle)
        .overlay { if style.hasBorder && plate == .light { Circle().stroke(Forest.s300, lineWidth: 0.75 * scale) } }
        Text(name).font(.system(size: 11 * scale, weight: .medium)).foregroundStyle(ink.opacity(style.nameAlpha)).lineLimit(1)
      }
      .environment(\.layoutDirection, .leftToRight)
    }
  }

  private func capsule(_ image: UIImage, plate: OrgPlateTone?, scale: CGFloat, name: String) -> some View {
    let h = WallpaperSignatureStyle.logo * scale
    return Image(uiImage: image).resizable().scaledToFit()
      .frame(maxWidth: 180 * scale, maxHeight: h - 8 * scale)
      .padding(.horizontal, 8 * scale).padding(.vertical, 4 * scale)
      .background(plate?.color ?? .clear, in: .capsule)
      .overlay { if style.hasBorder && plate == .light { Capsule().stroke(Forest.s300, lineWidth: 0.75 * scale) } }
      .environment(\.layoutDirection, .leftToRight)
      .accessibilityLabel(name)
  }
}

/// Hızlı iletişim satırı: yatay kaydırılan yuvarlak düğmeler (yol tarifi, ara, WhatsApp, e-posta, web, sosyal) ve altında adres.
/// Dokununca açar, uzun basınca metni kopyalar. Hiç bilgi yoksa görünmez.
struct OrgContactBar: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  let contact: OrgContact?

  var body: some View {
    let items = OrgContactLogic.contactItems(contact)
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: 14) {
            ForEach(items) { item in button(item) }
          }
          .padding(.horizontal, 4)
        }
        .scrollIndicators(.hidden)
        if let address = items.first(where: { $0.kind == .address }) {
          Text(address.text).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .contentShape(.rect)
            .onTapGesture { open(address) }
            .onLongPressGesture { copy(address) }
            .accessibilityAddTraits(.isButton)
        }
      }
    }
  }

  private func label(_ item: OrgContactItem) -> String {
    switch item.kind {
    case .address: t("orgs.contactDirections")
    case .phone: t("orgs.contactCall")
    default: t(item.kind.titleKey)
    }
  }

  private func button(_ item: OrgContactItem) -> some View {
    VStack(spacing: 6) {
      Ionicon(item.kind.icon, size: 22, color: tokens.accent)
        .frame(width: 48, height: 48).background(tokens.accentSoft, in: .circle)
      Text(label(item)).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).lineLimit(1)
    }
    .frame(minWidth: 56)
    .contentShape(.rect)
    .onTapGesture { open(item) }
    .onLongPressGesture { copy(item) }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(label(item))
    .accessibilityAddTraits(.isButton)
  }

  private func open(_ item: OrgContactItem) {
    Haptics.impact(.light)
    openURL(item.url)
  }

  private func copy(_ item: OrgContactItem) {
    Haptics.notify(.success)
    UIPasteboard.general.string = item.text
    Toast.success(t("orgs.contactCopied"))
  }
}

/// Dernek sayfasındaki "İletişim" kartı: üstte adres bloğu ve "Yol tarifi" / "Ara" kapsül düğmeleri, altında telefon, WhatsApp, e-posta, web satırları
/// ve sosyal ağların yuvarlak simge düğmeleri. Dokununca açar, uzun basınca metni kopyalar. Hiç bilgi yoksa görünmez.
struct OrgContactCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  let contact: OrgContact?

  var body: some View {
    let items = OrgContactLogic.contactItems(contact)
    if !items.isEmpty {
      let address = items.first { $0.kind == .address }
      let phone = items.first { $0.kind == .phone }
      let rows = items.filter { [.phone, .whatsapp, .email, .website].contains($0.kind) }
      let socials = items.filter { $0.kind.isSocial }
      Card {
        HStack(spacing: 8) {
          Ionicon("call-outline", size: 18, color: tokens.accent)
          Text(t("orgs.contactTitle")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        }
        .padding(.bottom, 12)
        if let address {
          addressBlock(address, phone: phone)
          if !rows.isEmpty || !socials.isEmpty { Divider().overlay(tokens.line).padding(.vertical, 12) }
        }
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Divider().overlay(tokens.line).padding(.vertical, 6) }
          row(item)
        }
        if !socials.isEmpty {
          if !rows.isEmpty { Divider().overlay(tokens.line).padding(.vertical, 12) }
          FlowLayout(spacing: 10) {
            ForEach(socials) { item in socialButton(item) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
  }

  private func iconBox(_ name: String) -> some View {
    Ionicon(name, size: 18, color: tokens.accent)
      .frame(width: 34, height: 34).background(tokens.accentSoft, in: .circle)
  }

  private func addressBlock(_ item: OrgContactItem, phone: OrgContactItem?) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        iconBox(item.kind.icon)
        VStack(alignment: .leading, spacing: 3) {
          Text(t(item.kind.titleKey)).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
          Text(item.text).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .contentShape(.rect)
      .onTapGesture { open(item) }
      .onLongPressGesture { copy(item) }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      HStack(spacing: 10) {
        capsule("navigate-outline", t("orgs.contactDirections")) { open(item) }
        if let phone { capsule("call-outline", t("orgs.contactCall")) { open(phone) } }
      }
    }
  }

  private func capsule(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Ionicon(icon, size: 16, color: tokens.accent)
        Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accent).lineLimit(1)
      }
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(tokens.accentSoft, in: .capsule)
    }
    .buttonStyle(PressableStyle())
  }

  private func row(_ item: OrgContactItem) -> some View {
    HStack(spacing: 12) {
      iconBox(item.kind.icon)
      VStack(alignment: .leading, spacing: 2) {
        Text(t(item.kind.titleKey)).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
        Text(item.text).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Ionicon(item.kind == .whatsapp || item.kind == .website ? "open-outline" : dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
    }
    .frame(minHeight: 44)
    .contentShape(.rect)
    .onTapGesture { open(item) }
    .onLongPressGesture { copy(item) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
  }

  private func socialButton(_ item: OrgContactItem) -> some View {
    Button { open(item) } label: {
      Ionicon(item.kind.icon, size: 20, color: tokens.accent)
        .frame(width: 44, height: 44).background(tokens.accentSoft, in: .circle)
        .contentShape(.circle)
    }
    .buttonStyle(PressableStyle())
    .onLongPressGesture { copy(item) }
    .accessibilityLabel(t(item.kind.titleKey))
  }

  private func open(_ item: OrgContactItem) {
    Haptics.impact(.light)
    openURL(item.url)
  }

  private func copy(_ item: OrgContactItem) {
    Haptics.notify(.success)
    UIPasteboard.general.string = item.text
    Toast.success(t("orgs.contactCopied"))
  }
}
