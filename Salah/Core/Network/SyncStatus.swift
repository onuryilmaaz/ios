import Foundation

/// Eşitlemenin tek giriş noktası: çevrimdışı kuyruk ve misafir kayıtlarının aktarımı.
@Observable
final class SyncStatus {
  static let shared = SyncStatus()

  private(set) var isSyncing = false
  @ObservationIgnored private var task: Task<Void, Never>?

  private init() {}

  var pending: Int {
    OfflineQueue.shared.pendingCount + (AuthStore.shared.user.map { GuestJournal.shared.pending($0.id).count } ?? 0)
  }

  var lastSyncedAt: Date? { OfflineQueue.shared.lastSyncedAt }

  func syncNow() async {
    if let task { return await task.value }
    let next = Task { await run() }
    task = next
    await next.value
    task = nil
  }

  /// Çıkıştan önce: en çok `limit` kadar beklenir, gönderim arkada sürebilir.
  func syncNow(waitingAtMost limit: Duration) async {
    var finished = false
    Task {
      await syncNow()
      finished = true
    }
    let deadline = ContinuousClock.now + limit
    while !finished, ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(100))
    }
  }

  private func run() async {
    guard !DebugLaunch.isIsolated, let id = AuthStore.shared.user?.id else { return }
    isSyncing = true
    defer { isSyncing = false }
    await OfflineQueue.shared.flush()
    // Başka bir yerden başlamış gönderim varsa bitmesi beklenir, kalan varsa bir kez daha gönderilir.
    let waited = OfflineQueue.shared.isFlushing
    while OfflineQueue.shared.isFlushing { try? await Task.sleep(for: .milliseconds(100)) }
    guard AuthStore.shared.user?.id == id else { return }
    if waited, OfflineQueue.shared.pendingCount > 0 {
      await OfflineQueue.shared.flush()
      guard AuthStore.shared.user?.id == id else { return }
    }
    await GuestJournal.shared.sync(id)
    if AuthStore.shared.user?.id == id, pending == 0 { await GamificationStore.shared.fetchStats(force: true) }
  }
}
