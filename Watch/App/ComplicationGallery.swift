#if DEBUG
import SwiftUI
import WidgetKit

/// `-SalahWatchComplications YES`: komplikasyon görünümlerini (uzantıyla aynı `NextPrayerView`) örnek girişle gösterir.
/// Sistemin saat yüzü zemini, `widgetLabel` ve köşe eğrisi burada yoktur; yalnız içerik düzeni doğrulanır.
struct ComplicationGallery: View {
  let model: WatchModel

  var body: some View {
    let now = model.shifted(Date())
    let entry = model.state.map { NextPrayerEntry.make(state: $0, at: now) } ?? .empty(now)
    ScrollView {
      VStack(spacing: 8) {
        tile(.accessoryCircular, entry, width: 72, height: 72)
        tile(.accessoryRectangular, entry, width: 170, height: 76)
        tile(.accessoryInline, entry, width: 160, height: 24)
        tile(.accessoryCorner, entry, width: 70, height: 56)
      }
    }
  }

  private func tile(_ family: WidgetFamily, _ entry: NextPrayerEntry, width: CGFloat, height: CGFloat) -> some View {
    NextPrayerView(family: family, entry: entry)
      .frame(width: width, height: height)
      .padding(4)
      .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1)))
  }
}
#endif
