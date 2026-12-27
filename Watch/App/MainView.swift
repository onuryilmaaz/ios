import SwiftUI
import WatchKit

/// Tek ekran: gün çemberi (telefondaki Gün Çemberi widget'ıyla ortak çizim). Ortada sıradaki vakit adı,
/// kalan süre (en büyük, dakika hassasiyetinde) ve vakit saati. Çember ekranın kısa kenarına sığar.
struct MainView: View {
  let model: WatchModel
  /// Sayfa değiştir (1 tesbihat, 2 kıble).
  var onOpen: (Int) -> Void = { _ in }
  /// Bilek inikken (her zaman açık ekran): sade, soluk ve ince çember; saniye ya da animasyon yok.
  @Environment(\.isLuminanceReduced) private var luminanceReduced

  private var ambient: Bool {
    #if DEBUG
    return luminanceReduced || UserDefaults.standard.bool(forKey: "SalahWatchAOD")
    #else
    return luminanceReduced
    #endif
  }

  var body: some View {
    VStack(spacing: 2) {
      prayerScreen
      if !ambient { shortcuts }
    }
    .watchOrgWatermark(model, ambient: ambient)
  }

  /// Tesbihat ve Kıble kısayolları.
  private var shortcuts: some View {
    let theme = model.theme
    return HStack(spacing: 6) {
      shortcut("circle.dotted", WL.t("dhikrW.tesbihat"), theme: theme) { onOpen(1) }
      shortcut("location.north.fill", WL.t("watch.qibla"), theme: theme) { onOpen(2) }
    }
    .frame(height: 30)
  }

  private func shortcut(_ icon: String, _ title: String, theme: WatchTheme, action: @escaping () -> Void) -> some View {
    Button {
      WKInterfaceDevice.current().play(.click)
      action()
    } label: {
      HStack(spacing: 4) {
        Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.7)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(theme.surface, in: Capsule())
    }
    .buttonStyle(.plain)
  }

  private var prayerScreen: some View {
    TimelineView(.everyMinute) { context in
      let now = model.shifted(context.date)
      if let state = model.state {
        switch WatchLogic.health(state, now: now) {
        case .noToday: EmptyStateView(theme: model.theme, message: WL.t("watch.openPhone"))
        case .timeZoneMismatch: EmptyStateView(theme: model.theme, message: WL.t("watch.timeZone"))
        case .stale: screen(state, now: now, stale: true)
        case .ok: screen(state, now: now, stale: false)
        }
      } else {
        EmptyStateView(theme: model.theme, message: WL.t("watch.openPhone"))
      }
    }
  }

  @ViewBuilder
  private func screen(_ state: WatchState, now: Date, stale: Bool) -> some View {
    let theme = model.theme
    if let next = WatchLogic.next(state, now: now), let times = state.times(on: now),
      let ring = RingData(imsak: times.imsak, gunes: times.gunes, ogle: times.ogle, ikindi: times.ikindi, aksam: times.aksam, yatsi: times.yatsi) {
      VStack(spacing: 2) {
        GeometryReader { geo in
          let side = min(geo.size.width, geo.size.height)
          let line = side * (ambient ? 0.035 : 0.07)
          ZStack {
            RingView(ring: ring, now: now, dark: true, canvas: .black, lineWidth: line)
              .opacity(ambient ? 0.45 : 1)
            center(next: next, now: now, side: side, theme: theme)
              .frame(width: side * 0.62)
          }
          .frame(width: side, height: side)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          // Çember hep soldan sağa/saat yönünde çizilir; sağdan sola dillerde aynalanmaz.
          .environment(\.layoutDirection, .leftToRight)
        }
        if stale {
          Text(WL.t("watch.stale"))
            .font(.system(size: 11))
            .foregroundStyle(theme.gold)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
        }
      }
    } else {
      EmptyStateView(theme: theme, message: WL.t("watch.openPhone"))
    }
  }

  private func center(next: WatchLogic.Next, now: Date, side: CGFloat, theme: WatchTheme) -> some View {
    VStack(spacing: 0) {
      Text(WL.prayer(next.key))
        .font(.system(size: max(16, side * 0.085), weight: .semibold))
        .foregroundStyle(ambient ? Color.white : theme.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      // Dakika sayacı tam :00'da tikler; aşağı yuvarlama için 1 sn sonrasına bakılır (telefon: 8:16:00 -> 15 dk 59 sn).
      Text(WL.remaining(minutes: WatchLogic.remainingMinutes(until: next.at, from: now.addingTimeInterval(1))))
        .font(.system(size: max(28, side * 0.17), weight: .bold).monospacedDigit())
        .foregroundStyle(theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
      // Küçük ya da kare ekranda saat satırı gizlenir; ana iki satır küçülmez.
      if WKInterfaceDevice.current().screenBounds.width >= 184 {
        Text(WL.clock(formatHHMM(next.at)))
          .font(.system(size: max(12, side * 0.08), weight: .medium).monospacedDigit())
          .foregroundStyle(ambient ? Color.white.opacity(0.7) : theme.accent)
      }
    }
  }
}

/// Telefondan hiç veri gelmediyse, bugün için gün yoksa ya da saat dilimi uyuşmuyorsa: vakit gösterilmez.
struct EmptyStateView: View {
  let theme: WatchTheme
  let message: String

  var body: some View {
    VStack(spacing: 8) {
      Image(systemName: "iphone")
        .font(.system(size: 30))
        .foregroundStyle(theme.accent)
      Text(message)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(theme.text)
        .multilineTextAlignment(.center)
    }
    .padding()
  }
}
