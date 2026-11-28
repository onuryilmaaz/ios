import SwiftUI

/// Kur'an sekmesindeki giriş kartı: başlık, bugünkü hedef ilerlemesi (ilk kez tanıtım metni), seri varsa altın alev.
struct LearnEntryCard: View {
  @Environment(\.tokens) private var tokens
  let onOpen: () -> Void

  var body: some View {
    let store = LearnProgressStore.shared
    let streak = store.streak.count
    Button { Haptics.impact(.light); onOpen() } label: {
      HStack(spacing: 10.5) {
        Ionicon("bulb-outline", size: 21, color: tokens.accent).frame(width: 42, height: 42).background(tokens.accentSoft, in: .circle)
        VStack(alignment: .leading, spacing: 1.75) {
          Text(t("learn.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(store.settings.onboarded ? t("learn.entryToday", ["done": store.todayMinutes, "goal": store.settings.goalMinutes]) : t("learn.entryNew"))
            .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if streak > 0 {
          HStack(spacing: 3.5) {
            Ionicon("flame", size: 16, color: tokens.gold)
            Text("\(streak)").font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.gold).tabularNumbers()
          }.accessibilityElement(children: .ignore).accessibilityLabel(t("learn.streakDays", ["count": streak]))
        }
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
      }
      .padding(17.5)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
  }
}

/// Kur'an Öğren ana ekranı: hedef halkası ve seri, tekrar zamanı, dört bölüm, kaynaklar.
struct LearnHubView: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var nav = QuranNavigation.shared
  @State private var settingsOpen = false
  @State private var onboardingPushed = false

  var body: some View {
    let progress = LearnProgressStore.shared
    _ = LearnProviders.shared.revision
    return VStack(spacing: 0) {
      StandardHeader(title: t("learn.title")) { menu }
      ScrollView {
        VStack(spacing: 14) {
          hero(progress)
          let due = LearnReviewStore.shared.dueCount
          if due > 0 { reviewCard(due) }
          ForEach(LearnSection.allCases.filter { AppControlStore.shared.isOn($0.module) }) { section in
            sectionCard(section, progress)
          }
          Button { Haptics.impact(.light); nav.path.append(.learnCredits) } label: {
            HStack(spacing: 7) {
              Text(t("learn.credits")).font(.system(size: 14, weight: .medium)).foregroundStyle(tokens.textSecondary)
              Ionicon(dirIcon("chevron-forward"), size: 14, color: tokens.inkSubtle)
            }.padding(.vertical, 10.5).frame(maxWidth: .infinity)
          }.buttonStyle(PressableStyle())
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $settingsOpen) {
      LearnSettingsSheet().environment(\.tokens, tokens).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .task {
      // İlk açılışta başlangıç sorusu bir kez (debug rotalarında kendiliğinden açılmaz).
      guard !onboardingPushed, !progress.settings.onboarded, DebugLaunch.learn == nil else { return }
      onboardingPushed = true
      nav.path.append(.learnOnboarding)
    }
    .onAppear {
      if progress.justCompletedToday { Haptics.notify(.success); progress.acknowledgeCompletion() }
    }
  }

  // MARK: - Menü

  private var menu: some View {
    Menu {
      Button { settingsOpen = true } label: { Label(t("learn.menuGoal"), systemImage: "target") }
      Button { settingsOpen = true } label: { Label(t("learn.menuReminder"), systemImage: "bell") }
      Button { nav.path.append(.learnOnboarding) } label: { Label(t("learn.menuRedo"), systemImage: "arrow.counterclockwise") }
      if ReciteModelStore.shared.isReady, AppControlStore.shared.reciteOn {
        Button(role: .destructive) { confirmDeleteModel() } label: { Label(t("learn.recite.deleteModel"), systemImage: "xmark.bin") }
      }
      Button(role: .destructive) { confirmReset() } label: { Label(t("learn.menuReset"), systemImage: "trash") }
    } label: {
      Ionicon("ellipsis-horizontal", size: 18, color: tokens.ink).frame(width: 35, height: 35)
        .background(tokens.surface, in: .circle).overlay(Circle().stroke(tokens.line, lineWidth: 1))
    }
    .accessibilityLabel(t("learn.title"))
  }

  private func confirmDeleteModel() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.recite.deleteTitle"), t("learn.recite.deleteBody"), confirmText: t("learn.recite.deleteConfirm"), destructive: true) {
      ReciteModelStore.shared.delete()
      Toast.success(t("learn.recite.deleted"))
    }
  }

  private func confirmReset() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.resetTitle"), t("learn.resetBody"), confirmText: t("learn.resetConfirm"), destructive: true) {
      LearnProgressStore.shared.resetAll()
      LearnReviewStore.shared.reset()
      NotificationStore.shared.update { $0.learn = LearnReminder() }
      LocalStore.remove(LearnReminder.key)
      Haptics.notify(.success)
      Toast.success(t("learn.resetDone"))
    }
  }

  // MARK: - Kartlar

  private func hero(_ progress: LearnProgressStore) -> some View {
    let streak = progress.streak
    let goal = progress.settings.goalMinutes
    return VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 17.5) {
        ZStack {
          Circle().stroke(.white.opacity(0.15), lineWidth: 8)
          Circle().trim(from: 0, to: progress.goalFraction).stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
          VStack(spacing: 0) {
            Text("\(progress.todayMinutes)").font(.system(size: 28, weight: .bold)).foregroundStyle(.white).tabularNumbers()
            Text("/ \(goal) \(t("learn.minutesShort"))").font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).tabularNumbers()
          }
        }
        .frame(width: 98, height: 98)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("learn.goalA11y", ["done": progress.todayMinutes, "goal": goal]))
        VStack(alignment: .leading, spacing: 5) {
          Text(t("learn.goalToday")).font(.system(size: 13, weight: .medium)).foregroundStyle(Gold.s300)
          if progress.completedToday {
            HStack(spacing: 7) {
              Ionicon("checkmark-circle", size: 20, color: Gold.s300)
              Text(t("learn.dayDone")).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
            }
            Text(t("learn.dayDoneSub")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
          } else {
            HStack(spacing: 5) {
              Ionicon("flame", size: 20, color: streak.count > 0 ? Gold.s300 : .white.opacity(0.4))
              Text(streak.count > 0 ? t("learn.streakDays", ["count": streak.count]) : t("learn.streakNone"))
                .font(.system(size: streak.count > 0 ? 20 : 15, weight: streak.count > 0 ? .bold : .medium)).foregroundStyle(.white).tabularNumbers()
            }
            if streak.count > 0 {
              Text(t(streak.freezeAvailable ? "learn.freezeAvailable" : "learn.freezeUsed")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      if progress.completedToday, streak.count > 0 {
        HStack(spacing: 5) {
          Ionicon("flame", size: 14, color: Gold.s300)
          Text(t("learn.streakDays", ["count": streak.count])).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.9)).tabularNumbers()
        }
      }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.isDark ? Accent.s900 : Accent.s800, in: .rect(cornerRadius: 24))
  }

  private func reviewCard(_ due: Int) -> some View {
    Button { Haptics.impact(.light); nav.path.append(.learnReview) } label: {
      HStack(spacing: 10.5) {
        Ionicon("refresh-outline", size: 21, color: tokens.gold)
          .frame(width: 42, height: 42).background(tokens.isDark ? Gold.s700.opacity(0.2) : Gold.s50, in: .circle)
        VStack(alignment: .leading, spacing: 1.75) {
          Text(t("learn.reviewTitle")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(t("learn.reviewSub", ["count": due])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }.frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
      }
      .padding(17.5)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
    }.buttonStyle(PressableStyle())
  }

  private func sectionCard(_ section: LearnSection, _ progress: LearnProgressStore) -> some View {
    let available = LearnProviders.shared.isAvailable(section)
    let total = LearnCatalog.lessonCount(section)
    let done = progress.passedCount(section)
    let recommended = progress.recommendedSection == section
    return Button {
      Haptics.impact(.light)
      if available { nav.path.append(.learnSection(section)) } else { Toast.info(t("learn.soonToast")) }
    } label: {
      HStack(alignment: .top, spacing: 10.5) {
        Ionicon(section.icon, size: 21, color: tokens.accent).frame(width: 42, height: 42).background(tokens.accentSoft, in: .circle)
        VStack(alignment: .leading, spacing: 5) {
          Text(t(section.titleKey)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(t(section.subKey)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.leading)
          HStack(spacing: 7) {
            if total > 0 {
              Text(t("learn.lessonsProgress", ["done": done, "total": total])).font(.system(size: 12, weight: .medium))
                .foregroundStyle(tokens.textSecondary).tabularNumbers()
            }
            if recommended { badge(t("learn.startHere"), gold: true) }
            if !available { badge(t("learn.soon"), gold: false) }
          }.padding(.top, 2)
          if total > 0 {
            GeometryReader { geo in
              Capsule().fill(tokens.fill).overlay(alignment: .leading) {
                Capsule().fill(tokens.accent).frame(width: geo.size.width * CGFloat(done) / CGFloat(total))
              }
            }.frame(height: 5).padding(.top, 3)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle).padding(.top, 12)
      }
      .padding(17.5)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      .opacity(available ? 1 : 0.85)
    }.buttonStyle(PressableStyle())
  }

  private func badge(_ text: String, gold: Bool) -> some View {
    Text(text).font(.system(size: 11, weight: .bold))
      .foregroundStyle(gold ? tokens.gold : tokens.textSecondary)
      .padding(.horizontal, 8.75).padding(.vertical, 3.5)
      .background(gold ? (tokens.isDark ? Gold.s700.opacity(0.2) : Gold.s50) : tokens.fill, in: .capsule)
  }
}

/// Bölüm ana ekranı: sağlayıcı kayıtlıysa onun ekranı, değilse "yakında" bilgisi (`salah://ogren/<bölüm>` buraya düşer).
struct LearnSectionView: View {
  @Environment(\.tokens) private var tokens
  let section: LearnSection

  var body: some View {
    if LearnProviders.shared.isAvailable(section), let provider = LearnProviders.shared.provider(for: section) {
      provider.rootView()
    } else {
      VStack(spacing: 0) {
        StandardHeader(title: t(section.titleKey))
        Spacer()
        EmptyState(icon: section.icon, title: t("learn.soon"), message: t("learn.sectionSoon")) { EmptyView() }
        Spacer()
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(tokens.canvas)
      .toolbar(.hidden, for: .navigationBar)
    }
  }
}

/// Hedef ve hatırlatma ayarı (hub menüsü).
struct LearnSettingsSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var goal = LearnProgressStore.shared.settings.goalMinutes
  @State private var enabled = NotificationStore.shared.preferences.learn.enabled
  @State private var time = LearnReminderTime.date(NotificationStore.shared.preferences.learn)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text(t("learn.menuGoal")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        LearnGoalPicker(minutes: $goal)
        Text(t("learn.menuReminder")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).padding(.top, 10.5)
        VStack(spacing: 0) {
          HStack {
            Text(t("learn.reminderToggle")).font(.system(size: 16)).foregroundStyle(tokens.textPrimary)
            Spacer()
            Toggle("", isOn: $enabled).labelsHidden().tint(tokens.accent)
          }.padding(.horizontal, 14).padding(.vertical, 10.5)
          if enabled { RowDivider(leading: 0); LearnReminderTimeRow(time: $time) }
        }
        .background(tokens.surface, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
        AppButton(title: t("common.save")) {
          Haptics.impact(.medium)
          LearnProgressStore.shared.updateSettings { $0.goalMinutes = goal }
          LearnReminderTime.apply(LearnReminderTime.reminder(enabled: enabled, time: time))
          dismiss()
        }.padding(.top, 7)
      }.padding(16)
    }
    .background(tokens.canvas)
  }
}
