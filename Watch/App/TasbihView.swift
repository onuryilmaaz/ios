import SwiftUI
import WatchKit

/// Zikirmatik: büyük sayı ortada, ekrana dokunma ve Digital Crown +1; 33'te hafif, 99'da güçlü titreşim.
@MainActor
@Observable
final class TasbihStore {
  private static let key = "salah_watch_tasbih"
  private(set) var counter: TasbihCounter

  init() {
    var c = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(TasbihCounter.self, from: $0) } ?? TasbihCounter()
    #if DEBUG
    if UserDefaults.standard.object(forKey: "SalahWatchTasbih") != nil {
      let n = UserDefaults.standard.integer(forKey: "SalahWatchTasbih")
      c = TasbihCounter(count: n > 99 ? (n - 1) % 99 + 1 : n, laps: n > 99 ? (n - 1) / 99 : 0, total: 231, day: WatchState.dateKey(Date()))
    }
    #endif
    counter = c
  }

  func tap(now: Date = Date()) {
    let event = counter.tap(dayKey: WatchState.dateKey(now))
    switch event {
    case .none: break
    case .light: WKInterfaceDevice.current().play(.click)
    case .strong: WKInterfaceDevice.current().play(.success)
    }
    save()
  }

  func reset() {
    counter.reset()
    save()
  }

  private func save() {
    #if DEBUG
    if UserDefaults.standard.object(forKey: "SalahWatchTasbih") != nil { return }
    #endif
    if let data = try? JSONEncoder().encode(counter) { UserDefaults.standard.set(data, forKey: Self.key) }
  }
}

struct TasbihView: View {
  let store: TasbihStore
  let theme: WatchTheme
  @State private var crown = 0.0
  @State private var asking = false

  var body: some View {
    let c = store.counter
    // Wear OS ile aynı düzen: başlık, sayı, tur, bugünün toplamı, Sıfırla.
    VStack(spacing: 2) {
      Text(WL.t("control.dhikrName"))
        .font(.system(size: 13))
        .foregroundStyle(theme.tertiary)
        .lineLimit(1)
      Text("\(c.count)")
        .font(.system(size: 64, weight: .bold).monospacedDigit())
        .foregroundStyle(theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
      Text(WL.t("watch.lap", String(c.round)))
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(theme.gold)
      Text(WL.t("watch.todayTotal", String(c.todayTotal(WatchState.dateKey(Date())))))
        .font(.system(size: 13).monospacedDigit())
        .foregroundStyle(theme.accent)
      Button { asking = true } label: {
        Text(WL.t("watch.reset"))
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(theme.text)
          .padding(.horizontal, 16)
          .padding(.vertical, 7)
          .background(theme.surface, in: .capsule)
      }
      .buttonStyle(.plain)
      .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
    .onTapGesture { store.tap() }
    .focusable()
    .digitalCrownRotation($crown, from: 0, through: 100_000, by: 1, sensitivity: .medium, isContinuous: true, isHapticFeedbackEnabled: false)
    .onChange(of: crown) { old, new in
      let steps = Int(new.rounded(.down)) - Int(old.rounded(.down))
      if steps > 0 { for _ in 0..<min(steps, 5) { store.tap() } }
    }
    .confirmationDialog(WL.t("watch.resetConfirm"), isPresented: $asking, titleVisibility: .visible) {
      Button(WL.t("watch.reset"), role: .destructive) { store.reset() }
      Button(WL.t("watch.cancel"), role: .cancel) {}
    }
    .onAppear {
      #if DEBUG
      if UserDefaults.standard.bool(forKey: "SalahWatchAutoTap") { store.tap() }
      #endif
    }
  }
}

struct SettingsView: View {
  let model: WatchModel
  let theme: WatchTheme

  var body: some View {
    VStack(spacing: 8) {
      Toggle(WL.t("watch.vibrate"), isOn: Binding(get: { model.vibrate }, set: { model.setVibrate($0) }))
        .font(.system(size: 15, weight: .semibold))
        .tint(theme.accentStrong)
    }
    .padding(.horizontal, 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
