import SwiftUI

/// Ana sayfadaki "Keşfet" kartı: yatay kaydırmalı kutucuklar. Her kutucuk kendi panel modülüyle açılıp kapanır.
struct HomeDiscoverCard: View {
  @Environment(\.tokens) private var tokens

  struct Item: Identifiable {
    let id: String
    let module: String
    let icon: String
    let title: String
    let route: HomeRoute?
  }

  /// Panelden kapatılan kutucuk gösterilmez; hepsi kapalıysa kart da yok.
  static var items: [Item] {
    var entries: [Item] = [
      .init(id: "ezkar", module: "ezkar", icon: "salah-ezkar", title: t("ezkar.title"), route: .ezkar(nil)),
      .init(id: "daily", module: "daily_reading", icon: "salah-daily", title: t("discover.daily"), route: .dailyReading),
      .init(id: "topics", module: "topics", icon: "grid-outline", title: t("discover.topics"), route: .topics),
      .init(id: "stories", module: "stories", icon: "salah-stories", title: t("discover.stories"), route: .stories),
      .init(id: "wallpaper", module: "wallpapers", icon: "image-outline", title: t("discover.wallpapers"), route: .wallpaper(nil)),
      .init(id: "greetings", module: "greetings", icon: "gift-outline", title: t("discover.greetings"), route: .greetings),
      .init(id: "fasting", module: "fasting", icon: ActivityType.fasting.activitySymbol, title: t("activities.fasting.label"), route: .fasting),
    ]
    if !AuthStore.shared.isAuthenticated {
      let title = t("tabs.learn") + (PlusFeature.academy.required ? " · Plus" : "")
      entries.insert(Item(id: "learn", module: "learn", icon: "school-outline", title: title, route: nil), at: 0)
    }
    return entries.filter { AppControlStore.shared.isOn($0.module) }
  }

  static func suggestion(at time: String, times: PrayerTimes) -> String {
    if time < times.imsak || time >= times.yatsi { return "stories" }
    if time < times.ogle || time >= times.aksam { return "ezkar" }
    return time < times.ikindi ? "daily" : "topics"
  }

  /// Önerilen öne alınır; Recep ve Şaban'da Oruç hepsinden önce gelir.
  static func order(_ ids: [String], first: String?, hijriMonth: Int) -> [String] {
    let sorted = ids.sorted { $0 == first && $1 != first }
    guard hijriMonth == 7 || hijriMonth == 8, sorted.contains("fasting") else { return sorted }
    return ["fasting"] + sorted.filter { $0 != "fasting" }
  }

  static var available: Bool { !items.isEmpty }

  var times: PrayerTimes? = nil
  var open: (HomeRoute) -> Void

  var body: some View {
    TimelineView(.everyMinute) { context in
      let friday = PrayerZone.calendar.component(.weekday, from: context.date) == 6
      let first = friday ? "greetings" : times.map { Self.suggestion(at: formatHHMM(context.date), times: $0) }
      content(first: first, hijriMonth: ReligiousCalendarService.cached().hijri(context.date).month)
    }
  }

  @ViewBuilder private func content(first: String?, hijriMonth: Int) -> some View {
    let all = Self.items
    let items = Self.order(all.map(\.id), first: first, hijriMonth: hijriMonth).compactMap { id in all.first { $0.id == id } }
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 7) {
        SectionLabel(t("discover.title")).padding(.horizontal, 17)
        ScrollView(.horizontal) {
          HStack(spacing: 10.5) {
            ForEach(items) { item in
              Button {
                Haptics.impact(.light)
                if let route = item.route { open(route) }
                else { AuthFlow.shared.present() }
              } label: {
                HStack(spacing: 10.5) {
                  AppSeal(icon: item.icon)
                  Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
                  Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
                }.padding(.vertical, 10.5).padding(.leading, 10.5).padding(.trailing, 14)
                  .appPanel(tokens)
              }.buttonStyle(PressableStyle()).accessibilityLabel(item.title)
            }
          }
        }.scrollIndicators(.hidden).contentMargins(.horizontal, 14, for: .scrollContent)
      }.padding(.bottom, 14)
    }
  }
}
