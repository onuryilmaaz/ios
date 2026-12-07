import Foundation
import Observation
import WatchKit

/// Saatteki tesbihat: telefondaki `DhikrShared.steps` akışıyla aynı (33-33-33 ve kapanış).
/// Sayımlar kalıcıdır; telefona artış olarak (`transferUserInfo`) gider, telefondan gelen durum son yazan kuralıyla birleşir.
@MainActor
@Observable
final class WatchTasbihModel {
  private(set) var local: WatchDhikrLocal
  /// Paketi telefona yollar; oturum etkin değilse false (sayım kuyrukta kalır).
  @ObservationIgnored var send: ((Data) -> Bool)?
  @ObservationIgnored private var flushTask: Task<Void, Never>?

  init() {
    local = WatchStore.loadDhikr() ?? WatchDhikrLocal()
  }

  var current: (id: String, count: Int, target: Int) { local.current }
  var progress: TasbihProgress { local.progress }
  /// Bugünkü toplam (telefondan bilinen + onaylanmamış sayımlar).
  func today(now: Date = Date()) -> Int { local.today(day: DhikrShared.dayString(now)) }

  @discardableResult
  func tap() -> DhikrShared.Event {
    let event = local.tap()
    changed()
    return event
  }

  func undo() {
    if local.undo() { changed() }
  }

  func reset() {
    local.reset()
    changed()
  }

  func receive(_ data: Data) {
    guard let snapshot = WatchDhikrSync.decode(WatchDhikrSnapshot.self, data) else { return }
    local.receive(snapshot)
    WatchStore.saveDhikr(local)
  }

  /// Bekleyen sayımları telefona gönderir (öne/arkaya geçerken ve oturum etkinleşince hemen).
  func flush() {
    flushTask?.cancel()
    flushTask = nil
    let batch = local.takeToSend()
    guard !batch.isEmpty else { return }
    var failed: [WatchDhikrDelta] = []
    for delta in batch {
      guard let data = WatchDhikrSync.encode(delta), send?(data) == true else { failed.append(delta); continue }
    }
    if !failed.isEmpty { local.requeue(failed) }
    WatchStore.saveDhikr(local)
  }

  private func changed() {
    WatchStore.saveDhikr(local)
    flushTask?.cancel()
    // Art arda dokunuşlar tek pakete iner.
    flushTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      self?.flush()
    }
  }

  #if DEBUG
  /// `-SalahWatchTasbih 32`: ilk adımda başlangıç sayısı; `-SalahWatchAutoTap YES`: açılışta bir dokunuş.
  func applyDebugLaunch() {
    let ud = UserDefaults.standard
    if let n = ud.object(forKey: "SalahWatchTasbih") as? Int {
      local.progress = TasbihProgress(step: 0, count: n, done: false, stamp: DhikrShared.stampNow())
    }
    if ud.bool(forKey: "SalahWatchAutoTap") { local.tap() }
  }
  #endif
}
