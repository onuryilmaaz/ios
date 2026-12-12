import ActivityKit
import SwiftUI

/// Canlı Etkinlik testi (yalnız yönetici): Dinamik Ada / kilit ekranı tasarımlarını örnek verilerle yerel başlatır.
/// Ayarlar > Hakkında içinde. Push yok; `Activity.request` doğrudan çağrılır.
struct LiveActivityTestView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss

  private var isAdmin: Bool { AuthStore.shared.user?.roles?.contains("admin") == true }

  private enum Item: String, CaseIterable {
    case prayer, iftar, sahur, moment, dhikr
  }

  var body: some View {
    if isAdmin { content } else { Color.clear.onAppear { dismiss() } }
  }

  private var content: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("liveTest.title"))
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(t("liveTest.minimalNote")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          Text(t("liveTest.prayNote")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          ForEach(Item.allCases, id: \.self) { item in card(item) }
          Button {
            Haptics.impact(.medium)
            Task { await endAll() }
          } label: {
            Text(t("liveTest.endAll"))
              .font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.danger)
              .frame(maxWidth: .infinity).frame(height: 48)
              .overlay(Capsule().stroke(tokens.danger, lineWidth: 1))
          }
          .buttonStyle(PressableStyle())
          .padding(.top, 4)
        }
        .padding(16)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
  }

  private func card(_ item: Item) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(t("liveTest.items.\(item.rawValue).title")).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Text(t("liveTest.items.\(item.rawValue).desc")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        Haptics.impact(.medium)
        Task { await start(item) }
      } label: {
        Text(t("liveTest.start"))
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.onAccent)
          .padding(.horizontal, 18).frame(height: 38)
          .background(tokens.accent, in: Capsule())
      }
      .buttonStyle(PressableStyle())
    }
    .padding(14)
    .background(tokens.surface, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }

  // MARK: - İşlemler

  private func start(_ item: Item) async {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      Haptics.notify(.error)
      AppAlert.warning(t("liveTest.title"), t("liveTest.disabled"))
      return
    }
    let now = Date()
    do {
      switch item {
      case .prayer:
        try startWindow(.init(
          prayerName: "İkindi", nextPrayer: "Akşam", endTimeMs: ms(now, 70 * 60), mode: "current", startTimeMs: ms(now, -20 * 60)),
          end: now.addingTimeInterval(70 * 60))
      case .iftar:
        // İmsak ile iftar arası 13 saat: çubuk gün diliminde ilerler.
        try startWindow(.init(
          prayerName: "İftar", nextPrayer: "Sahur", endTimeMs: ms(now, 45 * 60), mode: "upcoming", startTimeMs: ms(now, 45 * 60 - 13 * 3600)),
          end: now.addingTimeInterval(45 * 60))
      case .sahur:
        try startWindow(.init(
          prayerName: "Sahur", nextPrayer: "İftar", endTimeMs: ms(now, 30 * 60), mode: "upcoming"),
          end: now.addingTimeInterval(30 * 60))
      case .moment:
        var s = SalahMomentAttributes.ContentState()
        s.phase = "pending"
        s.prayerName = "Öğle"
        s.nextPrayer = "İkindi"
        s.nextAtMs = ms(now, 3 * 3600 + 12 * 60)
        s.timeText = Self.clock(now)
        try await startMoment(SalahMomentAttributes.kindPrayer, s, stale: now.addingTimeInterval(3600))
      case .dhikr:
        let saved = DhikrShared.load() ?? DhikrShared.State()
        let s = MomentActivities.dhikrState(saved)
        try await startMoment(SalahMomentAttributes.kindDhikr, s, stale: nil)
      }
      Haptics.notify(.success)
    } catch {
      Haptics.notify(.error)
      AppAlert.error(t("liveTest.title"), t("liveTest.failed", ["error": error.localizedDescription]))
    }
  }

  private func startWindow(_ state: SitePongActivityAttributes.ContentState, end: Date) throws {
    let activity = try Activity.request(
      attributes: SitePongActivityAttributes(),
      content: ActivityContent(state: state, staleDate: end), pushType: nil)
    // Uygulamanın kendi kart eşlemesi bu test kartını üstlenip sunucu takvimine yazmasın.
    PrayerLiveActivity.registerLocal(activity.id)
  }

  private func startMoment(_ kind: String, _ state: SalahMomentAttributes.ContentState, stale: Date?) async throws {
    // Aynı türden eski test kartı kapanır; türler yan yana açık kalabilir.
    for old in Activity<SalahMomentAttributes>.activities where old.attributes.kind == kind {
      await old.end(nil, dismissalPolicy: .immediate)
    }
    _ = try Activity.request(
      attributes: SalahMomentAttributes(kind: kind),
      content: ActivityContent(state: state, staleDate: stale), pushType: nil)
  }

  private func endAll() async {
    for a in Activity<SitePongActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    for a in Activity<SalahMomentAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    Haptics.notify(.success)
  }

  // MARK: - Örnek veri

  private func ms(_ base: Date, _ offset: TimeInterval) -> Double { (base.timeIntervalSince1970 + offset) * 1000 }

  private static func clock(_ date: Date) -> String {
    let c = PrayerZone.calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
  }
}
