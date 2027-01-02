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

  /// -SalahDebugLearnCelebrate <lesson|stage>: kutlama ekranlarını gösterir (yalnız Debug).
  static var learnCelebrate: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugLearnCelebrate")
    #else
      return nil
    #endif
  }
}

/// Kur'an Öğren ana ekranı: başlık, hedef ve tekrar çipleri, geçerli aşamanın hero kartı, aşamanın üniteleri,
/// sonraki aşamalar, dinletme girişi ve bilinen aşamalar.
struct LearnHubView: View {
  var changeGoal: (() -> Void)? = nil
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable private var nav = LearnNavigation.shared
  @State private var onboardingPushed = false
  @State private var names: [Int: String] = [:]
  @State private var open: Set<String> = []
  @State private var knownOpen = false
  @State private var lockedOpen = false
  @State private var stageDone: LearnPlanStage?
  @State private var debugDone = false

  private var look: LearnLook { tokens.learn }
  private var reciteOn: Bool { AppControlStore.shared.reciteOn && LearnProviders.shared.isAvailable(.recite) }

  var body: some View {
    let progress = LearnProgressStore.shared
    _ = LearnProviders.shared.revision
    let state = LearnPlanState.live(surahName: LearnSurahNames.lookup(names))
    return VStack(spacing: 0) {
      StandardHeader(title: t("learn.title"), showBackButton: changeGoal != nil, learn: true, onBack: changeGoal) {
        LearnMoreMenu()
      }
      LearnRumiLine().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, -2).padding(.bottom, 10)
      chips(progress)
      ScrollView {
        content(state).padding(.horizontal, 16).padding(.top, 2).padding(.bottom, 100)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .overlay {
      if let stageDone {
        LearnStageDoneView(done: stageDone, next: state.current) { self.stageDone = nil }.transition(.opacity)
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(stageDone == nil ? .automatic : .hidden, for: .tabBar)
    .sheet(isPresented: $lockedOpen) { LearnLockedSheet().environment(\.tokens, tokens) }
    .task {
      // İlk açılışta başlangıç sorusu bir kez (debug rotalarında kendiliğinden açılmaz).
      guard !onboardingPushed, !progress.settings.onboarded, DebugLaunch.learn == nil, DebugLaunch.learnPlan == nil else { return }
      onboardingPushed = true
      nav.path.append(.onboarding)
    }
    .task { names = await LearnSurahNames.load() }
    .task { await runDebugCelebration() }
    .onAppear { markFinished(state) }
  }

  private func content(_ state: LearnPlanState) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      LearnStageHero(state: state, reciteOn: reciteOn) { start(state) }
      if let stage = state.current {
        title(t("learn.plan.inStage"))
        LearnStageUnitList(
          units: stage.units, passed: state.passed, nextLesson: state.nextLesson?.id, reciteOn: reciteOn, open: $open,
          onLesson: { LearnPlanOpen.lesson($0) { lockedOpen = true } })
      }
      if !state.later.isEmpty {
        title(t("learn.plan.later"))
        VStack(spacing: 10) {
          ForEach(state.later) { stage in
            LearnStageStep(stage: stage, mark: .later, sub: t(stage.subKey)) { nav.path.append(.stage(stage.id)) }
          }
        }
      }
      if reciteOn, (state.current?.number ?? Int.max) >= (state.plan.number(of: "surahs") ?? 4) { reciteRow }
      if !state.known.isEmpty { known(state) }
      // Kur'an programım satırı; Akademi girişinden gelindiyse orada zaten görünür.
      if changeGoal == nil, let user = AuthStore.shared.user {
        PlusEntry(id: user.id).padding(.horizontal, -14).padding(.bottom, -14)
      }
    }
  }

  private func title(_ text: String) -> some View {
    Text(text).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink).padding(.top, 4).padding(.horizontal, 4)
      .accessibilityAddTraits(.isHeader)
  }

  private func start(_ state: LearnPlanState) {
    Haptics.impact(.medium)
    if let next = state.nextLesson {
      LearnPlanOpen.lesson(next) { lockedOpen = true }
    } else if state.current == nil {
      nav.path.append(.section(.recite))
    }
  }

  private var reciteRow: some View {
    Button {
      Haptics.impact(.light)
      nav.path.append(.section(.recite))
    } label: {
      HStack(spacing: 12) {
        Ionicon("mic-outline", size: 20, color: look.accent).frame(width: 40, height: 40).background(look.accentSoft, in: .circle)
        VStack(alignment: .leading, spacing: 2) {
          Text(t("learn.sec.recite.title")).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
          Text(t("learn.plan.reciteSub")).font(.system(size: 13)).foregroundStyle(look.muted)
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 16, color: look.lockInk)
      }
      .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 60)
      .background(look.quranCard, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
  }

  private func known(_ state: LearnPlanState) -> some View {
    VStack(spacing: 10) {
      Button {
        Haptics.impact(.light)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { knownOpen.toggle() }
      } label: {
        HStack(spacing: 10) {
          Text(t("learn.plan.known")).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(t("learn.plan.knownCount", ["count": state.known.count])).font(.system(size: 13)).foregroundStyle(look.muted).tabularNumbers()
          Ionicon(knownOpen ? "chevron-up" : "chevron-down", size: 16, color: look.lockInk)
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .background(look.card, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.line, lineWidth: 1))
      }
      .buttonStyle(PressableStyle())
      .accessibilityElement(children: .combine)
      if knownOpen {
        ForEach(state.known) { stage in
          LearnStageStep(
            stage: stage, mark: .past, sub: t(stage.isFinished(state.passed) ? "learn.plan.finished" : "learn.plan.knownBefore")
          ) { nav.path.append(.stage(stage.id)) }
        }
      }
    }
  }

  // MARK: - Üst çipler

  private func chips(_ progress: LearnProgressStore) -> some View {
    let due = LearnReviewStore.shared.dueCount
    let goal = progress.settings.goalMinutes
    let look = look
    return HStack(spacing: 8) {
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
          .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("learn.reviewSub", ["count": due]))
      }
    }
    .padding(.horizontal, 16).padding(.bottom, 8)
  }

  // MARK: - Kutlama

  /// İlk açılışta (hiç aşama kaydı yokken) zaten bitmiş aşamalar sessizce işaretlenir.
  private func markFinished(_ state: LearnPlanState) {
    if DebugLaunch.learnPlan == nil, LearnProgressStore.shared.settings.onboarded, !state.plan.stages.isEmpty { LearnPlanStore.shared.pinMigrated(state.start) }
    guard DebugLaunch.learnPlan == nil, !LearnUnitCelebration.celebrated().contains(where: { $0.hasPrefix(LearnUnitCelebration.stagePrefix) }) else { return }
    state.finishedIDs.forEach { LearnUnitCelebration.mark(LearnUnitCelebration.stagePrefix + $0) }
  }

  private func runDebugCelebration() async {
    #if DEBUG
    guard !debugDone, let mode = DebugLaunch.learnCelebrate else { return }
    debugDone = true
    try? await Task.sleep(for: .milliseconds(900))
    switch mode {
    case "lesson": nav.path.append(.debugResult)
    case "stage":
      let state = LearnPlanState.live()
      stageDone = state.known.last ?? state.current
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
