import Foundation
import WatchConnectivity

/// Saat tarafı WatchConnectivity: yalnız telefondan durum paketi alır.
final class WatchConnectivityClient: NSObject, WCSessionDelegate, @unchecked Sendable {
  var onState: (@MainActor (Data) -> Void)?
  private let session: WCSession? = WCSession.isSupported() ? WCSession.default : nil

  func activate() {
    guard let session else { return }
    session.delegate = self
    session.activate()
  }

  func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
    guard activationState == .activated else { return }
    // Uygulama kapalıyken gelmiş son paket.
    guard let data = session.receivedApplicationContext["state"] as? Data else { return }
    Task { @MainActor in self.onState?(data) }
  }

  func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    guard let data = applicationContext["state"] as? Data else { return }
    Task { @MainActor in self.onState?(data) }
  }
}
