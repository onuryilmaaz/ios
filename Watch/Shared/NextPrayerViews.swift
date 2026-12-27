import SwiftUI
import UIKit
import WidgetKit

/// Komplikasyon girişi: metinler giriş oluşturulurken seçili dilde hazırlanır (WidgetKit girişleri
/// sonradan arşivden çizer; dil o an okunamayabilir). Süre dakika hassasiyetindedir, girişler dakikalıktır.
struct NextPrayerEntry: TimelineEntry {
  let date: Date
  let hasData: Bool
  /// Sıradaki vakit adı (seçili dilde).
  let name: String
  /// "42 dk", "3 sa 12 dk".
  let remaining: String
  /// "12:55"
  let time: String
  /// Önceki sınırdan sıradakine ilerleme (0...1).
  let progress: Double
  let icon: String
  let rtl: Bool
  /// Mini gün çemberi verisi (giriş anının günü); yoksa çember çizilmez.
  var ring: RingData? = nil

  static func empty(_ date: Date) -> NextPrayerEntry {
    NextPrayerEntry(date: date, hasData: false, name: "Salah", remaining: "--", time: "--:--", progress: 0, icon: "clock.fill", rtl: false)
  }

  /// Veri yoksa, bugün için gün yoksa ya da saat dilimi uyuşmuyorsa boş giriş: yanlış vakit gösterilmez.
  static func make(state: WatchState, at date: Date) -> NextPrayerEntry {
    WL.languageOverride = state.language
    WL.hour12Override = state.use12h
    switch WatchLogic.health(state, now: date) {
    case .noToday, .timeZoneMismatch: return .empty(date)
    case .ok, .stale: break
    }
    guard let next = WatchLogic.next(state, now: date) else { return .empty(date) }
    return NextPrayerEntry(
      date: date, hasData: true, name: WL.prayer(next.key),
      remaining: WL.remaining(minutes: WatchLogic.remainingMinutes(until: next.at, from: date.addingTimeInterval(1))),
      time: WL.clock(formatHHMM(next.at), marker: false), progress: next.progress(at: date),
      icon: prayerIcon(WatchLogic.iconKey(next.key)), rtl: WatchLogic.isRTL(state.language),
      ring: state.times(on: date).flatMap {
        RingData(imsak: $0.imsak, gunes: $0.gunes, ogle: $0.ogle, ikindi: $0.ikindi, aksam: $0.aksam, yatsi: $0.yatsi)
      })
  }
}

/// Mini gün çemberi: tam renkli kipte telefondaki çizim (DayRingGeometry); renk kısıtlı kiplerde (vurgulu,
/// vibrant) tek renk, şimdiki vakit dilimi dolu, diğerleri soluk, şimdiki konum noktası.
struct MiniDayRing: View {
  let ring: RingData
  let now: Date
  let fullColor: Bool

  var body: some View {
    if fullColor {
      RingView(ring: ring, now: now, dark: true, canvas: .black, lineWidth: 5)
    } else {
      GeometryReader { geo in
        let size = min(geo.size.width, geo.size.height)
        let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
        let r = size / 2 - 5
        let nowMin = ringMinutes(of: now)
        let current = ring.segment(at: nowMin)
        ZStack {
          ForEach(ring.segments.indices, id: \.self) { i in
            let (seg, from, to) = ring.segments[i]
            arc(from, to, center, r, gap: 2)
              .stroke(Color.white.opacity(seg == current ? 1 : 0.3), style: StrokeStyle(lineWidth: seg == current ? 6 : 4, lineCap: .butt))
          }
          Circle().fill(Color.white).frame(width: 7, height: 7).position(ringPoint(nowMin, center, r))
        }
      }
    }
  }
}

struct NextPrayerView: View {
  @Environment(\.widgetRenderingMode) private var renderingMode
  let family: WidgetFamily
  let entry: NextPrayerEntry

  var body: some View {
    Group {
      switch family {
      case .accessoryCircular: circular
      case .accessoryRectangular: rectangular
      case .accessoryInline: inline
      case .accessoryCorner: corner
      default: inline
      }
    }
    .environment(\.layoutDirection, entry.rtl ? .rightToLeft : .leftToRight)
  }

  private var ringView: some View {
    Group {
      if let ring = entry.ring {
        MiniDayRing(ring: ring, now: entry.date, fullColor: renderingMode == .fullColor)
          .environment(\.layoutDirection, .leftToRight)
      } else {
        Circle().stroke(Color.white.opacity(0.3), lineWidth: 4)
      }
    }
  }

  /// Mini gün çemberi, ortasında kalan süre.
  private var circular: some View {
    ZStack {
      ringView
      Text(entry.remaining)
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.5)
        .padding(10)
    }
    .widgetAccentable()
  }

  /// Solda mini gün çemberi, sağda sıradaki vakit adı ve kalan süre.
  private var rectangular: some View {
    HStack(spacing: 8) {
      ringView.frame(width: 52, height: 52)
      VStack(alignment: .leading, spacing: 1) {
        Text(entry.name)
          .font(.system(size: 15, weight: .semibold))
          .lineLimit(1)
          .widgetAccentable()
        Text(entry.remaining)
          .font(.system(size: 20, weight: .bold).monospacedDigit())
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background {
      if let data = WatchStore.loadWatermark(), let mark = UIImage(data: data) {
        OrgWatermark(
          image: mark, style: .center(widthFraction: WatchStore.loadWatermarkWidthFraction()), treatment: .none,
          opacity: WatchStore.loadWatermarkOpacity())
      }
    }
  }

  private var inline: some View {
    Text("\(entry.name) \(entry.remaining)")
  }

  private var corner: some View {
    Text(entry.remaining)
      .font(.system(size: 18, weight: .semibold).monospacedDigit())
      .widgetCurvesContent()
      .widgetLabel {
        Gauge(value: entry.progress) { Text(entry.name) }
      }
      .widgetAccentable()
  }
}
