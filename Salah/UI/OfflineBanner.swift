import SwiftUI

/// İnternet yokken ekranın altında, sekme çubuğunun üstünde küçük "çevrimdışı" hapı. Kökte bir kez çizilir; dokunuşu engellemez.
/// Android: ui/OfflineBanner.kt
struct OfflineBanner: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let online = NetworkMonitor.shared.isOnline
    ZStack {
      if !online {
        HStack(spacing: 7) {
          Ionicon("cloud-offline-outline", size: 14, color: Amber.s400)
          Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5.25)
        .background(tokens.isDark ? Forest.s800.opacity(0.95) : Forest.s900.opacity(0.9), in: .capsule)
        .accessibilityElement(children: .combine)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
      }
    }
    .padding(.bottom, 64)
    .animation(.easeInOut(duration: 0.25), value: online)
    .allowsHitTesting(false)
    .onChange(of: online, initial: true) { _, now in
      if !now { AccessibilityNotification.Announcement(text).post() }
    }
  }

  private var text: String {
    let pending = SyncStatus.shared.pending
    return t("offline.title") + (pending > 0 ? t("offline.pending", ["count": pending]) : "")
  }
}
