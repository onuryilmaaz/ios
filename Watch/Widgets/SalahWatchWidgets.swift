import SwiftUI
import WidgetKit

struct NextPrayerProvider: TimelineProvider {
  func placeholder(in _: Context) -> NextPrayerEntry {
    NextPrayerEntry(date: Date(), hasData: true, name: "Öğle", remaining: "42 dk", time: "12:55", progress: 0.6, icon: "sun.max.fill", rtl: false)
  }

  func getSnapshot(in context: Context, completion: @escaping (NextPrayerEntry) -> Void) {
    let now = Date()
    guard let state = WatchStore.loadState() else { return completion(context.isPreview ? placeholder(in: context) : .empty(now)) }
    completion(NextPrayerEntry.make(state: state, at: now))
  }

  /// Dakika bazlı: önümüzdeki 3 saat için her dakika bir giriş (süre metni dakikada bir değişir) ve her vakit
  /// sınırında bir giriş. Durum paketi gelince uygulama yeniden yükletir.
  func getTimeline(in _: Context, completion: @escaping (Timeline<NextPrayerEntry>) -> Void) {
    let now = Date()
    guard let state = WatchStore.loadState() else {
      return completion(Timeline(entries: [.empty(now)], policy: .after(now.addingTimeInterval(1800))))
    }
    let horizon = now.addingTimeInterval(3 * 3600)
    let firstMinute = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 60).rounded(.down) * 60 + 60)
    var dates: [Date] = [now]
    var t = firstMinute
    while t <= horizon { dates.append(t); t = t.addingTimeInterval(60) }
    dates += WatchLogic.boundaries(state, after: now).filter { $0 <= horizon }
    let entries = dates.sorted().map { NextPrayerEntry.make(state: state, at: $0) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

struct NextPrayerWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: NextPrayerEntry

  var body: some View { NextPrayerView(family: family, entry: entry) }
}

struct SalahNextPrayerWidget: Widget {
  let kind = "SalahWatchNextPrayer"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: NextPrayerProvider()) { entry in
      NextPrayerWidgetView(entry: entry)
        .containerBackground(.clear, for: .widget)
    }
    .configurationDisplayName("Salah")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
  }
}

@main
struct SalahWatchWidgetsBundle: WidgetBundle {
  var body: some Widget {
    SalahNextPrayerWidget()
  }
}
