import SwiftUI

extension SettingsView {
  /// Namaz bildirimleri alt sayfası: vakit bildirimi, ezan, sessiz mod ve test.
  @ViewBuilder
  var prayerNotificationSections: some View {
    let store = NotificationStore.shared
    let prefs = store.preferences
    SectionLabel(t("settings.notifications.section")).padding(.leading, 10.5)
    group {
      row("notifications-outline", t("settings.notifications.prayer"), sub: t("settings.notifications.prayerSub"), last: !prefs.enabled,
          toggle: Binding(get: { store.preferences.enabled }, set: { value in
            guard !requestingNotifications else { return }
            Haptics.impact(.light)
            requestingNotifications = true
            Task {
              let enabled = await store.setEnabled(value)
              requestingNotifications = false
              if !enabled { AppAlert.warning(t("settings.location.permission"), t("settings.notifications.permissionMessage")) }
            }
          }))
      if prefs.enabled {
        VStack(alignment: .leading, spacing: 10.5) {
          optionLabel("settings.notifications.when")
          FlowLayout {
            ForEach([0, 5, 10, 15, 30], id: \.self) { offset in
              selectionChip(offset == 0 ? t("settings.notifications.atTime") : t("settings.notifications.minutesBefore", ["min": offset]),
                selected: prefs.offsets.first == offset, radio: true) {
                  store.update { $0.offsets = [offset] }
                }
            }
          }
          optionLabel("settings.notifications.whichPrayers")
          prayerChips(adhan: false)
        }
        .padding(.horizontal, 14).padding(.vertical, 10.5)
        row("phone-portrait-outline", t("settings.vibrate.title"), sub: t("settings.vibrate.sub"), last: true,
            toggle: preferenceBinding(\.vibrateOnly))
      }
    }
    .id("notifications")

    SectionLabel(t("settings.adhan.section")).padding(.leading, 10.5)
    group {
      row("volume-high-outline", t("settings.adhan.title"), sub: t("settings.adhan.foregroundHint"))
      VStack(alignment: .leading, spacing: 7) {
        optionLabel("settings.adhan.which")
        prayerChips(adhan: true)
      }.padding(.horizontal, 14).padding(.vertical, 10.5)
        .disabled(prefs.enabled && prefs.vibrateOnly).opacity(prefs.enabled && prefs.vibrateOnly ? 0.4 : 1)
      if AuthStore.shared.user?.roles?.contains("admin") == true {
        row("flask-outline", t("settings.adhan.test"), sub: t("settings.adhan.testSub"), chevron: true, last: true) { testAdhan() }
      }
    }
    .id("adhan")
    SectionLabel(t("settings.mute.title")).padding(.leading, 10.5)
    group {
      TimelineView(.periodic(from: .now, by: 60)) { context in
        if let until = prefs.muteUntil, until > context.date {
          row("notifications-off-outline", t("settings.mute.activeLabel", ["time": muteRemaining(until, now: context.date)]),
              sub: t("settings.mute.resumesAt", ["date": until.formatted(.dateTime.year().month(.abbreviated).day().locale(Localizer.shared.locale)) + " " + clockText(until)]))
          row("close-circle-outline", t("settings.mute.turnOff"), sub: t("settings.mute.turnOffSub"), chevron: true, last: true) {
            store.unmute()
            Toast.success(t("mute.enabled"), t("mute.enabledMessage"))
          }
        } else {
          row("moon-outline", t("settings.mute.mute"), sub: t("settings.mute.muteSub"), chevron: true, last: true) { chooseMute() }
        }
      }
    }
    .id("mute")

    if prefs.enabled {
      group {
        row("flask-outline", t("settings.notifications.test"), sub: t("settings.notifications.testSub"), chevron: true, last: true) {
          Task {
            let sent = await store.sendTest()
            let summary = await store.summary()
            let detail = t("settings.notifications.scheduledDetail", ["total": summary.total, "prayer": summary.prayer, "other": summary.other])
            if sent {
              AppAlert.success(t("settings.notifications.testSent"), t("settings.notifications.testSentMessage", ["detail": detail]))
            } else {
              AppAlert.info(t("settings.notifications.scheduled"), detail)
            }
          }
        }
      }
    }
  }

  /// Hatırlatmalar alt sayfası: ayet ve hadis, kandil ve cuma, zikirler, Kur'an Öğren, nafile oruç.
  @ViewBuilder
  var reminderSections: some View {
    let store = NotificationStore.shared
    let prefs = store.preferences
    SectionLabel(t("settings.inspiration.section")).padding(.leading, 10.5)
    group {
      row("book-outline", t("settings.inspiration.section"), sub: t("settings.inspiration.sub"), last: !prefs.inspiration,
          toggle: preferenceBinding(\.inspiration))
      if prefs.inspiration {
        VStack(alignment: .leading, spacing: 7) {
          optionLabel("settings.inspiration.topics")
          FlowLayout {
            ForEach(TopicCatalog.all) { topic in
              let selected = prefs.inspirationTopics.contains(topic.id)
              selectionChip(topic.title, selected: selected) { toggleInspirationTopic(topic.id) }
            }
          }
          Text(t("settings.inspiration.topicsSub")).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle).lineSpacing(5)
        }.padding(.horizontal, 14).padding(.vertical, 10.5).frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .leading, spacing: 7) {
          optionLabel("settings.inspiration.frequency")
          FlowLayout {
            ForEach(InspirationFrequency.allCases, id: \.self) { frequency in
              selectionChip(t(frequency.labelKey), selected: prefs.inspirationFrequency == frequency, radio: true) {
                store.update { $0.inspirationFrequency = frequency }
              }
            }
          }
        }.padding(.horizontal, 14).padding(.vertical, 10.5).frame(maxWidth: .infinity, alignment: .leading)
        HStack(alignment: .top, spacing: 7) {
          Ionicon("information-circle-outline", size: 16, color: tokens.inkSubtle)
          Text(t("settings.inspiration.info")).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle).lineSpacing(5)
        }.padding(.horizontal, 14).padding(.vertical, 10.5)
      }
    }
    SectionLabel(t("settings.holidays.section")).padding(.leading, 10.5)
    group {
      row("moon-outline", t("settings.holidays.title"), sub: t("settings.holidays.sub"), toggle: preferenceBinding(\.religiousDays))
      row("book-outline", t("settings.holidays.friday"), sub: t("settings.holidays.fridaySub"), toggle: preferenceBinding(\.friday))
      if AuthStore.shared.isAuthenticated {
        row("alarm-outline", t("settings.notifications.missed"), sub: t("settings.notifications.missedSub"), toggle: preferenceBinding(\.missed))
      }
      row("megaphone-outline", t("settings.notifications.announcements"), sub: t("settings.notifications.announcementsSub"), last: true,
          toggle: Binding(get: { PushStore.shared.enabled }, set: { value in
            Haptics.impact(.medium)
            PushStore.shared.setEnabled(value)
          }))
    }
    .id("announcements")
    if AppControlStore.shared.isOn("ezkar") {
      SectionLabel(t("ezkar.settingsSection")).padding(.leading, 10.5)
      group {
        row("sunny-outline", t("ezkar.settingsMorning"), sub: t("ezkar.settingsMorningSub"), toggle: reminderBinding(\.ezkarMorning))
        row("moon-outline", t("ezkar.settingsEvening"), sub: t("ezkar.settingsEveningSub"), last: true, toggle: reminderBinding(\.ezkarEvening))
      }
      .id("ezkar")
    }
    if AppControlStore.shared.isOn("learn") {
      SectionLabel(t("learn.settingsSection")).padding(.leading, 10.5)
      group {
        row("bulb-outline", t("learn.settingsReminder"), sub: t("learn.settingsReminderSub"), last: !prefs.learn.enabled, toggle: reminderBinding(\.learn.enabled))
        if prefs.learn.enabled {
          LearnReminderTimeRow(time: Binding(get: { LearnReminderTime.date(NotificationStore.shared.preferences.learn) }, set: { time in
            NotificationStore.shared.update { $0.learn = LearnReminderTime.reminder(enabled: $0.learn.enabled, time: time) }
          }))
        }
      }
      .id("learn")
    }
    SectionLabel(t("nafile.title")).padding(.leading, 10.5)
    group {
      row("calendar-outline", t("nafile.reminder"), sub: t("nafile.reminderSub"), last: !prefs.fasting, toggle: reminderBinding(\.fasting))
      if prefs.fasting {
        VStack(alignment: .leading, spacing: 7) {
          optionLabel("nafile.days")
          FlowLayout {
            ForEach(FastingGroup.allCases, id: \.self) { group in
              selectionChip(t(group.labelKey), selected: prefs.fastingGroups.contains(group)) {
                NotificationStore.shared.update {
                  if $0.fastingGroups.contains(group) { $0.fastingGroups.remove(group) } else { $0.fastingGroups.insert(group) }
                }
              }
            }
          }
        }.padding(.horizontal, 14).padding(.vertical, 10.5).frame(maxWidth: .infinity, alignment: .leading)
        row("alarm-outline", t("nafile.suhoor"), sub: t("nafile.suhoorSub"), toggle: preferenceBinding(\.fastingSuhoor))
        HStack(alignment: .top, spacing: 7) {
          Ionicon("information-circle-outline", size: 16, color: tokens.inkSubtle)
          Text(t("nafile.info")).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle).lineSpacing(5)
        }.padding(.horizontal, 14).padding(.vertical, 10.5)
      }
    }
    .id("nafile")
  }

  private func optionLabel(_ key: String) -> some View {
    Text(t(key)).font(.system(size: 10.5, weight: .bold)).foregroundStyle(tokens.inkSubtle)
  }

  private func prayerChips(adhan: Bool) -> some View {
    let p = NotificationStore.shared.preferences
    return FlowLayout {
      // Güneş vaktinde ezan okunmaz.
      ForEach(NotificationPreferences.prayers.filter { !adhan || $0 != "gunes" }, id: \.self) { key in
        let selected = (adhan ? p.adhanEnabled[key] : p.prayerEnabled[key]) == true
        selectionChip(prayerLabel(key), selected: selected, gold: adhan) {
          NotificationStore.shared.update {
            if adhan { $0.adhanEnabled[key] = !($0.adhanEnabled[key] ?? false) }
            else { $0.prayerEnabled[key] = !($0.prayerEnabled[key] ?? false) }
          }
          // Ezan vakit bildirimiyle çalar: bildirimler kapalıysa ezanı açmak onları da açar (izin istenir).
          if adhan && !selected && !NotificationStore.shared.preferences.enabled {
            Task {
              if await !NotificationStore.shared.setEnabled(true) {
                AppAlert.warning(t("settings.location.permission"), t("settings.notifications.permissionMessage"))
              }
            }
          }
        }
      }
    }
  }

  private func selectionChip(_ title: String, selected: Bool, radio: Bool = false, gold: Bool = false, action: @escaping () -> Void) -> some View {
    let color = gold ? tokens.gold : tokens.accent
    return Button {
      Haptics.impact(.light)
      action()
    } label: {
      HStack(spacing: 5.25) {
        Ionicon(radio ? (selected ? "radio-button-on" : "radio-button-off") : (selected ? "checkmark-circle" : "ellipse-outline"), size: 14, color: selected ? color : tokens.inkSubtle)
        Text(title).font(.system(size: 10.5, weight: .bold)).foregroundStyle(selected ? color : tokens.inkSubtle)
      }
      .padding(.horizontal, 10.5).padding(.vertical, 7)
      .background(selected ? color.opacity(0.12) : tokens.fill, in: .rect(cornerRadius: 10.5))
      .overlay(RoundedRectangle(cornerRadius: 10.5).stroke(selected ? color : .clear, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func toggleInspirationTopic(_ id: String) {
    NotificationStore.shared.update {
      if let index = $0.inspirationTopics.firstIndex(of: id) { $0.inspirationTopics.remove(at: index) } else { $0.inspirationTopics.append(id) }
    }
    // Widget'ın günlük içeriği yeni seçime göre yenilenir.
    Task {
      await WidgetSync.syncInspirationDay()
      await WidgetSync.syncVerses(force: true)
    }
  }

  private func preferenceBinding(_ keyPath: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
    Binding(get: { NotificationStore.shared.preferences[keyPath: keyPath] }, set: { value in
      Haptics.impact(.light)
      NotificationStore.shared.update { $0[keyPath: keyPath] = value }
    })
  }

  /// Zikir ve nafile oruç hatırlatmaları bildirim planına bağlıdır: açılırken bildirimler kapalıysa izin istenip açılır.
  private func reminderBinding(_ keyPath: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
    Binding(get: { NotificationStore.shared.preferences[keyPath: keyPath] }, set: { value in
      Haptics.impact(.light)
      NotificationStore.shared.update { $0[keyPath: keyPath] = value }
      guard value, !NotificationStore.shared.preferences.enabled else { return }
      Task {
        if await !NotificationStore.shared.setEnabled(true) {
          AppAlert.warning(t("settings.location.permission"), t("settings.notifications.permissionMessage"))
        }
      }
    })
  }

  private func chooseMute() {
    func mute(_ minutes: Int) {
      NotificationStore.shared.mute(minutes: minutes)
      Haptics.notify(.success)
      if let until = NotificationStore.shared.preferences.muteUntil {
        Toast.success(t("settings.mute.muted"), t("settings.mute.mutedMessage", ["time": muteRemaining(until)]))
      }
    }
    let now = Date(), cal = Calendar.current
    let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
    AppAlert.show(.info, t("settings.mute.title"), t("settings.mute.question"), buttons: [
      .init(text: t("settings.mute.15m")) { mute(15) },
      .init(text: t("settings.mute.1h")) { mute(60) },
      .init(text: t("settings.mute.3h")) { mute(180) },
      .init(text: t("settings.mute.endOfDay")) { mute(max(1, Int(ceil(end.timeIntervalSince(now) / 60)))) },
      .init(text: t("common.cancel"), style: .cancel),
    ])
  }

  private func testAdhan() {
    let buttons: [AppAlert.Button] = NotificationPreferences.prayers.filter { $0 != "gunes" }.map { key in
      .init(text: prayerLabel(key)) { _ = AdhanPlayer.shared.play(key, test: true) }
    }
    AppAlert.show(.info, t("settings.adhan.testTitle"), t("settings.adhan.testQuestion"), buttons: buttons + [
      .init(text: t("settings.adhan.stop"), style: .cancel) { AdhanPlayer.shared.stop() },
      .init(text: t("common.cancel"), style: .cancel),
    ])
  }
}

struct NoticeHistorySheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""
  @State private var filter = 0
  private let history = NoticeHistory.shared
  private let labels = ["noticeLog.all", "prayerLock.prayers", "settings.pages.reminders", "settings.notifications.announcements"]
  private let icons = ["time-outline", "notifications-outline", "calendar-outline", "megaphone-outline"]

  private var visible: [NoticeEntry] {
    let locale = Localizer.shared.locale
    let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: locale)
    return history.entries.filter { item in
      (filter == 0 || filter == item.group) &&
        (phrase.isEmpty || [item.title, item.body, item.subtitle].contains { $0.lowercased(with: locale).contains(phrase) })
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Text(t("noticeLog.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Spacer()
        if !history.entries.isEmpty {
          CircleIconButton(icon: "trash-outline", color: tokens.danger, accessibilityLabel: t("noticeLog.clear")) {
            AppAlert.confirm(t("noticeLog.clear"), t("noticeLog.confirm"), confirmText: t("common.delete"), destructive: true) {
              history.clear()
              query = ""
              filter = 0
            }
          }
        }
        CircleIconButton(icon: "close", accessibilityLabel: t("common.close")) { dismiss() }
      }
      Text(t("noticeLog.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      if !history.entries.isEmpty {
        AppSearchField(text: $query, placeholder: t("noticeLog.search"), clearLabel: t("quran.clearSearch"))
        ScrollView(.horizontal) {
          HStack(spacing: 7) {
            ForEach(labels.indices, id: \.self) { index in
              Chip(title: t(labels[index]), selected: index == filter) { filter = index }
            }
          }
        }.scrollIndicators(.hidden)
      }
      ScrollView {
        let items = visible
        LazyVStack(spacing: 10) {
          if items.isEmpty {
            VStack(spacing: 12) {
              Ionicon(history.entries.isEmpty ? "notifications-outline" : "search-outline", size: 28, color: tokens.accent)
              Text(t(history.entries.isEmpty ? "noticeLog.empty" : "quranLibrary.empty")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary)
            }.frame(maxWidth: .infinity).padding(30).appPanel(tokens)
          }
          ForEach(items) { item in
            VStack(alignment: .leading, spacing: 7) {
              HStack(spacing: 7) {
                Ionicon(icons[item.group], size: 16, color: tokens.accent)
                Text(item.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Localizer.shared.locale)) + " " + clockText(item.date)).font(.system(size: 12)).foregroundStyle(tokens.accent)
              }
              if !item.title.isEmpty { Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary) }
              if !item.body.isEmpty { Text(item.body).font(.system(size: 14)).lineSpacing(5).foregroundStyle(tokens.textPrimary) }
              if !item.subtitle.isEmpty { Text(item.subtitle).font(.system(size: 12)).foregroundStyle(tokens.textSecondary) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).appPanel(tokens)
          }
        }.padding(.bottom, 20)
      }.id("\(filter)|\(query)").scrollDismissesKeyboard(.interactively)
    }.padding(.horizontal, 16).padding(.top, 20).learnBackground()
      .task { await history.refresh() }
  }
}
