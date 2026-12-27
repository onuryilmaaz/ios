import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - State Helpers

private typealias LAState = SitePongActivityAttributes.ContentState

/// Vakit ilerleme yüzdesi (0 = yeni girdi, 1 = çıktı). Vaktin gerçek giriş/çıkış
/// anına göre hesaplanır; giriş bilinmiyorsa (sıradaki vakte sayılırken) nil.
private func prayerProgress(_ state: LAState) -> Double? {
  guard state.startTimeMs > 0, state.endTimeMs > state.startTimeMs else { return nil }
  let now = Date().timeIntervalSince1970 * 1000
  return min(1.0, max(0, (now - state.startTimeMs) / (state.endTimeMs - state.startTimeMs)))
}

/// Sayaç bittiğinde hangi vaktin GİRDİĞİ: sıradaki vakte sayıyorsak o vakit,
/// o anki vaktin çıkışına sayıyorsak ondan sonraki vakit. Sabah'tan sonra gelen
/// Güneş bir namaz vakti değildir → nil (görünüm "Vakit çıktı" der).
private func enteredPrayer(_ state: LAState) -> String? {
  if state.mode == "upcoming" { return state.prayerName }
  guard !state.nextPrayer.isEmpty, prayerKeyFromName(state.nextPrayer) != "gunes" else { return nil }
  return state.nextPrayer
}

/// State stale mı yoksa bitmiş mi? Bu durumda timer rendering güvenli değil.
private func isExpired(endTimeMs: Double) -> Bool {
  endTimeMs <= 0 || Date(timeIntervalSince1970: endTimeMs / 1000) <= Date()
}

private func hhmm(_ ms: Double) -> String {
  let c = PrayerZone.calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: ms / 1000))
  return WL.clock(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))
}

/// Görünümün ihtiyaç duyduğu her şey tek yerde (kilit ekranı ve ada aynı modeli kullanır).
private struct LAModel {
  let state: LAState
  let expired: Bool

  init(_ original: LAState, isStale: Bool) {
    let over = isStale || isExpired(endTimeMs: original.endTimeMs)
    // Vakit bitti ama push gelmediyse: kart kendi taşıdığı sonraki pencereyi kendi sayacıyla gösterir.
    if over, let name = original.followName, let next = original.followNext, let mode = original.followMode,
       let endMs = original.followEndMs, endMs > Date().timeIntervalSince1970 * 1000 {
      var nextState = LAState(prayerName: name, nextPrayer: next, endTimeMs: endMs, mode: mode, startTimeMs: original.followStartMs ?? 0)
      nextState.compactCountdown = original.compactCountdown
      state = nextState
      expired = false
    } else {
      state = original
      expired = over
    }
  }

  /// Sayaç bittiyse yeni vakit girmiştir — görünüm onu anlatır
  /// ("Öğle vakti çıktı" değil "İkindi vakti girdi").
  var enteredName: String? { expired ? enteredPrayer(state) : nil }
  var entered: Bool { enteredName != nil }
  var isUpcoming: Bool { state.mode == "upcoming" && !expired }
  var name: String { enteredName ?? state.prayerName }
  var key: String { prayerKeyFromName(name) }
  /// Ramazan sayacı: iftara Mihrap Bordosu, sahura Gece Laciverti. Ada'nın zemini sistem gereği siyah
  /// kaldığı için orada ikisini vurgu rengi ayırır.
  var isIftar: Bool { state.prayerName == "İftar" }
  var isSahur: Bool { state.prayerName == "Sahur" }
  /// Ramazan paleti (iftar bordo, sahur lacivert); yoksa uygulama rengi.
  var palette: WidgetAppColor { isIftar ? .burgundy : isSahur ? .navy : WidgetAppColor.palette }
  var ramadanAccent: Color? { isIftar || isSahur ? palette.accent(2) : nil }
  /// Kilit ekranı/afiş zemini: uygulama renginin (Ramazan'da iftar/sahur paletinin) koyu tonu. Ada zemini sistem gereği siyah.
  var background: Color { palette.accent(9) }
  /// Rozet dolgusu (accent-8) ve açık vurgu (sayaç saniyesi, çubuk: accent-2).
  var badgeFill: Color { palette.accent(8) }
  var soft: Color { palette.accent(2) }
  var tint: Color { prayerAccent(key, .dark) }
  var icon: String {
    if expired && !entered { return "checkmark" }
    if isIftar { return "moon.fill" }
    if isSahur { return "moon.stars.fill" }
    return prayerIcon(key)
  }
  var endDate: Date { Date(timeIntervalSince1970: state.endTimeMs / 1000) }
  var endTime: String { hhmm(state.endTimeMs) }
  /// Dar ada köşesi: işaretsiz ("5:12").
  var compactEndTime: String {
    let c = PrayerZone.calendar.dateComponents([.hour, .minute], from: endDate)
    return WL.clock(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0), marker: false)
  }

  /// İftar çubuğunun başı (imsak): kartta verilmişse o, yoksa bugünün imsak saati, o da yoksa 13 saat önce.
  var imsakMs: Double {
    if state.startTimeMs > 0, state.startTimeMs < state.endTimeMs { return state.startTimeMs }
    if let t = WidgetData.load()?.imsak {
      let p = t.split(separator: ":").compactMap { Int($0) }
      if p.count >= 2, var d = PrayerZone.calendar.date(bySettingHour: p[0], minute: p[1], second: 0, of: endDate) {
        if d >= endDate { d = d.addingTimeInterval(-86400) }
        return d.timeIntervalSince1970 * 1000
      }
    }
    return state.endTimeMs - 13 * 3600_000
  }
  var imsakText: String { hhmm(imsakMs) }
  /// Sahurda halka son 2 saatte imsaka doğru dolar.
  var sahurStart: Date { Date(timeIntervalSince1970: max(state.startTimeMs, state.endTimeMs - 7200_000) / 1000) }
  /// İftar çubuğu için imsaktan geçen oran (0...1); canlı çubuk kurulamazsa statik yedek.
  var dayFraction: Double {
    let now = Date().timeIntervalSince1970 * 1000
    return min(1, max(0, (now - imsakMs) / max(1, state.endTimeMs - imsakMs)))
  }
  var imsakDate: Date { Date(timeIntervalSince1970: imsakMs / 1000) }
  /// Bugünkü güneş vakti (WidgetData'da varsa), "hh:mm".
  var sunriseText: String? {
    guard let g = WidgetData.load()?.gunes, g.split(separator: ":").count >= 2 else { return nil }
    return g
  }
  /// Sahur kartının alt satırı: "Sahur bitişi 05:12 · Güneş 06:41" (güneş yoksa yalnız sahur bitişi).
  var sahurLine: String {
    if let g = sunriseText { return WL.t("moment.sahurSun", endTime, WL.clock(g)) }
    return WL.t("moment.sahurEnd", endTime)
  }
  var progress: Double? { entered ? 1 : prayerProgress(state) }

  /// Sayacın üstündeki tek cümle (uygulama ve widget'larla aynı):
  /// "İkindi vaktinin çıkmasına" / "Öğle vaktine".
  var displayName: String { WL.prayer(name) }
  var headline: String {
    isUpcoming ? WL.t("window.until", displayName) : WL.t("window.untilEnd", displayName)
  }
  var expiredTitle: String { entered ? WL.t("window.entered") : WL.t("window.over") }

  /// Sağ üst bilgi: o anki vakitte "İkindi 16:17" (çıkış = sıradakinin girişi),
  /// sıradaki vakte sayarken "Giriş 16:17".
  var trailingLabel: String { isUpcoming ? WL.t("window.startsLabel") : WL.prayer(state.nextPrayer) }
}

// MARK: - Pieces

/// Rozet: yuvarlak dolgu üzerinde altın simge (Ramazan'da ay).
private struct MomentBadge: View {
  let model: LAModel
  var size: CGFloat = 44

  var body: some View {
    ZStack {
      Circle().fill(model.badgeFill)
      iconImage(model.icon)
        .font(.system(size: size * 0.46, weight: .semibold))
        .foregroundColor(Color.gold(.dark))
    }
    .frame(width: size, height: size)
  }
}

/// Vaktin içindeyken canlı ilerleme çubuğu (sistem kendi yürütür; ayrı güncelleme gerekmez).
private struct LiveBar: View {
  let model: LAModel

  var body: some View {
    if !model.expired, model.state.startTimeMs > 0, model.state.endTimeMs > model.state.startTimeMs {
      ProgressView(
        timerInterval: Date(timeIntervalSince1970: model.state.startTimeMs / 1000)...model.endDate,
        countsDown: false
      ) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.linear)
      .tint(model.soft)
    }
  }
}

/// Bitiş saati bilgisi (sağ üst).
private struct TrailingTime: View {
  let model: LAModel
  let labelSize: CGFloat
  let timeSize: CGFloat

  var body: some View {
    if !model.expired, !model.isSahur {
      VStack(alignment: .trailing, spacing: 1) {
        Text(model.trailingLabel)
          .font(.system(size: labelSize, weight: .medium))
          .foregroundColor(.white.opacity(0.65))
          .lineLimit(1)
        Text(model.endTime)
          .font(.system(size: timeSize, weight: .semibold))
          .monospacedDigit()
          .foregroundColor(.white)
          .lineLimit(1)
      }
    }
  }
}

private struct Ring: View {
  let progress: Double
  let tint: Color
  var lineWidth: CGFloat = 2.5

  var body: some View {
    ZStack {
      Circle().stroke(Color.white.opacity(0.15), lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: max(0.02, CGFloat(progress)))
        .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
  }
}

/// Sistemin yürüttüğü canlı halka (süre aralığı üzerinde dolar); aralık yoksa o anki orandan statik halka.
private struct LiveRing<Center: View>: View {
  let from: Date?
  let to: Date
  let fallback: Double
  let tint: Color
  var lineWidth: CGFloat = 2.5
  @ViewBuilder let center: () -> Center

  var body: some View {
    if let from, from < to, to > Date() {
      ProgressView(timerInterval: from...to, countsDown: false) {
        EmptyView()
      } currentValueLabel: {
        center()
      }
      .progressViewStyle(.circular)
      .tint(tint)
    } else {
      ZStack {
        Ring(progress: fallback, tint: tint, lineWidth: lineWidth)
        center()
      }
    }
  }
}

/// Kompakt ada sağ tarafı: 1 saatten uzun beklerken ezan saati (08:09; vakit halkadaki simgeden anlaşılır),
/// son saatte canlı sayaç (45:12). Geçiş anında kartı sunucu push'u yeniler (`PrayerLiveActivity.hourMark`).
private struct CompactTrailing: View {
  let model: LAModel

  var body: some View {
    let now = Date()
    let end = max(now, model.endDate)
    Group {
      if end.timeIntervalSince(now) > 3600 && model.state.compactCountdown != true {
        Text(model.compactEndTime)
      } else {
        Text(timerInterval: now...end, countsDown: true, showsHours: end.timeIntervalSince(now) > 3600)
          .multilineTextAlignment(.trailing)
      }
    }
    .font(.system(size: 11, weight: .semibold))
    .monospacedDigit()
    .foregroundColor(model.soft)
    .lineLimit(1)
    .minimumScaleFactor(0.8)
    // Keep room for five characters without letting the system timer fill the whole island.
    .frame(width: 42, alignment: .trailing)
  }
}

@available(iOS 27.0, *)
private struct WidthAwarePrayerTimer: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limited
  let model: LAModel

  var body: some View {
    if !limited {
      CompactTrailing(model: model)
    }
  }
}

private struct Countdown: View {
  let model: LAModel
  let size: CGFloat

  var body: some View {
    if model.expired {
      Text(model.expiredTitle)
        .font(.system(size: size * 0.72, weight: .semibold, design: .default))
        .foregroundColor(.white)
    } else {
      Text(timerInterval: Date()...max(Date(), model.endDate), pauseTime: nil, countsDown: true)
        .font(.widgetHero(size))
        .foregroundColor(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
  }
}

/// İftar günü: imsaktan iftara tek parça, sistemin yürüttüğü ince çubuk (bordo accent-2 dolgu, beyaz %14 iz).
private struct DayBar: View {
  let model: LAModel

  var body: some View {
    let to = model.endDate
    ZStack {
      Capsule().fill(Color.white.opacity(0.14)).frame(height: 5)
      if model.imsakDate < to, to > Date() {
        ProgressView(timerInterval: model.imsakDate...to, countsDown: false) {
          EmptyView()
        } currentValueLabel: {
          EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(model.soft)
      } else {
        GeometryReader { geo in
          Capsule().fill(model.soft).frame(width: geo.size.width * model.dayFraction, height: 5)
        }
        .frame(height: 5)
      }
    }
  }
}

/// Genişletilmiş gövde: kilit ekranı ve ada aynı içeriği kullanır (başlık satırı dışarıda).
private struct MomentBody: View {
  let model: LAModel
  let size: CGFloat

  var body: some View {
    let m = model
    if m.expired {
      Countdown(model: m, size: size)
    } else if m.isSahur {
      HStack(spacing: 16) {
        LiveRing(from: m.sahurStart, to: m.endDate, fallback: 0, tint: m.soft, lineWidth: 6) {
          Image(systemName: "moon.fill").font(.system(size: 22, weight: .semibold)).foregroundColor(Color.gold(.dark))
        }
        .frame(width: 60, height: 60)
        VStack(alignment: .leading, spacing: 3) {
          Text(WL.t("moment.untilImsak"))
            .font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.6))
          Countdown(model: m, size: size)
          Text(m.sahurLine)
            .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.6))
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        Spacer(minLength: 0)
      }
    } else if m.isIftar {
      VStack(alignment: .leading, spacing: 8) {
        Text(m.headline)
          .font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
        Countdown(model: m, size: size)
        DayBar(model: m)
        HStack {
          Text(WL.t("moment.imsakAt", m.imsakText))
          Spacer(minLength: 0)
          Text(WL.t("moment.iftarAt", m.endTime))
        }
        .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.6))
      }
    } else {
      VStack(alignment: .leading, spacing: 8) {
        VStack(alignment: .leading, spacing: 0) {
          Text(m.headline)
            .font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
          Countdown(model: m, size: size)
        }
        LiveBar(model: m)
      }
    }
  }
}

// MARK: - Lock Screen Banner

struct SalahLockScreenView: View {
  let state: SitePongActivityAttributes.ContentState
  let isStale: Bool

  var body: some View {
    let m = LAModel(state, isStale: isStale)
    VStack(alignment: .leading, spacing: 12) {
      if m.isSahur && !m.expired {
        // Sahur: halka solda, sayaç sağda; başlık satırı gerekmez.
        MomentBody(model: m, size: 38)
      } else {
        HStack(alignment: .center, spacing: 10) {
          MomentBadge(model: m, size: 40)
          Text(m.displayName)
            .font(.system(size: 17, weight: .semibold))
            .foregroundColor(.white)
            .lineLimit(1)
          Spacer(minLength: 8)
          TrailingTime(model: m, labelSize: 12, timeSize: 18)
        }
        MomentBody(model: m, size: 38)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 14)
    .frame(maxWidth: .infinity)
  }
}

// MARK: - Live Activity Widget

struct SitePongLiveActivityWidgetLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SitePongActivityAttributes.self) { context in
      SalahLockScreenView(state: context.state, isStale: context.isStale)
        .activityBackgroundTint(LAModel(context.state, isStale: context.isStale).background)
        .activitySystemActionForegroundColor(.white)

    } dynamicIsland: { context in
      let m = LAModel(context.state, isStale: context.isStale)

      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 8) {
            MomentBadge(model: m, size: 30)
            Text(m.displayName)
              .font(.system(size: 16, weight: .semibold))
              .foregroundColor(.white)
              .lineLimit(1)
          }
          .padding(.leading, 4)
        }

        DynamicIslandExpandedRegion(.trailing) {
          if !m.expired {
            VStack(alignment: .trailing, spacing: 0) {
              Text(m.trailingLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
              Text(m.endTime)
                .font(.system(size: 15, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundColor(.white)
            }
            .padding(.trailing, 4)
          }
        }

        DynamicIslandExpandedRegion(.bottom) {
          MomentBody(model: m, size: 34)
            .padding(.horizontal, 6)
            .padding(.bottom, 4)
        }

      } compactLeading: {
        if m.expired {
          iconImage(m.icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(m.tint)
        } else {
          LiveRing(
            from: m.isSahur ? m.sahurStart : (m.state.startTimeMs > 0 ? Date(timeIntervalSince1970: m.state.startTimeMs / 1000) : nil),
            to: m.endDate, fallback: m.progress ?? 0, tint: m.tint, lineWidth: 2
          ) {
            iconImage(m.isSahur ? "moon.fill" : m.icon)
              .font(.system(size: 9, weight: .bold))
              .foregroundColor(m.tint)
          }
          .frame(width: 18, height: 18)
        }

      } compactTrailing: {
        if m.expired {
          iconImage(m.icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(m.soft)
        } else if #available(iOS 27.0, *) {
          WidthAwarePrayerTimer(model: m)
        } else {
          CompactTrailing(model: m)
        }

      } minimal: {
        LiveRing(
          from: m.isSahur ? m.sahurStart : (m.state.startTimeMs > 0 ? Date(timeIntervalSince1970: m.state.startTimeMs / 1000) : nil),
          to: m.endDate, fallback: m.progress ?? 0, tint: m.tint, lineWidth: 2
        ) {
          iconImage(m.icon)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(m.tint)
        }
      }
      .keylineTint(m.tint)
    }
  }
}
