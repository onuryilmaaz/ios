import SwiftUI
import WidgetKit

// Gün çemberi: uygulamadaki DayRingCard ile aynı geometri ve renkler
// (mobile/src/components/home/dayRing.geometry.ts). Gece yarısı altta, öğle
// üstte; sabah solda, akşam sağda.

struct DayRingEntry: TimelineEntry {
  let date: Date
  let data: WidgetData?
  let tracker: TrackerData?

  var window: PrayerWindowState? {
    computePrayerWindow(data: data, completed: tracker?.completedPrayers ?? [], at: date)
  }
}

struct DayRingProvider: TimelineProvider {
  func placeholder(in _: Context) -> DayRingEntry {
    DayRingEntry(date: Date(), data: nil, tracker: nil)
  }
  func getSnapshot(in _: Context, completion: @escaping (DayRingEntry) -> Void) {
    completion(DayRingEntry(date: Date(), data: WidgetData.load(), tracker: TrackerData.load()))
  }
  /// Güneş/ay işareti çember üzerinde yürüsün diye 15 dakikada bir kare.
  func getTimeline(in _: Context, completion: @escaping (Timeline<DayRingEntry>) -> Void) {
    let data = WidgetData.load()
    let tracker = TrackerData.load()
    let now = Date()
    let start = now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 900))
    let entries = (0..<48).map { i in
      let date = i == 0 ? now : start.addingTimeInterval(Double(i) * 900)
      // Gece yarısını aşan karelerde ertesi günün vakitleri.
      return DayRingEntry(date: date, data: data?.resolved(for: date), tracker: tracker)
    }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

private struct Countdown: View {
  let window: PrayerWindowState
  let theme: SalahTheme
  let size: CGFloat
  var centered = true

  var body: some View {
    VStack(alignment: centered ? .center : .leading, spacing: 1) {
      Text(window.headline)
        .font(.system(size: size * 0.42, weight: .medium))
        .foregroundColor(theme.textSecondary)
        .lineLimit(2)
        .multilineTextAlignment(centered ? .center : .leading)
        .minimumScaleFactor(0.8)
      Text(timerInterval: Date()...max(Date(), window.endDate), countsDown: true)
        .font(.system(size: size, weight: .semibold))
        .monospacedDigit()
        .foregroundColor(theme.textPrimary)
        .multilineTextAlignment(centered ? .center : .leading)
        .minimumScaleFactor(0.7)
        .lineLimit(1)
    }
  }
}

// MARK: - Görünümler

private struct DayRingSmallView: View {
  let entry: DayRingEntry
  let theme: SalahTheme

  var body: some View {
    if let data = entry.data, let ring = RingData(imsak: data.imsak, gunes: data.gunes, ogle: data.ogle, ikindi: data.ikindi, aksam: data.aksam, yatsi: data.yatsi), let w = entry.window {
      ZStack {
        RingView(ring: ring, now: entry.date, dark: theme.isDark, canvas: theme.canvas, lineWidth: 11)
          .ringWatermark(dark: theme.isDark, inset: 11 + 6)
        Countdown(window: w, theme: theme, size: 20)
          .frame(maxWidth: 92)
      }
      .padding(8)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(w.headline) \(w.endTime)")
    } else {
      Image(systemName: "circle.dashed").font(.title).foregroundColor(theme.textTertiary)
    }
  }
}

private struct DayRingMediumView: View {
  let entry: DayRingEntry
  let theme: SalahTheme

  var body: some View {
    if let data = entry.data, let ring = RingData(imsak: data.imsak, gunes: data.gunes, ogle: data.ogle, ikindi: data.ikindi, aksam: data.aksam, yatsi: data.yatsi), let w = entry.window {
      HStack(spacing: 14) {
        RingView(ring: ring, now: entry.date, dark: theme.isDark, canvas: theme.canvas, lineWidth: 12)
          .ringWatermark(dark: theme.isDark, inset: 12 + 6)
          .aspectRatio(1, contentMode: .fit)
        VStack(alignment: .leading, spacing: 8) {
          Countdown(window: w, theme: theme, size: 30, centered: false)
          VStack(alignment: .leading, spacing: 2) {
            Text(w.footnote)
              .font(.caption.weight(.medium))
              .foregroundColor(theme.textSecondary)
            HijriLabel(date: entry.date, theme: theme, size: 12)
          }
          Spacer(minLength: 0)
          HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
              .fill(Color(red: 0.863, green: 0.149, blue: 0.149))
              .frame(width: 14, height: 3)
            Text(WL.t("ring.forbidden"))
              .font(.caption2)
              .foregroundColor(theme.textTertiary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
      }
      .padding(14)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(["\(w.headline) \(w.endTime). \(w.footnote)", HijriShared.text(at: entry.date)].compactMap { $0 }.joined(separator: ". "))
    } else {
      Image(systemName: "circle.dashed").font(.title).foregroundColor(theme.textTertiary)
    }
  }
}

/// Büyük: çemberin etrafında vakit adları ve saatleri, ortada geri sayım.
private struct DayRingLargeView: View {
  let entry: DayRingEntry
  let theme: SalahTheme

  private static let labelKeys = ["imsak", "gunes", "ogle", "ikindi", "aksam", "yatsi"]

  var body: some View {
    if let data = entry.data, let ring = RingData(imsak: data.imsak, gunes: data.gunes, ogle: data.ogle, ikindi: data.ikindi, aksam: data.aksam, yatsi: data.yatsi), let w = entry.window {
      let times = [data.imsak, data.gunes, data.ogle, data.ikindi, data.aksam, data.yatsi]
      let current = ring.segment(at: ringMinutes(of: entry.date))
      VStack(spacing: 10) {
        GeometryReader { geo in
          // Etiketler için çemberin çevresinde pay bırak.
          let side = min(geo.size.width, geo.size.height)
          let ringSize = side - 76
          let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
          ZStack {
            RingView(ring: ring, now: entry.date, dark: theme.isDark, canvas: theme.canvas, lineWidth: 16)
              .ringWatermark(dark: theme.isDark, inset: 16 + 6)
              .frame(width: ringSize, height: ringSize)
              .position(center)
            Countdown(window: w, theme: theme, size: 34)
              .frame(maxWidth: ringSize * 0.62)
              .position(center)
            ForEach(Self.labelKeys.indices, id: \.self) { i in
              if let m = ringMinutes(times[i]) {
                let active = current?.rawValue == Self.labelKeys[i]
                  || (current == .night && Self.labelKeys[i] == "yatsi")
                VStack(spacing: 0) {
                  Text(WL.prayer(Self.labelKeys[i]))
                    .font(.system(size: 11, weight: .semibold))
                  Text(WL.clock(times[i], marker: false))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
                .foregroundColor(active ? Color.gold(theme) : theme.textSecondary)
                .fixedSize()
                .position(ringPoint(m, center, ringSize / 2 + 24))
              }
            }
          }
        }
        // Çemberin boş kalan üst köşesi.
        .overlay(alignment: .topLeading) { HijriLabel(date: entry.date, theme: theme, size: 12) }

        HStack(spacing: 6) {
          Text(w.footnote)
            .font(.caption.weight(.medium))
            .foregroundColor(theme.textSecondary)
          Spacer(minLength: 0)
          RoundedRectangle(cornerRadius: 2)
            .fill(Color(red: 0.863, green: 0.149, blue: 0.149))
            .frame(width: 14, height: 3)
          Text(WL.t("ring.forbidden"))
            .font(.caption2)
            .foregroundColor(theme.textTertiary)
        }
      }
      .padding(16)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(["\(w.headline) \(w.endTime). \(w.footnote)", HijriShared.text(at: entry.date)].compactMap { $0 }.joined(separator: ". "))
    } else {
      Image(systemName: "circle.dashed").font(.title).foregroundColor(theme.textTertiary)
    }
  }
}

/// En büyük boy: geniş çember, altında ikonlu altı vakit.
struct DayRingTallView: View {
  let entry: DayRingEntry
  let theme: SalahTheme

  var body: some View {
    if let data = entry.data, let ring = RingData(imsak: data.imsak, gunes: data.gunes, ogle: data.ogle, ikindi: data.ikindi, aksam: data.aksam, yatsi: data.yatsi), let w = entry.window {
      let current = ring.segment(at: ringMinutes(of: entry.date))
      let slots = [("imsak", "sabah", data.imsak), ("gunes", "gunes", data.gunes), ("ogle", "ogle", data.ogle),
        ("ikindi", "ikindi", data.ikindi), ("aksam", "aksam", data.aksam), ("yatsi", "yatsi", data.yatsi)]
      VStack(spacing: 14) {
        ZStack {
          RingView(ring: ring, now: entry.date, dark: theme.isDark, canvas: theme.canvas, lineWidth: 18)
            .ringWatermark(dark: theme.isDark, inset: 18 + 6)
            .aspectRatio(1, contentMode: .fit)
          Countdown(window: w, theme: theme, size: 42)
            .frame(maxWidth: 190)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
          ForEach(slots, id: \.0) { key, icon, time in
            let active = current?.rawValue == key || (current == .night && key == "yatsi")
            VStack(spacing: 3) {
              iconImage(prayerIcon(icon)).font(.system(size: 15, weight: .semibold)).frame(height: 18)
              Text(WL.prayer(key)).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
              Text(WL.clock(time, marker: false)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
            }
            .foregroundColor(active ? Color.gold(theme) : theme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
              active ? Color.gold(theme).opacity(theme.isDark ? 0.16 : 0.12) : theme.fill,
              in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
        }

        HStack(spacing: 6) {
          Text(w.footnote)
            .font(.caption.weight(.medium))
            .foregroundColor(theme.textSecondary)
          HijriLabel(date: entry.date, theme: theme, size: 12)
            .padding(.leading, 6)
          Spacer(minLength: 0)
          RoundedRectangle(cornerRadius: 2)
            .fill(Color(red: 0.863, green: 0.149, blue: 0.149))
            .frame(width: 14, height: 3)
          Text(WL.t("ring.forbidden"))
            .font(.caption2)
            .foregroundColor(theme.textTertiary)
        }
      }
      .padding(18)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(["\(w.headline) \(w.endTime). \(w.footnote)", HijriShared.text(at: entry.date)].compactMap { $0 }.joined(separator: ". "))
    } else {
      Image(systemName: "circle.dashed").font(.title).foregroundColor(theme.textTertiary)
    }
  }
}

struct DayRingWidgetEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: DayRingEntry
  let theme: SalahTheme

  var body: some View {
    switch family {
    case .systemMedium: DayRingMediumView(entry: entry, theme: theme)
    case .systemLarge: DayRingLargeView(entry: entry, theme: theme)
    case _ where family.isTall: DayRingTallView(entry: entry, theme: theme)
    default: DayRingSmallView(entry: entry, theme: theme)
    }
  }
}

struct DayRingWidget: Widget {
  let kind = "SalahDayRingWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: DayRingProvider()) { entry in
      // Çember çizilemiyorsa (vakit yok) logo her zamanki yerinde.
      SystemThemed(watermark: entry.window == nil) { theme in
        DayRingWidgetEntryView(entry: entry, theme: theme)
      }
      .widgetURL(URL(string: "salah://home"))
    }
    .contentMarginsDisabled()
    .configurationDisplayName(WL.t("ring.name"))
    .description(WL.t("ring.desc"))
    .supportedFamilies(WidgetFamily.withTall([.systemSmall, .systemMedium, .systemLarge]))
  }
}
