import SwiftUI

/// Son günlerin şeridi: eski solda, bugün sağda (RTL'de ayna); iki yanda önceki/sonraki gün okları.
/// Geçmiş Namazlar ve İbadet Defteri birlikte kullanır. Android `DayStrip`.
struct DayStrip: View {
  static let dayCount = 14

  @Environment(\.tokens) private var tokens
  let selected: Date
  let onSelect: (Date) -> Void

  /// Eskiden yeniye; son gün bugün.
  static func days(today: Date = Date(), calendar: Calendar = .current) -> [Date] {
    let start = calendar.startOfDay(for: today)
    return (0..<dayCount).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: start) }
  }

  /// Okla gidilen gün; şeridin dışındaysa nil.
  static func neighbor(of day: Date, by delta: Int, in days: [Date], calendar: Calendar = .current) -> Date? {
    guard let next = calendar.date(byAdding: .day, value: delta, to: day) else { return nil }
    return days.first { calendar.isDate($0, inSameDayAs: next) }
  }

  var body: some View {
    let days = Self.days()
    HStack(spacing: 0) {
      arrow("chevron-back", t("history.previousDay"), Self.neighbor(of: selected, by: -1, in: days))
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(spacing: 7) {
            ForEach(days, id: \.self) { chip($0).id($0) }
          }
          .padding(.horizontal, 3.5)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .onChange(of: selected) { _, day in
          withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(day, anchor: .center) }
        }
      }
      arrow("chevron-forward", t("history.nextDay"), Self.neighbor(of: selected, by: 1, in: days))
    }
    .padding(.horizontal, 5)
    .padding(.vertical, 7)
    .background(tokens.surface)
    .overlay(alignment: .bottom) { Rectangle().fill(tokens.line).frame(height: 1) }
  }

  private func arrow(_ icon: String, _ label: String, _ target: Date?) -> some View {
    Button {
      guard let target else { return }
      Haptics.impact(.light)
      onSelect(target)
    } label: {
      Ionicon(dirIcon(icon), size: 18, color: tokens.accent)
        .frame(width: 35, height: 35)
        .background(tokens.accentSoft, in: .circle)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .disabled(target == nil)
    .opacity(target == nil ? 0.35 : 1)
    .accessibilityLabel(label)
  }

  private func chip(_ d: Date) -> some View {
    let isSelected = Calendar.current.isDate(d, inSameDayAs: selected)
    let isToday = Calendar.current.isDateInToday(d)
    let weekdays = Localizer.shared.list("common.weekdaysShort")
    // common.weekdaysShort Pazartesi'den başlar; weekday Pazar=1.
    let idx = (Calendar.current.component(.weekday, from: d) + 5) % 7
    return Button {
      Haptics.impact(.light)
      onSelect(d)
    } label: {
      VStack(spacing: 1.75) {
        Text(weekdays.indices.contains(idx) ? weekdays[idx] : "")
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(isSelected ? tokens.pick(Accent.s100, Accent.s100, styled: tokens.onAccent) : tokens.textSecondary)
        Text("\(Calendar.current.component(.day, from: d))")
          .font(.system(size: 15.75, weight: .semibold))
          .foregroundStyle(isSelected ? .white : tokens.textPrimary)
          .tabularNumbers()
        Circle()
          .fill(isToday && !isSelected ? tokens.accentMid : .clear)
          .frame(width: 3.5, height: 3.5)
      }
      .frame(width: 49)
      .padding(.vertical, 8.75)
      .background(isSelected ? (tokens.accentFill) : (tokens.pick(Forest.s900, Forest.s100, styled: tokens.fill)), in: .rect(cornerRadius: 14))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localizer.shared.locale)))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
