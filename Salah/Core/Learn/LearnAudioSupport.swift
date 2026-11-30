import Foundation
import Network
import Observation

/// Ses indirme tercihi: Wi-Fi'de ses paketini kendiliğinden indir (varsayılan açık). Yerel ayar, senkrona girmez.
@MainActor
@Observable
final class LearnAudioPrefs {
  static let shared = LearnAudioPrefs()
  static let key = "@salah_learn_audio_auto_wifi_off_v1"

  var autoWifi: Bool {
    didSet { LocalStore.set(autoWifi ? nil : "1", for: Self.key) }
  }

  private init() { autoWifi = LocalStore.string(Self.key) == nil }
}

/// Wi-Fi algılama (`NWPathMonitor`): yol karşılanıyor, ücretli (hücresel, kişisel erişim noktası) ve kısıtlı değilse "Wi-Fi" sayılır.
@MainActor
@Observable
final class LearnNetwork {
  static let shared = LearnNetwork()

  private(set) var isWifi = false
  @ObservationIgnored private var monitor: NWPathMonitor?

  /// İzleme ilk kullanımda başlar.
  func start() {
    guard monitor == nil else { return }
    let monitor = NWPathMonitor()
    self.monitor = monitor
    monitor.pathUpdateHandler = { path in
      let wifi = path.status == .satisfied && !path.isExpensive && !path.isConstrained && !path.usesInterfaceType(.cellular)
      Task { @MainActor in LearnNetwork.shared.isWifi = wifi }
    }
    monitor.start(queue: DispatchQueue(label: "learn.network"))
  }
}

enum LearnAudioPack {
  /// Bölümün dersleri için gereken ses paketi (Okumayı öğren ve Tecvid); diğer bölümlerin sesi pakette değil.
  static func pack(for section: LearnSection) -> DiyanetPackID? { LearnDiyanetPlan.packBySection[section] }

  /// Ses paketi indirilmeden çalınamayan ders.
  @MainActor static func needsDownload(_ section: LearnSection) -> Bool {
    guard let pack = pack(for: section) else { return false }
    return !DiyanetPackStore.shared.isReady(pack)
  }

  /// Hazır paketlerin toplam boyutu ("20 MB"); hazır paket yoksa nil.
  @MainActor static var readySizeLabel: String? {
    let store = DiyanetPackStore.shared
    let bytes = DiyanetPackID.allCases.filter { store.isReady($0) }.compactMap { store.packs[$0]?.size }.reduce(0, +)
    guard bytes > 0 else { return nil }
    return "\(max(1, Int((Double(bytes) / 1_000_000).rounded()))) MB"
  }
}
