import ActivityKit
import AppIntents
import SwiftUI
import UserNotifications
import WidgetKit

// Güncelleme yardımcısı ve LiveActivityIntent düğmeleri: SalahMomentIntents.swift (uygulama da derler).

// MARK: - Görünümler

private enum MomentColor {
  static var background: Color { WidgetAppColor.palette.accent(9) }
  static var badge: Color { WidgetAppColor.palette.accent(8) }
  static var soft: Color { WidgetAppColor.palette.accent(2) }
  static var gold: Color { Color.gold(.dark) }
  static var onGold: Color { WidgetAppColor.palette.accent(10) }
}

private struct MomentRoundBadge: View {
  let icon: String
  var size: CGFloat = 46

  var body: some View {
    ZStack {
      Circle().fill(MomentColor.badge)
      Image(systemName: icon)
        .font(.system(size: size * 0.46, weight: .semibold))
        .foregroundColor(MomentColor.gold)
    }
    .frame(width: size, height: size)
  }
}

// Vakit girdi

@available(iOS 17.0, *)
private struct PrayerMomentView: View {
  let state: SalahMomentAttributes.ContentState
  var compactBadge: CGFloat = 46

  private var key: String { prayerKeyFromName(state.prayerName) }
  private var name: String { WL.prayer(state.prayerName) }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 14) {
        MomentRoundBadge(icon: prayerIcon(key), size: compactBadge)
        VStack(alignment: .leading, spacing: 1) {
          Text(state.phase == "pending" ? WL.t("window.now") : WL.t("moment.saved"))
            .font(.system(size: 12, weight: .semibold)).foregroundColor(MomentColor.gold)
          Text(WL.t("moment.entered", name))
            .font(.system(size: 20, weight: .bold)).foregroundColor(.white)
            .lineLimit(1).minimumScaleFactor(0.8)
          detail
        }
        Spacer(minLength: 0)
      }
      actions
    }
  }

  @ViewBuilder private var detail: some View {
    HStack(spacing: 4) {
      Text(state.timeText).monospacedDigit()
      if state.nextAtMs > 0, Date(timeIntervalSince1970: state.nextAtMs / 1000) > Date() {
        Text("·")
        Text(WL.t("window.until", WL.prayer(state.nextPrayer)))
        Text(timerInterval: Date()...Date(timeIntervalSince1970: state.nextAtMs / 1000), pauseTime: nil, countsDown: true, showsHours: true)
          .monospacedDigit()
      }
    }
    .font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.65)).lineLimit(1)
  }

  @ViewBuilder private var actions: some View {
    if state.phase == "pending" {
      HStack(spacing: 10) {
        Button(intent: MomentSnoozeIntent(prayerId: key)) {
          Text(WL.t("moment.snooze"))
            .font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        Button(intent: MomentPrayIntent(prayerId: key)) {
          Text(WL.t("moment.pray"))
            .font(.system(size: 16, weight: .semibold)).foregroundColor(MomentColor.onGold)
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(MomentColor.gold, in: Capsule())
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
      }
    } else {
      HStack(spacing: 8) {
        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
        Text(state.phase == "done" ? WL.t("moment.done", name) : WL.t("moment.snoozed"))
          .font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
      }
      .foregroundColor(MomentColor.soft)
      .frame(maxWidth: .infinity).frame(height: 44)
      .background(MomentColor.badge, in: Capsule())
      .contentTransition(.symbolEffect(.replace))
    }
  }
}

// Zikirmatik

/// 33 taneli halka: sayılanlar altın, kalanlar soluk; ortada sayı.
private struct BeadRing: View {
  let count: Int
  let target: Int
  let size: CGFloat

  var body: some View {
    let beads = max(1, min(target, 33))
    let lit = target > beads ? Int((Double(count) / Double(target) * Double(beads)).rounded(.down)) : count
    let radius = size / 2 - size * 0.06
    ZStack {
      ForEach(0..<beads, id: \.self) { i in
        let angle = Double(i) / Double(beads) * 2 * .pi - .pi / 2
        Circle()
          .fill(i < lit ? MomentColor.gold : Color.white.opacity(0.16))
          .frame(width: size * 0.06, height: size * 0.06)
          .scaleEffect(i == lit - 1 ? 1.35 : 1)
          .offset(x: radius * cos(angle), y: radius * sin(angle))
      }
      VStack(spacing: 0) {
        Text("\(count)")
          .font(.system(size: size * 0.27, weight: .bold)).monospacedDigit().foregroundColor(.white)
          .contentTransition(.numericText())
        Text("/ \(target)")
          .font(.system(size: size * 0.1, weight: .medium)).monospacedDigit().foregroundColor(MomentColor.soft)
      }
    }
    .frame(width: size, height: size)
    .animation(.easeOut(duration: 0.25), value: count)
  }
}

@available(iOS 17.0, *)
private struct DhikrMomentView: View {
  let state: SalahMomentAttributes.ContentState
  var ringSize: CGFloat = 112
  var stale = false

  var body: some View {
    HStack(spacing: 16) {
      BeadRing(count: state.count, target: state.target, size: ringSize)
      VStack(alignment: .leading, spacing: 8) {
        VStack(alignment: .leading, spacing: 1) {
          Text(WL.t("moment.round", String(state.round)))
            .font(.system(size: 11, weight: .semibold)).foregroundColor(MomentColor.gold)
          Text(state.dhikrName)
            .font(.system(size: 18, weight: .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.7)
          Text(WL.t("moment.total", String(state.total)))
            .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundColor(.white.opacity(0.65))
            .contentTransition(.numericText())
        }
        if state.phase == "done" {
          HStack(spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
            Text(WL.t("moment.complete")).font(.system(size: 15, weight: .semibold)).lineLimit(1)
          }
          .foregroundColor(MomentColor.soft)
          .frame(maxWidth: .infinity).frame(height: 40)
          .background(MomentColor.badge, in: Capsule())
        } else {
          Button(intent: MomentDhikrIntent()) {
            Text(WL.t("moment.say"))
              .font(.system(size: 16, weight: .semibold)).foregroundColor(MomentColor.onGold)
              .frame(maxWidth: .infinity).frame(height: 40)
              .background(MomentColor.gold, in: Capsule())
          }
          .buttonStyle(.plain)
        }
      }
    }
    .opacity(stale ? 0.45 : 1)
  }
}

// MARK: - Live Activity Widget

@available(iOS 17.0, *)
struct SalahMomentLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SalahMomentAttributes.self) { context in
      Group {
        switch context.attributes.kind {
        case SalahMomentAttributes.kindDhikr: DhikrMomentView(state: context.state, stale: context.isStale)
        default: PrayerMomentView(state: context.state)
        }
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 16)
      .frame(maxWidth: .infinity)
      .activityBackgroundTint(MomentColor.background)
      .activitySystemActionForegroundColor(.white)

    } dynamicIsland: { context in
      let kind = context.attributes.kind
      let s = context.state
      let stale = context.isStale
      return DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          Group {
            switch kind {
            case SalahMomentAttributes.kindDhikr: DhikrMomentView(state: s, ringSize: 96, stale: stale)
            default: PrayerMomentView(state: s, compactBadge: 40)
            }
          }
          .padding(.horizontal, 6)
          .padding(.bottom, 4)
        }
      } compactLeading: {
        Image(systemName: icon(kind, s))
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(MomentColor.gold)
      } compactTrailing: {
        switch kind {
        case SalahMomentAttributes.kindDhikr:
          Text("\(s.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            .foregroundColor(MomentColor.soft).contentTransition(.numericText())
        default:
          Text(s.phase == "pending" ? s.timeText : "").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            .foregroundColor(MomentColor.soft)
        }
      } minimal: {
        ZStack {
          Circle().stroke(Color.white.opacity(0.15), lineWidth: 2)
          Circle().trim(from: 0, to: max(0.02, progress(kind, s)))
            .stroke(MomentColor.gold, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(-90))
          Image(systemName: icon(kind, s))
            .font(.system(size: 9, weight: .bold)).foregroundColor(MomentColor.gold)
        }
      }
      .keylineTint(MomentColor.gold)
    }
  }

  private func icon(_ kind: String, _ s: SalahMomentAttributes.ContentState) -> String {
    switch kind {
    case SalahMomentAttributes.kindDhikr: return "circle.dotted"
    default: return s.phase == "done" ? "checkmark" : prayerIcon(prayerKeyFromName(s.prayerName))
    }
  }

  private func progress(_ kind: String, _ s: SalahMomentAttributes.ContentState) -> Double {
    switch kind {
    case SalahMomentAttributes.kindDhikr: return Double(s.count) / Double(max(s.target, 1))
    default: return 1
    }
  }
}
