import SwiftUI

/// Ramazan dışı oruç: bugün, ay takvimi, kaza sayacı ve yaklaşan günler.
struct FastingView: View {
  @Environment(\.tokens) private var tokens
  @State private var religious = ReligiousCalendarService.cached()
  @State private var today: PrayerDay?
  @State private var type = "nafile"
  /// Bu aya göre geri gidilen ay sayısı.
  @State private var monthsBack = 0

  private var store: FastStore { .shared }
  private var calendar: Calendar { PrayerZone.deviceCalendar }

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("activities.fasting.label"))
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          todayCard
          monthCard
          kazaRow
          upcoming
          ramadanRow
        }
        .padding(16).padding(.bottom, 84)
      }
      .scrollIndicators(.hidden)
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    .task {
      religious = await ReligiousCalendarService.load()
      today = await PrayerTimesService.today(districtId: Locations.selectedDistrictId)
    }
    .task {
      await RamadanStore.shared.sync(force: true)
      await store.refresh()
    }
  }

  // MARK: - Bugün

  private var todayCard: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let key = localDateString(context.date)
      if FastStore.ramadanDays(religious, now: context.date)?.contains(key) == true {
        linkRow(icon: "moon-outline", title: t("ramadan.journal.title")) { HomeNavigation.shared.path.append(.fastJournal) }
      } else if store.entry(key) != nil || !isExcluded(key) {
        Card { todayContent(key, now: context.date) }
      }
    }
  }

  private func isExcluded(_ key: String) -> Bool { FastStore.state(key, religious: religious) == .excluded }

  private var typePicker: some View {
    HStack(spacing: 8) {
      typeButton("nafile")
      typeButton("kaza")
    }
    .padding(.top, 12.25)
  }

  @ViewBuilder
  private func todayContent(_ key: String, now: Date) -> some View {
    let entry = store.entry(key)
    let excluded = isExcluded(key)
    if let entry {
      Text(t("tracker.fasting.\(entry.type)")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
      if let span = FastingClock(today?.times, now: now) {
        if now >= span.aksam {
          Text(t("fasting.done")).font(.system(size: 15)).foregroundStyle(tokens.accent).padding(.top, 7)
        } else if now >= span.imsak {
          Text(t("ramadan.untilIftar")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).padding(.top, 10.5)
          Text(FastingClock.remaining(span.aksam, now: now)).font(.system(size: 34, weight: .light)).foregroundStyle(tokens.textPrimary)
            .tabularNumbers().environment(\.layoutDirection, .leftToRight)
        }
        Text("\(t("ramadan.iftar")) \(placeClockText(span.aksam))").font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          .tabularNumbers().padding(.top, 3.5)
      }
    } else {
      Text(t("fasting.today")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
      if !excluded { typePicker }
    }
    if entry != nil || !excluded {
      let fasted = entry != nil
      Button {
        Haptics.impact(.medium)
        Task { if fasted { await store.clear(key) } else { await store.set(key, type: type) } }
      } label: {
        HStack(spacing: 7) {
          Ionicon(fasted ? "checkmark-circle" : "ellipse-outline", size: 18, color: fasted ? tokens.onAccent : tokens.accent)
          Text(t(fasted ? "ramadan.fasted" : "ramadan.fastToday")).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(fasted ? tokens.onAccent : tokens.textPrimary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 13)
        .background(fasted ? tokens.accentFill : tokens.accentSoft, in: .capsule)
      }
      .buttonStyle(PressableStyle())
      .padding(.top, 12.25)
      if (entry?.type ?? type) == "kaza" {
        Text(t("fasting.kazaHint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).padding(.top, 8)
      }
    }
  }

  private func typeButton(_ value: String) -> some View {
    let selected = type == value
    return Button {
      Haptics.impact(.light)
      type = value
    } label: {
      Text(t("tracker.fasting.\(value)")).font(.system(size: 14, weight: .semibold))
        .foregroundStyle(selected ? tokens.onAccent : tokens.textPrimary)
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(selected ? tokens.accentFill : .clear, in: .capsule)
        .overlay(Capsule().stroke(selected ? .clear : tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  // MARK: - Takvim

  private var monthCard: some View {
    let now = Date()
    let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
    let month = calendar.date(byAdding: .month, value: -monthsBack, to: first) ?? first
    let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
    let dates = (0..<length).compactMap { calendar.date(byAdding: .day, value: $0, to: month) }
    // Pazartesi başlangıçlı hafta.
    let lead = (calendar.component(.weekday, from: month) + 5) % 7
    let cells: [Date?] = Array(repeating: nil, count: lead) + dates.map { Optional($0) }
    let rows = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    let ramadan = FastStore.ramadanDays(religious)
    let marks = dates.map { mark(localDateString($0), ramadan: ramadan) }
    let fasted = zip(dates, marks).filter { $0.1.fasted }.map { localDateString($0.0) }
    let names = Localizer.shared.list("common.weekdaysShort")
    return Card {
      HStack {
        monthButton("chevron-back", label: "calendar.prevMonth", step: 1, enabled: monthsBack < 12)
        Text(HijriCalendarText.gregorian(month, template: "MMMMyyyy", calendar: calendar))
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).frame(maxWidth: .infinity)
        monthButton("chevron-forward", label: "calendar.nextMonth", step: -1, enabled: monthsBack > 0)
      }
      HStack(spacing: 0) {
        ForEach(0..<7, id: \.self) { index in
          Text(names.indices.contains(index) ? names[index] : "")
            .font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.inkFaint).frame(maxWidth: .infinity)
        }
      }
      .padding(.top, 8)
      VStack(spacing: 2) {
        ForEach(rows.indices, id: \.self) { r in
          HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { slot in
              Group {
                if slot < rows[r].count, let date = rows[r][slot] { dayCell(date, ramadan: ramadan) } else { Color.clear.frame(height: 44) }
              }
              .frame(maxWidth: .infinity)
            }
          }
        }
      }
      .padding(.top, 4)
      Text(t("fasting.monthCount", ["count": FastPlan.count(fasted, month: String(localDateString(month).prefix(7)))]))
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers().padding(.top, 10.5)
      Text(t("fasting.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).padding(.top, 3.5)
      // Bugün kartında seçim görünmüyorsa geçmiş günlerin türü buradan seçilir.
      if store.entry(localDateString()) != nil || isExcluded(localDateString()) { typePicker }
    }
  }

  private func monthButton(_ icon: String, label: String, step: Int, enabled: Bool) -> some View {
    Button {
      Haptics.impact(.light)
      monthsBack += step
    } label: {
      Ionicon(dirIcon(icon), size: 18, color: tokens.inkMuted)
        .frame(width: 44, height: 44).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.3)
    .accessibilityLabel(t(label))
  }

  private func mark(_ day: String, ramadan: ClosedRange<String>?) -> (fasted: Bool, kaza: Bool) {
    if ramadan?.contains(day) == true, day <= localDateString() {
      return (RamadanStore.shared.isFasted(day, hijriYear: ramadanYear), false)
    }
    let entry = store.entry(day)
    return (entry != nil, entry?.type == "kaza")
  }

  private var ramadanYear: Int { RamadanSchedule.window(religious).hijriYear }

  private func dayCell(_ date: Date, ramadan: ClosedRange<String>?) -> some View {
    let key = localDateString(date)
    let todayKey = localDateString()
    let state = FastPlan.state(day: key, today: todayKey, ramadan: ramadan, hijri: religious.hijri(date))
    let mark = mark(key, ramadan: ramadan)
    let isToday = key == todayKey
    // Hariç güne formdan girilmiş kayıt yine kaldırılabilir.
    let enabled = state == .open || state == .ramadan || (state == .excluded && mark.fasted)
    let status = mark.fasted
      ? [t("ramadan.journal.fasted"), mark.kaza ? t("tracker.fasting.kaza") : nil].compactMap { $0 }.joined(separator: ", ")
      : state == .future ? t("ramadan.journal.upcoming") : isToday ? t("ramadan.journal.today") : state == .ramadan ? t("ramadan.journal.missed") : nil
    return Button {
      Haptics.impact(.medium)
      Task {
        if state == .ramadan { await RamadanStore.shared.toggle(key, hijriYear: ramadanYear) }
        else if mark.fasted { await store.clear(key) }
        else { await store.set(key, type: type) }
      }
    } label: {
      VStack(spacing: 2) {
        Text("\(calendar.component(.day, from: date))").font(.system(size: 13, weight: isToday ? .bold : .regular))
          .foregroundStyle(mark.fasted ? tokens.onAccent : tokens.textPrimary).tabularNumbers()
          .frame(width: 32, height: 32)
          .background(mark.fasted ? tokens.accentFill : .clear, in: .circle)
          .overlay { if isToday { Circle().stroke(tokens.accent, lineWidth: 1.5).padding(-2.5) } }
        Circle().fill(mark.kaza ? tokens.gold : .clear).frame(width: 5, height: 5)
      }
      .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.35)
    .accessibilityLabel([HijriCalendarText.gregorian(date, template: "dMMMMyyyy", calendar: calendar), status].compactMap { $0 }.joined(separator: ", "))
    .accessibilityAddTraits(mark.fasted ? .isSelected : [])
  }

  // MARK: - Kaza, yaklaşan günler, Ramazan

  private var kazaRow: some View {
    HStack(spacing: 0) {
      Text(t("ramadan.journal.kaza")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
      Spacer(minLength: 8)
      stepper("remove", t("ramadan.journal.kazaRemove"), -1)
      Text(t("ramadan.journal.kazaCount", ["count": RamadanStore.shared.ledger.kaza]))
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers().padding(.horizontal, 10)
      stepper("add", t("ramadan.journal.kazaAdd"), 1)
    }
    .padding(.horizontal, 16).padding(.vertical, 7)
    .appPanel(tokens)
  }

  private func stepper(_ icon: String, _ label: String, _ delta: Int) -> some View {
    Button {
      Haptics.impact(.light)
      Task { await RamadanStore.shared.addKaza(delta) }
    } label: {
      Ionicon(icon, size: 17, color: tokens.accent)
        .frame(width: 32, height: 32).background(tokens.accentSoft, in: .circle)
        .frame(width: 44, height: 44).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(label)
  }

  private var upcoming: some View {
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    let days = FastingReminder.fastingDays(
      from: tomorrow, days: 45, hijri: { religious.hijri($0) }, enabled: Set(FastingGroup.allCases)
    ).prefix(5)
    return VStack(alignment: .leading, spacing: 7) {
      SectionLabel(t("fasting.upcoming"))
      Card {
        ForEach(Array(days), id: \.date) { day in
          HStack(spacing: 10.5) {
            Text(HijriCalendarText.gregorian(day.date, template: "EEEEdMMMM", calendar: calendar))
              .font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
            Spacer(minLength: 0)
            Text(t(group(day.kind).labelKey)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
              .multilineTextAlignment(.trailing)
          }
          .padding(.vertical, 7)
          .accessibilityElement(children: .combine)
        }
      }
      linkRow(icon: "time-outline", title: t("fasting.reminders")) { HomeNavigation.shared.path.append(.settingsReminders) }
    }
  }

  private func group(_ kind: FastingKind) -> FastingGroup {
    switch kind {
    case .arafah: .arafah
    case .ashura: .ashura
    case .ayyamBid: .ayyamBid
    case .monday, .thursday: .weekly
    }
  }

  @ViewBuilder
  private var ramadanRow: some View {
    let zone = PrayerZone.calendar
    let window = RamadanPlan.window(religious, now: Date(), calendar: zone)
    let left = zone.dateComponents([.day], from: zone.startOfDay(for: Date()), to: window.start).day ?? 0
    if AppControlStore.shared.isOn("ramadan"), left > 0 {
      let title = left == 1 ? t("ramadan.upcoming.tomorrow") : t("ramadan.upcoming.title", ["days": left])
      // İmsakiye, ana sayfa kartındaki kuralla açılır (Ramazan'a 30 gün kala ya da yönetici).
      linkRow(icon: "moon-outline", title: title, action: RamadanMode.shared.isOn() ? { HomeNavigation.shared.path.append(.imsakiye) } : nil)
    }
  }

  private func linkRow(icon: String, title: String, action: (() -> Void)?) -> some View {
    Button {
      Haptics.impact(.light)
      action?()
    } label: {
      HStack(spacing: 10.5) {
        AppSeal(icon: icon, size: 35)
        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .frame(maxWidth: .infinity, alignment: .leading)
        if action != nil { Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle) }
      }
      .padding(14)
      .appPanel(tokens)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .allowsHitTesting(action != nil)
    .accessibilityRemoveTraits(action == nil ? .isButton : [])
  }
}

/// Bugünün imsak ve akşam anı.
struct FastingClock {
  var imsak: Date
  var aksam: Date

  init?(_ times: PrayerTimes?, now: Date) {
    let calendar = PrayerZone.calendar
    let day = calendar.startOfDay(for: now)
    guard let times, let imsak = NotificationPlan.clock(times["imsak"] ?? "", on: day, calendar: calendar),
      let aksam = NotificationPlan.clock(times["aksam"] ?? "", on: day, calendar: calendar), aksam > imsak
    else { return nil }
    self.imsak = imsak
    self.aksam = aksam
  }

  static func remaining(_ target: Date, now: Date) -> String {
    let s = max(0, Int(target.timeIntervalSince(now).rounded(.up)))
    return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
  }
}

/// Ana sayfa: yalnız bugün oruç işaretliyken, imsaktan itibaren.
struct FastingNowCard: View {
  @Environment(\.tokens) private var tokens
  let today: PrayerDay?
  let onOpen: () -> Void
  @State private var religious = ReligiousCalendarService.cached()

  var body: some View {
    let key = localDateString()
    if AppControlStore.shared.isOn("fasting"), FastStore.shared.entry(key) != nil {
      TimelineView(.periodic(from: .now, by: 1)) { context in
        if let span = FastingClock(today?.times, now: context.date), context.date >= span.imsak,
          FastStore.ramadanDays(religious, now: context.date)?.contains(key) != true {
          card(span, now: context.date)
        }
      }
    }
  }

  private func card(_ span: FastingClock, now: Date) -> some View {
    let done = now >= span.aksam
    return Button {
      Haptics.impact(.light)
      onOpen()
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 10.5) {
          AppSeal(icon: ActivityType.fasting.activitySymbol, size: 35)
          Text(t(done ? "fasting.done" : "ramadan.untilIftar")).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tokens.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
          if !done {
            Text(FastingClock.remaining(span.aksam, now: now)).font(.system(size: 17, weight: .semibold))
              .foregroundStyle(tokens.accent).tabularNumbers().environment(\.layoutDirection, .leftToRight)
          }
          Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
        }
        if !done {
          Text("\(t("ramadan.iftar")) \(placeClockText(span.aksam))").font(.system(size: 13))
            .foregroundStyle(tokens.textSecondary).tabularNumbers()
          Capsule().fill(tokens.accentSoft).frame(height: 4)
            .overlay(alignment: .leading) {
              GeometryReader { bar in
                Capsule().fill(tokens.accentFill)
                  .frame(width: bar.size.width * min(1, max(0, now.timeIntervalSince(span.imsak) / span.aksam.timeIntervalSince(span.imsak))))
              }
            }
            .accessibilityHidden(true)
        }
      }
      .padding(14)
      .appPanel(tokens)
    }
    .buttonStyle(PressableStyle())
    .padding(.horizontal, 14)
    .padding(.bottom, 14)
  }
}
