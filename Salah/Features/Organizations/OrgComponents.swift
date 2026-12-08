@preconcurrency import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Dernek logosu: yuvarlak kapta; koyu temada beyaz zemin. Logo yoksa adın baş harfi.
struct OrgLogo: View {
  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  var size: CGFloat = 44
  /// Koyu zümrüt kart üstünde her temada beyaz zemin.
  var onDark = false

  var body: some View {
    let url = org.logoUrl.flatMap { URL(string: $0) }
    RemoteImage(url: url) {
      Text(String(org.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
        .font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(tokens.accent)
    }
    .frame(width: size, height: size)
    .background(onDark || tokens.isDark ? Color.white : tokens.accentSoft, in: .circle)
    .clipShape(.circle)
    .overlay(Circle().stroke(tokens.line, lineWidth: 1))
    .accessibilityLabel(t("orgs.logo"))
  }
}

enum OrgFormat {
  static func date(_ iso: String?, time: Bool = false) -> String {
    guard let date = OrgLogic.date(iso) else { return "" }
    let formatter = DateFormatter()
    formatter.locale = Localizer.shared.locale
    formatter.dateStyle = .medium
    formatter.timeStyle = time ? .short : .none
    return formatter.string(from: date)
  }

  static func place(_ org: OrgModels.Summary) -> String {
    [org.city, org.district].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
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
