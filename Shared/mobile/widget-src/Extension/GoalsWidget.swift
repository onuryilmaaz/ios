import SwiftUI
import WidgetKit

// MARK: - Entry & Provider

struct GoalsEntry: TimelineEntry {
  let date: Date
  let snapshot: GoalsShared.Snapshot
  let theme: SalahTheme
}

struct GoalsProvider: TimelineProvider {
  private func entry(_ date: Date = Date()) -> GoalsEntry {
    GoalsEntry(date: date, snapshot: GoalsShared.current(GoalsShared.load() ?? .init(), now: date), theme: .dark)
  }
  func placeholder(in _: Context) -> GoalsEntry {
    GoalsEntry(date: Date(), snapshot: .init(kaza: 120, hifzDue: 5, hifzTotal: 40, teheccudToday: false, teheccudMonth: 6), theme: .dark)
  }
  func getSnapshot(in _: Context, completion: @escaping (GoalsEntry) -> Void) { completion(entry()) }
  /// Gece yarısı teheccüd işareti sıfırlansın diye ertesi gün başında yenilenir.
  func getTimeline(in _: Context, completion: @escaping (Timeline<GoalsEntry>) -> Void) {
    let midnight = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date())!)
    completion(Timeline(entries: [entry()], policy: .after(midnight)))
  }
}

// MARK: - Views

/// Tek hedef: simge, başlık, değer ve alt yazı; dokununca ilgili ekran.
private struct GoalTile: View {
  let icon: String
  let title: String
  let value: String
  let detail: String
  let url: String
  let theme: SalahTheme
  var highlight = false
  /// En büyük boy: aynı kart, büyük punto.
  var tall = false
  /// Büyük boy: simge ve yazılar solda, değer sağda tek satır.
  var row = false

  var body: some View {
    if row { rowBody } else { cardBody }
  }

  private var rowBody: some View {
    Link(destination: URL(string: url)!) {
      HStack(spacing: 12) {
        Image(systemName: icon).font(.system(size: 20, weight: .semibold))
          .foregroundColor(highlight ? Color.gold(theme) : Color.brand(theme)).widgetAccentable()
          .frame(width: 30)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.headline).foregroundColor(theme.textPrimary)
          Text(detail).font(.footnote).foregroundColor(theme.textSecondary)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 6)
        Text(value).font(.system(size: 28, weight: .semibold)).monospacedDigit().foregroundColor(theme.textPrimary)
          .lineLimit(1).minimumScaleFactor(0.5)
      }
      .padding(.horizontal, 14)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(theme.fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    .accessibilityElement(children: .combine)
  }

  private var cardBody: some View {
    Link(destination: URL(string: url)!) {
      VStack(alignment: .leading, spacing: 3) {
        Image(systemName: icon).font(.system(size: tall ? 24 : 14, weight: .semibold))
          .foregroundColor(highlight ? Color.gold(theme) : Color.brand(theme)).widgetAccentable()
        Spacer(minLength: 0)
        Text(value).font(.system(size: tall ? 40 : 22, weight: .semibold)).monospacedDigit().foregroundColor(theme.textPrimary)
          .lineLimit(1).minimumScaleFactor(0.6)
        Text(title).font((tall ? Font.headline : .caption2).weight(.semibold)).foregroundColor(theme.textSecondary).lineLimit(1)
        Text(detail).font(tall ? .subheadline : .caption2).foregroundColor(theme.textTertiary).lineLimit(1).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(tall ? 16 : 10)
      .background(theme.fill, in: RoundedRectangle(cornerRadius: tall ? 20 : 14, style: .continuous))
    }
    .accessibilityElement(children: .combine)
  }
}

private func kazaTile(_ s: GoalsShared.Snapshot, _ t: SalahTheme) -> GoalTile? {
  guard let kaza = s.kaza else { return nil }
  return GoalTile(icon: "arrow.counterclockwise", title: WL.t("goalsW.kaza"), value: "\(kaza)", detail: WL.t("goalsW.kazaDetail"),
    url: "salah://kaza", theme: t)
}

private func hifzTile(_ s: GoalsShared.Snapshot, _ t: SalahTheme) -> GoalTile {
  GoalTile(icon: "graduationcap", title: WL.t("goalsW.hifz"), value: "\(s.hifzDue)",
    detail: s.hifzTotal == 0 ? WL.t("goalsW.hifzEmpty") : s.hifzDue == 0 ? WL.t("goalsW.hifzDone") : WL.t("goalsW.hifzDetail"),
    url: "salah://ezber", theme: t, highlight: s.hifzDue > 0)
}

private func teheccudTile(_ s: GoalsShared.Snapshot, _ t: SalahTheme) -> GoalTile? {
  guard let today = s.teheccudToday else { return nil }
  return GoalTile(icon: today ? "checkmark.circle.fill" : "moon.stars", title: WL.t("goalsW.teheccud"),
    value: today ? WL.t("goalsW.done") : WL.t("goalsW.notYet"), detail: WL.t("goalsW.month", String(s.teheccudMonth)),
    url: "salah://tracker/nafile", theme: t, highlight: today)
}

/// Büyük ve en büyük boy: hedefler alt alta.
struct GoalsTallTiles: View {
  let snapshot: GoalsShared.Snapshot
  let theme: SalahTheme
  var tall = true

  private var tiles: [GoalTile] {
    [kazaTile(snapshot, theme), hifzTile(snapshot, theme), teheccudTile(snapshot, theme)].compactMap { tile in
      guard var tile else { return nil }
      if tall { tile.tall = true } else { tile.row = true }
      return tile
    }
  }

  var body: some View {
    VStack(spacing: 10) { ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in tile } }
  }
}

struct GoalsWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  let entry: GoalsEntry

  var body: some View {
    let s = entry.snapshot
    let t = entry.theme
    let tiles: [GoalTile] = [kazaTile(s, t), hifzTile(s, t), teheccudTile(s, t)].compactMap { $0 }
    VStack(alignment: .leading, spacing: 8) {
      Eyebrow(text: WL.t("goalsW.name"), color: t.textSecondary)
      if family == .systemSmall {
        VStack(spacing: 6) { ForEach(Array(tiles.prefix(2).enumerated()), id: \.offset) { _, tile in tile } }
      } else if family == .systemLarge || family.isTall {
        GoalsTallTiles(snapshot: s, theme: t, tall: family.isTall)
      } else {
        HStack(spacing: 8) { ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in tile } }
      }
    }
    .padding(family.isTall ? 18 : family == .systemLarge ? 16 : 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

struct GoalsWidget: Widget {
  let kind = "SalahGoalsWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: GoalsProvider()) { entry in
      SystemThemed { theme in
        GoalsWidgetEntryView(entry: GoalsEntry(date: entry.date, snapshot: entry.snapshot, theme: theme))
      }
      .widgetURL(URL(string: "salah://kaza"))
    }
    .contentMarginsDisabled()
    .configurationDisplayName(WL.t("goalsW.name"))
    .description(WL.t("goalsW.desc"))
    .supportedFamilies(WidgetFamily.withTall([.systemSmall, .systemMedium, .systemLarge]))
  }
}
