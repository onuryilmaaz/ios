import Foundation
import WatchConnectivity

/// Saat tarafı WatchConnectivity: telefondan durum paketi ve tesbihat durumu alır; tesbihat sayımını telefona yollar.
final class WatchConnectivityClient: NSObject, WCSessionDelegate, @unchecked Sendable {
  var onState: (@MainActor (Data) -> Void)?
  var onDhikr: (@MainActor (Data) -> Void)?
  /// Dernek filigranı: her tam pakette gelir; nil ise silinir.
  var onWatermark: (@MainActor (Data?, Double?, String?) -> Void)?
  /// Oturum etkinleşti (bekleyen sayımlar gönderilebilir).
  var onActivated: (@MainActor () -> Void)?
  private let session: WCSession? = WCSession.isSupported() ? WCSession.default : nil

  func activate() {
    guard let session else { return }
    session.delegate = self
    session.activate()
  }

  /// Tesbihat artışını sıraya koyar; telefon ulaşılamazsa oturum bağlanınca iletilir. Oturum etkin değilse false.
  func sendDhikr(_ data: Data) -> Bool {
    guard let session, session.activationState == .activated else { return false }
    session.transferUserInfo(["dhikr": data])
    return true
  }

  func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
    guard activationState == .activated else { return }
    // Uygulama kapalıyken gelmiş son paketler.
    deliver(session.receivedApplicationContext)
    Task { @MainActor in self.onActivated?() }
  }

  func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    deliver(applicationContext)
  }

  private func deliver(_ context: [String: Any]) {
    if let data = context["state"] as? Data { Task { @MainActor in self.onState?(data) } }
    if let data = context["dhikr"] as? Data { Task { @MainActor in self.onDhikr?(data) } }
    // Telefon her seferinde tam paket yollar: "watermark" yoksa filigran kapalıdır.
    if context["state"] != nil {
      let png = context["watermark"] as? Data
      let opacity = context["watermarkOpacity"] as? Double
      let size = context["watermarkSize"] as? String
      Task { @MainActor in self.onWatermark?(png, opacity, size) }
    }
  }
}
