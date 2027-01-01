import SwiftUI

extension DebugLaunch {
  /// -SalahDebugLearnSection <okuma|tecvid|kelimeler|dinlet>: yolda açılacak bölüm (yalnız Debug, kaydedilmez).
  static var learnSection: LearnSection? {
    #if DEBUG
      guard let value = UserDefaults.standard.string(forKey: "SalahDebugLearnSection")?.lowercased() else { return nil }
      return value == "okuma" ? .elifba : LearnSection(link: value)
    #else
      return nil
    #endif
  }

  /// -SalahDebugLearnCelebrate <lesson|unit|week>: kutlama ekranlarını gösterir (yalnız Debug).
  static var learnCelebrate: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugLearnCelebrate")
    #else
      return nil
    #endif
  }
}

/// Kur'an Öğren ana ekranı: başlık, seri ve günlük hedef çipleri, Devam et kartı, kurs kartları ve yardımcı kartlar.
/// Kursa dokununca yol tam ekran açılır (`LearnCourseView`).
struct LearnHubView: View {
  var changeGoal: (() -> Void)? = nil
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable private var nav = LearnNavigation.shared
  @Bindable private var prefs = LearnPathPrefs.shared
  @State private var onboardingPushed = false
  @State private var names: [Int: String] = [:]
  @State private var surahs: [Surah] = []
  @State private var confetti = 0
  @State private var weekBanner = false
  @State private var dayBubble = false
  @State private var flameScale: CGFloat = 1
  @State private var shownStreak: Int?
  @State private var lockedOpen = false
  @State private var width: CGFloat = 390
  @State private var debugDone = false
  @Bindable private var lookStore = LearnLookStore.shared

  private var look: LearnLook { LearnLook(style: lookStore.style, isDark: tokens.isDark) }

  // MARK: - Hesaplar

  private var sections: [LearnSection] {
    LearnSection.allCases.filter { AppControlStore.shared.isOn($0.module) && LearnProviders.shared.isAvailable($0) }
  }

  /// Devam et kartının kursu: son çalışılan, yoksa önerilen, yoksa ilk kurs ("Okumayı öğren").
  private var continueSection: LearnSection? {
    let list = sections
    return [prefs.section, LearnProgressStore.shared.recommendedSection].compactMap { $0 }.first { list.contains($0) } ?? list.first
  }

  private func units(_ section: LearnSection) -> [LearnPathUnit] {
    LearnPath.units(section, surahName: LearnSurahNames.lookup(names))
  }

  // MARK: - Gövde

  var body: some View {
    let progress = LearnProgressStore.shared
    _ = LearnProviders.shared.revision
    return VStack(spacing: 0) {
      StandardHeader(title: t("learn.title"), showBackButton: changeGoal != nil, learn: true, onBack: changeGoal) {
        LearnMoreMenu()
      }
      LearnRumiLine().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, -2).padding(.bottom, 10)
      strip(progress)
      if weekBanner { weekCard.padding(.horizontal, 16).padding(.bottom, 8).transition(.move(edge: .top).combined(with: .opacity)) }
      ScrollView {
        content.padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 100)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .overlay { LearnConfetti(trigger: confetti).ignoresSafeArea() }
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $lockedOpen) { LearnLockedSheet().environment(\.tokens, tokens) }
    .task {
      // İlk açılışta başlangıç sorusu bir kez (debug rotalarında kendiliğinden açılmaz).
      guard !onboardingPushed, !progress.settings.onboarded, DebugLaunch.learn == nil else { return }
      onboardingPushed = true
      nav.path.append(.onboarding)
    }
    .task {
      names = await LearnSurahNames.load()
      surahs = await QuranService.surahs()
    }
    .task { await runDebugCelebration() }
    .onAppear { becameVisible() }
    .onChange(of: nav.path.isEmpty) { _, empty in if empty { becameVisible() } }
    .onChange(of: progress.justCompletedToday) { _, done in if done, nav.path.isEmpty { celebrateStreak() } }
  }

  private var content: some View {
    let passed = LearnCourses.passedKeys()
    let list = sections
    let summaries = list.map { section in LearnCourses.summary(section, units: units(section), passed: passed) }
    let columns = width < 360 ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
    return VStack(spacing: 14) {
      if let today = today(summaries, passed: passed) {
        LearnTodayCard(today: today) { startToday(today) }
      } else if let section = continueSection, let summary = summaries.first(where: { $0.section == section }) {
        let next = LearnCourses.next(section, units: units(section), passed: passed, surahs: surahs)
        LearnContinueCard(section: section, next: next, summary: summary) { openContinue(section, next, summary) }
      }
      LazyVGrid(columns: columns, spacing: 12) {
        ForEach(summaries) { summary in
          LearnCourseCard(summary: summary) {
            Haptics.impact(.light)
            if !summary.locked { nav.path.append(.course(summary.section)) }
            else if !PlusFlow.shared.unlockLesson(then: { nav.path.append(.course(summary.section)) }) { lockedOpen = true }
          }
        }
      }
      // Kur'an programım satırı; Akademi girişinden gelindiyse orada zaten görünür.
      if changeGoal == nil, let user = AuthStore.shared.user {
        PlusEntry(id: user.id).padding(.horizontal, -14).padding(.bottom, -14)
      }
      if LearnReviewStore.shared.dueCount > 0 {
        LearnReviewDueCard(count: LearnReviewStore.shared.dueCount) { Haptics.impact(.light); nav.path.append(.review) }
      }
    }
  }

  /// "Bugünün dersi": gösterilmeyecekse nil (o zaman Devam kartı).
  private func today(_ summaries: [LearnCourseSummary], passed: Set<String>) -> LearnTodayCard.Content? {
    guard LearnToday.showsToday(preferred: prefs.section, recommended: LearnProgressStore.shared.recommendedSection, available: sections),
      let summary = summaries.first(where: { $0.section == .words }), !summary.locked
    else { return nil }
    let units = units(.words)
    guard let next = LearnCourses.next(.words, units: units, passed: passed, surahs: surahs) else { return units.isEmpty ? nil : .done }
    let lessons = LearnWordsPlan.lessons
    guard !next.unit.isLocked, !next.node.isLocked, case .lesson(let id) = next.node.kind, let index = lessons.firstIndex(where: { $0.id == id })
    else { return nil }
    let recall = LearnToday.recall(index: index, lessons: lessons, due: LearnReviewStore.shared.due().map(\.id))
    return .lesson(id: id, title: next.title, recall: recall.count, new: lessons[index].words.count)
  }

  private func startToday(_ today: LearnTodayCard.Content) {
    Haptics.impact(.medium)
    switch today {
    case .lesson(let id, _, _, _):
      prefs.section = .words
      nav.path.append(contentsOf: [.course(.words), .lesson(.words, id)])
    case .done:
      nav.path.append(.review)
    }
  }

  /// Devam et: kursun yolu açılır ve sıradaki ders doğrudan başlar (geri dönünce yol görünür).
  private func openContinue(_ section: LearnSection, _ next: LearnNextStep?, _ summary: LearnCourseSummary) {
    Haptics.impact(.medium)
    guard let next else { nav.path.append(.course(section)); return }
    guard !summary.locked, !next.unit.isLocked, !next.node.isLocked else {
      if !PlusFlow.shared.unlockLesson(then: { nav.path.append(.course(section)) }) { lockedOpen = true }
      return
    }
    prefs.section = section
    switch next.node.kind {
    case .lesson(let id):
      nav.path.append(contentsOf: [.course(section), .lesson(section, id)])
    case .verses(let set):
      let done = ReciteProgressStore.shared.doneIDs
      nav.path.append(contentsOf: [.course(section), .recite(set.first { !done.contains($0.id) } ?? set[0])])
    default:
      nav.path.append(.course(section))
    }
  }

  // MARK: - Üst şerit

  private func strip(_ progress: LearnProgressStore) -> some View {
    let streak = progress.streak
    let due = LearnReviewStore.shared.dueCount
    let goal = progress.settings.goalMinutes
    let count = shownStreak ?? streak.count
    let look = look
    return HStack(spacing: 8) {
      HStack(spacing: 5) {
        ZStack {
          LearnStar().fill(streak.count > 0 ? look.goldLight : look.chip)
          LearnStar().stroke(streak.count > 0 ? look.gold : look.lockInk, lineWidth: 1.5)
          Ionicon("flame", size: 12, color: streak.count > 0 ? look.hero : look.lockInk)
        }.frame(width: 26, height: 26).scaleEffect(flameScale)
        Text("\(count)").font(.system(size: 15, weight: .bold)).foregroundStyle(look.ink).tabularNumbers()
          .contentTransition(.numericText()).animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.7), value: count)
        if streak.count > 0 { Ionicon("snow-outline", size: 13, color: streak.freezeAvailable ? look.muted : look.lockInk.opacity(0.5)) }
      }
      .padding(.horizontal, 11).frame(height: 36)
      .background(look.chip, in: .capsule).overlay(Capsule().stroke(look.gold.opacity(0.5), lineWidth: 1))
      .overlay(alignment: .bottom) {
        if dayBubble {
          Text(t("learn.path.todayDone")).font(.system(size: 12, weight: .bold)).foregroundStyle(look.heroInk).lineLimit(1).fixedSize()
            .padding(.horizontal, 11).padding(.vertical, 5).background(look.hero, in: .capsule)
            .offset(y: 38).transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
        }
      }
      .zIndex(1)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(streak.count > 0 ? t("learn.streakDays", ["count": streak.count]) : t("learn.streakNone"))
      HStack(spacing: 6) {
        ZStack {
          Circle().stroke(look.lock, lineWidth: 4)
          Circle().trim(from: 0, to: progress.goalFraction).stroke(look.done, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
        }.frame(width: 22, height: 22).environment(\.layoutDirection, .leftToRight)
        Text("\(progress.todayMinutes)/\(goal) \(t("learn.minutesShort"))").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.ink)
          .tabularNumbers().lineLimit(1).minimumScaleFactor(0.8)
      }
      .padding(.horizontal, 11).frame(height: 36)
      .background(look.chip, in: .capsule).overlay(Capsule().stroke(look.gold.opacity(0.5), lineWidth: 1))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(t("learn.goalA11y", ["done": progress.todayMinutes, "goal": goal]))
      Spacer(minLength: 0)
      if due > 0 {
        Button { Haptics.impact(.light); nav.path.append(.review) } label: {
          HStack(spacing: 5) {
            Ionicon("refresh-outline", size: 15, color: look.gold)
            Text(t("learn.path.reviewBadge")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.75)
            Text("\(due)").font(.system(size: 12, weight: .bold)).foregroundStyle(tokens.isDark ? Gold.s300 : Gold.s700).tabularNumbers()
              .padding(.horizontal, 6).padding(.vertical, 2).background(tokens.isDark ? Gold.s700.opacity(0.25) : Gold.s50, in: .capsule)
          }
          .padding(.horizontal, 11).frame(height: 36)
          .background(look.chip, in: .capsule).overlay(Capsule().stroke(look.gold, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("learn.reviewSub", ["count": due]))
      }
    }
    .padding(.horizontal, 16).padding(.bottom, 12)
  }

  private var weekCard: some View {
    HStack(spacing: 10.5) {
      Ionicon("trophy", size: 22, color: look.goldLight).frame(width: 40, height: 40).background(.white.opacity(0.12), in: .circle)
      Text(t("learn.path.weekDone")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 14).padding(.vertical, 10)
    .background(look.hero, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.gold, lineWidth: 1))
  }

  // MARK: - Kutlamalar

  private func becameVisible() {
    let progress = LearnProgressStore.shared
    if progress.justCompletedToday {
      Haptics.notify(.success)
      progress.acknowledgeCompletion()
      celebrateStreak()
    }
    checkWeek()
  }

  private func celebrateStreak() {
    let count = LearnProgressStore.shared.streak.count
    withAnimation(.easeOut(duration: 0.25)) { dayBubble = true }
    if !reduceMotion {
      shownStreak = max(0, count - 1)
      Task {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { flameScale = 1.5 }
        try? await Task.sleep(for: .milliseconds(380))
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) {
          flameScale = 1
          shownStreak = nil
        }
      }
    }
    Task {
      try? await Task.sleep(for: .seconds(2.8))
      withAnimation(.easeIn(duration: 0.25)) { dayBubble = false }
    }
  }

  private func checkWeek() {
    let progress = LearnProgressStore.shared
    guard nav.path.isEmpty, !weekBanner else { return }
    let now = Date()
    if LearnWeekly.shouldCelebrate(
      completed: Set(progress.activity.completed), frozen: progress.streak.frozen, today: now, lastCelebrated: LocalStore.string(LearnWeekly.key))
    {
      LocalStore.set(LearnWeekly.weekKey(now), for: LearnWeekly.key)
      showWeek()
    }
  }

  private func showWeek() {
    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { weekBanner = true }
    confetti += 1
    LearnSounds.play(.unit)
    Haptics.notify(.success)
    Task {
      try? await Task.sleep(for: .seconds(5))
      withAnimation(.easeIn(duration: 0.3)) { weekBanner = false }
    }
  }

  private func runDebugCelebration() async {
    #if DEBUG
    guard !debugDone, let mode = DebugLaunch.learnCelebrate else { return }
    debugDone = true
    try? await Task.sleep(for: .milliseconds(900))
    switch mode {
    case "lesson": nav.path.append(.debugResult)
    case "unit": if let section = continueSection { nav.path.append(.course(section)) }
    case "week": showWeek()
    default: break
    }
    #endif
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
      .learnBackground(fullPattern: true)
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
            Toggle("", isOn: $enabled).labelsHidden().toggleStyle(AppToggleStyle(tint: tokens.learn.accent))
          }.padding(.horizontal, 14).padding(.vertical, 10.5)
          if enabled { RowDivider(leading: 0); LearnReminderTimeRow(time: $time) }
        }
        .background(tokens.learn.card, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
        LearnButton(title: t("common.save")) {
          Haptics.impact(.medium)
          LearnProgressStore.shared.updateSettings { $0.goalMinutes = goal }
          LearnReminderTime.apply(LearnReminderTime.reminder(enabled: enabled, time: time))
          dismiss()
        }.padding(.top, 7)
      }.padding(16)
    }
    .learnBackground(fullPattern: true)
  }
}
