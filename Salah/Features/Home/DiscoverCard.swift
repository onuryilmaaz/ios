import SwiftUI

/// Ana sayfadaki "Keşfet" kartı: yatay kaydırmalı kutucuklar. Her kutucuk kendi panel modülüyle açılıp kapanır.
struct HomeDiscoverCard: View {
  @Environment(\.tokens) private var tokens

  struct Item: Identifiable {
    let id: String
    let module: String
    let icon: String
    let title: String
    let route: HomeRoute
  }

  /// Panelden kapatılan kutucuk gösterilmez; hepsi kapalıysa kart da yok.
  static var items: [Item] {
    ([
      .init(id: "ezkar", module: "ezkar", icon: "sunny-outline", title: t("ezkar.title"), route: .ezkar(nil)),
      .init(id: "daily", module: "daily_reading", icon: "today-outline", title: t("discover.daily"), route: .dailyReading),
      .init(id: "topics", module: "topics", icon: "grid-outline", title: t("discover.topics"), route: .topics),
      .init(id: "stories", module: "stories", icon: "library-outline", title: t("discover.stories"), route: .stories),
      .init(id: "wallpaper", module: "wallpapers", icon: "image-outline", title: t("discover.wallpapers"), route: .wallpaper(nil)),
      .init(id: "greetings", module: "greetings", icon: "gift-outline", title: t("discover.greetings"), route: .greetings),
    ] as [Item]).filter { AppControlStore.shared.isOn($0.module) }
  }

  static var available: Bool { !items.isEmpty }

  var open: (HomeRoute) -> Void

  var body: some View {
    let items = Self.items
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 7) {
        SectionLabel(t("discover.title")).padding(.horizontal, 17)
        ScrollView(.horizontal) {
          HStack(spacing: 10.5) {
            ForEach(items) { item in
              Button { Haptics.impact(.light); open(item.route) } label: {
                HStack(spacing: 10.5) {
                  Ionicon(item.icon, size: 19, color: tokens.accent).frame(width: 38, height: 38)
                    .background(tokens.accent.opacity(0.12), in: .circle)
                  Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
                  Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
                }.padding(.vertical, 10.5).padding(.leading, 10.5).padding(.trailing, 14)
                  .background(tokens.surface, in: .rect(cornerRadius: 21))
                  .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
              }.buttonStyle(PressableStyle()).accessibilityLabel(item.title)
            }
          }
        }.scrollIndicators(.hidden).contentMargins(.horizontal, 14, for: .scrollContent)
      }.padding(.bottom, 14)
    }
  }
}
