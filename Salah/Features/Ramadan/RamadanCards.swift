import SwiftUI

/// Üst alanın altındaki Ramazan kartı: öncesinde yaklaşan gün sayısı, ayda yolculuk ve oruç defteri girişi.
struct RamadanCard: View {
  @Environment(\.tokens) private var tokens
  let today: PrayerDay?
  let onImsakiye: () -> Void
  let onHatim: () -> Void
  let onJournal: () -> Void
  @State private var religious = ReligiousCalendarService.cached()

  var body: some View {
    TimelineView(.everyMinute) { context in
      let window = RamadanSchedule.window(religious, now: context.date)
      switch RamadanSchedule.phase(window, now: context.date, today: today?.times) {
      case .none: EmptyView()
      case .upcoming(let daysLeft, let start):
        upcoming(daysLeft, start)
        if AppControlStore.shared.isOn("hatim_plan") { HatimPlanCard(onOpen: onHatim) }
      case .active(let day, let total, _):
        RamadanJourneyCard(window: window, total: total, onJournal: onJournal, onHatim: onHatim)
        // Plan kartı gözden kaçmasın: yolculuğun hemen altında.
        if AppControlStore.shared.isOn("hatim_plan") { HatimPlanCard(onOpen: onHatim) }
        LastNightsCard(window: window)
        RamadanVerseCard(day: day)
      }
    }
    .task { religious = await ReligiousCalendarService.load() }
  }

  private func upcoming(_ daysLeft: Int, _ start: Date) -> some View {
    Button {
      Haptics.impact(.light)
      onImsakiye()
    } label: {
      BannerRow(icon: "moon-outline", iconColor: tokens.accent, iconBackground: tokens.isDark ? Accent.s900 : Accent.s50) {
        Text(daysLeft == 1 ? t("ramadan.upcoming.tomorrow") : t("ramadan.upcoming.title", ["days": daysLeft]))
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Text(t("ramadan.upcoming.subtitle", ["date": start.formatted(Date.FormatStyle.dateTime.day().month(.wide).locale(Localizer.shared.locale))]))
          .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).padding(.top, 1.75)
      } trailing: {
        Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
      }
    }
    .buttonStyle(PressableStyle())
  }
}

/// Ana sayfa hatim planı kartı: yalnız plan varken ve girişliyken.
struct HatimPlanCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  let onOpen: () -> Void

  var body: some View {
    if HatimPlanStore.shared.plan != nil, AuthStore.shared.isAuthenticated, RamadanMode.shared.isOn() {
      Card {
        Button {
          Haptics.impact(.light)
          onOpen()
        } label: {
          HStack(spacing: 10.5) {
            Ionicon("book-outline", size: 20, color: tokens.accent)
              .frame(width: 35, height: 35)
              .background(tokens.isDark ? Accent.s900 : Accent.s50, in: .circle)
            VStack(alignment: .leading, spacing: 1.75) {
              Text(t("hatim.card.title")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
              Text(subtitle).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
            }
            Spacer(minLength: 0)
            Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
          }
        }
        .buttonStyle(PressableStyle())
        if let p = HatimPlanStore.shared.progress(), !p.finished, !p.overdue {
          HatimBar(value: Double(p.todayRead) / Double(max(1, p.dailyTarget)))
            .padding(.top, 12.25)
          AppButton(title: t(p.todayDone ? "hatim.card.logMore" : "hatim.card.log"), variant: p.todayDone ? .outline : .primary) {
            Haptics.impact(.light)
            if let url = URL(string: "salah://tracker/quran") { openURL(url) }
          }
          .padding(.top, 12.25)
        }
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 14)
      .task { if InsightsStore.shared.quran == nil { await InsightsStore.shared.fetchAll() } }
    }
  }

  private var subtitle: String {
    guard let p = HatimPlanStore.shared.progress() else { return t("common.loading") }
    if p.finished { return t("hatim.card.finished") }
    if p.overdue { return t("hatim.card.overdue") }
    return t("hatim.card.today", ["read": p.todayRead, "target": p.dailyTarget, "days": p.daysLeft])
  }
}

private struct HatimBar: View {
  @Environment(\.tokens) private var tokens
  let value: Double

  var body: some View {
    Capsule().fill(tokens.fill).frame(height: 6)
      .overlay(alignment: .leading) {
        GeometryReader { geo in
          Capsule().fill(tokens.accent).frame(width: geo.size.width * min(1, max(0, value)))
        }
      }
      .clipShape(.capsule)
      .accessibilityHidden(true)
  }
}

/// Ramazan penceresi ve durumu; Debug önizlemesinde `-SalahDebugRamadan` ile kurgusal tarih.
@MainActor
enum RamadanSchedule {
  static func window(_ religious: ReligiousCalendar, now: Date = Date(), calendar: Calendar = PrayerZone.calendar) -> RamadanWindow {
    #if DEBUG
    if let preview = DebugLaunch.ramadan {
      let today = calendar.startOfDay(for: now)
      let offset = preview == "upcoming" ? 12 : preview == "last" ? -28 : -4
      let start = calendar.date(byAdding: .day, value: offset, to: today)!
      return .init(hijriYear: 9999, start: start, last: calendar.date(byAdding: .day, value: 28, to: start)!, days: 29)
    }
    #endif
    let real = RamadanPlan.window(religious, now: now, calendar: calendar)
    return RamadanPlan.usesPreview(admin: RamadanMode.shared.isAdmin, real: real, now: now, calendar: calendar)
      ? RamadanPlan.previewWindow(now: now, calendar: calendar) : real
  }

  /// Mod açıksa son on gece bildirimi. Önizlemede de gerçek takvime bakar: kurgusal geceye bildirim kurulmaz.
  static func nightsReminder(now: Date = Date(), calendar: Calendar = PrayerZone.calendar) -> RamadanNightsReminder? {
    guard RamadanMode.shared.isOn(now: now, calendar: calendar) else { return nil }
    let real = RamadanPlan.window(ReligiousCalendarService.cached(), now: now, calendar: calendar)
    return .init(nights: RamadanPlan.lastNights(real, calendar: calendar), kadir: RamadanPlan.kadirDate(real, calendar: calendar))
  }

  /// Ramazan'da Dinamik Ada çizelgesi (ilk öğe şu anki pencere); mod kapalı ya da gün dışındaysa nil.
  /// İmsak-ikindi normal vakitler, ikindide İftar sayacı, akşamda normal Akşam, yatsıda Sahur sayacı.
  static func liveTimeline(today: PrayerTimes, completed: [String] = [], now: Date = Date(), calendar: Calendar = PrayerZone.calendar) -> [(at: Date, window: PrayerWindow)]? {
    guard RamadanMode.shared.isOn(now: now, calendar: calendar) else { return nil }
    let w = window(ReligiousCalendarService.cached(), now: now, calendar: calendar)
    let days = PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId)
    var steps = RamadanLiveTimeline.build(w, completed: completed, now: now, calendar: calendar) { day in
      calendar.isDate(day, inSameDayAs: now) ? today : days.first { $0.localDay == day }?.times
    }
    guard !steps.isEmpty else { return nil }
    #if DEBUG
    if let forced = UserDefaults.standard.string(forKey: "SalahDebugLive") {
      let iftar = forced == "iftar"
      steps[0].window = PrayerWindow(mode: .upcoming, prayerName: iftar ? "İftar" : "Sahur", start: nil, end: steps[0].window.end, nextPrayer: iftar ? "Akşam" : "Sabah")
    }
    #endif
    return steps
  }

  static func phase(_ window: RamadanWindow, now: Date = Date(), today: PrayerTimes?, calendar: Calendar = PrayerZone.calendar) -> RamadanPhase {
    if RamadanMode.shared.isForcedOff { return .none }
    let next = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: now) ?? now)
    let tomorrow = PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId).first { $0.localDay == next }?.times
    return RamadanPlan.phase(window, now: now, today: today, tomorrow: tomorrow ?? today, calendar: calendar)
  }
}

/// Ramazan günü Dinamik Ada penceresi (saf hesap): normal vakit penceresini ikindi girişinde İftar,
/// yatsı girişinde (ertesi gün de Ramazan ise) Sahur sayacına çevirir.
nonisolated enum RamadanLiveTimeline {
  static func iftar(until end: Date) -> PrayerWindow { PrayerWindow(mode: .upcoming, prayerName: "İftar", start: nil, end: end, nextPrayer: "Akşam") }
  static func sahur(until end: Date) -> PrayerWindow { PrayerWindow(mode: .upcoming, prayerName: "Sahur", start: nil, end: end, nextPrayer: "Sabah") }

  /// `w`, `begin` anında başlayan normal pencere.
  static func convert(_ w: PrayerWindow, begin: Date, window: RamadanWindow, calendar: Calendar, times: (Date) -> PrayerTimes?) -> PrayerWindow {
    func inRamadan(_ d: Date) -> Bool { d >= window.start && d <= window.last }
    let endDay = calendar.startOfDay(for: w.end)
    guard inRamadan(endDay), let t = times(endDay) else { return w }
    if abs(w.end.timeIntervalSince(timeOn(t.aksam, endDay))) < 1, begin >= timeOn(t.ikindi, endDay).addingTimeInterval(-1) {
      return iftar(until: w.end)
    }
    if abs(w.end.timeIntervalSince(timeOn(t.imsak, endDay))) < 1, let prev = calendar.date(byAdding: .day, value: -1, to: endDay), inRamadan(prev),
       begin >= timeOn((times(prev) ?? t).yatsi, prev).addingTimeInterval(-1) {
      return sahur(until: w.end)
    }
    return w
  }

  /// Şimdiki pencere ve sonraki geçişler (`horizon` içinde). `times` gün başlangıcından vakitleri verir.
  static func build(_ window: RamadanWindow, completed: [String], now: Date, calendar: Calendar, horizon: TimeInterval = 40 * 3600, times: (Date) -> PrayerTimes?) -> [(at: Date, window: PrayerWindow)] {
    let today = calendar.startOfDay(for: now)
    guard let todayTimes = times(today) else { return [] }
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today).flatMap(times)
    let imsakToday = timeOn(todayTimes.imsak, now)
    let dayEnd = now < imsakToday ? imsakToday : timeOn((tomorrow ?? todayTimes).imsak, now, dayOffset: 1)
    func normal(_ at: Date) -> PrayerWindow {
      let day = calendar.startOfDay(for: at)
      let dayTimes = times(day) ?? todayTimes
      let next = calendar.date(byAdding: .day, value: 1, to: day).flatMap(times)
      return PrayerWindow.compute(dayTimes, completed: at < dayEnd ? completed : [], now: at, tomorrow: next)
    }
    var w = normal(now)
    var out: [(at: Date, window: PrayerWindow)] = [(now, convert(w, begin: now, window: window, calendar: calendar, times: times))]
    let limit = now.addingTimeInterval(horizon)
    for _ in 0..<14 where w.end <= limit {
      let next = normal(w.end.addingTimeInterval(1))
      guard next.end > w.end else { break }
      out.append((w.end, convert(next, begin: w.end, window: window, calendar: calendar, times: times)))
      w = next
    }
    return out
  }
}
