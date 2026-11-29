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

/// Kur'an Öğren ana ekranı: üst şerit (seri, günlük hedef, tekrar zamanı), bölüm sekmeleri ve zikzak yol.
struct LearnHubView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable private var nav = LearnNavigation.shared
  @Bindable private var prefs = LearnPathPrefs.shared
  @State private var settingsOpen = false
  @State private var onboardingPushed = false
  @State private var picked: LearnSection? = DebugLaunch.learnSection ?? LearnPathPrefs.shared.section
  @State private var names: [Int: String] = [:]
  @State private var surahs: [Surah] = []
  @State private var selected: String?
  @State private var reveal = LearnPathReveal()
  @State private var confetti = 0
  @State private var forcedUnit: String?
  @State private var weekBanner = false
  @State private var dayBubble = false
  @State private var flameScale: CGFloat = 1
  @State private var shownStreak: Int?
  @State private var pickerOpen = false
  @State private var scrollKey = ""
  @State private var debugDone = false
  @State private var medal: LearnMedal?
  @Bindable private var lookStore = LearnLookStore.shared

  private var look: LearnLook { LearnLook(style: lookStore.style, isDark: tokens.isDark) }

  // MARK: - Hesaplar

  private var sections: [LearnSection] {
    LearnSection.allCases.filter { AppControlStore.shared.isOn($0.module) && LearnProviders.shared.isAvailable($0) }
  }

  private var current: LearnSection? {
    let list = sections
    return [picked, LearnProgressStore.shared.recommendedSection].compactMap { $0 }.first { list.contains($0) } ?? list.first
  }

  private func units(_ section: LearnSection) -> [LearnPathUnit] {
    LearnPath.units(section, surahName: LearnSurahNames.lookup(names))
  }

  private func nodeKey(_ section: LearnSection, _ lessonID: String) -> String { LearnProgressStore.lessonKey(section, lessonID) }

  private func actualPassed() -> Set<String> {
    var out = Set(LearnProgressStore.shared.lessons.filter { $0.value.status == .passed }.keys)
    for id in ReciteProgressStore.shared.doneIDs { out.insert("recite:\(id)") }
    #if DEBUG
    // -SalahDebugLearnPassed N: her bölümün ilk N dersi bellekte geçilmiş görünür (kaydedilmez).
    let n = UserDefaults.standard.integer(forKey: "SalahDebugLearnPassed")
    if n > 0 {
      for section in LearnSection.allCases {
        for id in (LearnProviders.shared.provider(for: section)?.lessonOrder ?? []).prefix(n) { out.insert(nodeKey(section, id)) }
      }
    }
    #endif
    return out
  }

  /// Ekranda gösterilen durum (animasyon aşamalarına göre): ders kimliği ya da Dinlet düğüm kimliği -> durum.
  private func displayStates(_ section: LearnSection, _ units: [LearnPathUnit]) -> [String: LearnNodeState] {
    if section == .recite {
      let sets = units.flatMap(\.nodes).compactMap { node -> (String, [TopicRef])? in if case .verses(let set) = node.kind { (node.id, set) } else { nil } }
      func ids(_ keys: Set<String>) -> Set<String> { Set(keys.filter { $0.hasPrefix("recite:") }.map { String($0.dropFirst(7)) }) }
      let unlockedDone = ids(reveal.unlocked), shownDone = ids(reveal.done)
      let doneSets = Set(sets.filter { LearnPath.reciteSetDone($0.1, done: unlockedDone) }.map(\.0))
      var out = LearnPath.reciteStates(targets: sets.map(\.0), done: doneSets)
      for (id, set) in sets where LearnPath.reciteSetDone(set, done: shownDone) { out[id] = .done }
      return out
    }
    let order = LearnProviders.shared.provider(for: section)?.lessonOrder ?? []
    var out = LearnPath.lessonStates(order: order) { reveal.unlocked.contains(nodeKey(section, $0)) ? .passed : .notStarted }
    for id in order where reveal.done.contains(nodeKey(section, id)) { out[id] = .done }
    return out
  }

  private func unitsDone(_ section: LearnSection, _ units: [LearnPathUnit]) -> Set<String> {
    var out = Set(units.filter { unit in !unit.lessonIDs.isEmpty && unit.lessonIDs.allSatisfy { reveal.unlocked.contains(nodeKey(section, $0)) } }.map(\.id))
    if let forcedUnit { out.insert(forcedUnit) }
    return out
  }

  private func nodeTitle(_ node: LearnPathNode) -> String {
    if case .verses(let set) = node.kind, let first = set.first {
      if set.count > 1, let last = set.last, last.s == first.s { return ReciteLabel.text(TopicRef(s: first.s, a: first.a, to: last.to), surahs: surahs) }
      return ReciteLabel.text(first, surahs: surahs)
    }
    return node.title
  }

  // MARK: - Gövde

  var body: some View {
    let progress = LearnProgressStore.shared
    _ = LearnProviders.shared.revision
    return VStack(spacing: 0) {
      HStack {
        Text(t("learn.title")).font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(look.ink).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
        menu
      }.padding(.horizontal, 16).frame(height: 56)
      LearnRumiLine().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, -2).padding(.bottom, 10)
      strip(progress)
      if weekBanner { weekCard.padding(.horizontal, 16).padding(.bottom, 8).transition(.move(edge: .top).combined(with: .opacity)) }
      if let section = current {
        tabs(section)
        path(section)
      } else {
        Spacer()
      }
    }
    .learnBackground()
    .overlay { LearnConfetti(trigger: confetti).ignoresSafeArea() }
    .overlay {
      if let medal {
        LearnUnitMedalView(title: medal.title, glyph: medal.glyph) {
          withAnimation(.easeOut(duration: 0.25)) { self.medal = nil }
        }.transition(.opacity)
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .sheet(isPresented: $settingsOpen) {
      LearnSettingsSheet().environment(\.tokens, tokens).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $pickerOpen) {
      ReciteVersePickerSheet(surahs: surahs) { ref in
        pickerOpen = false
        nav.path.append(.recite(ref))
      }
      .environment(\.tokens, tokens).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
    .task {
      // İlk açılışta başlangıç sorusu bir kez (debug rotalarında kendiliğinden açılmaz).
      reveal.settle(actualPassed())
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
    .onChange(of: actualPassed()) { _, _ in syncReveal() }
    .onChange(of: prefs.section) { _, section in if let section { picked = section; selected = nil } }
    .onChange(of: progress.justCompletedToday) { _, done in if done, nav.path.isEmpty { celebrateStreak() } }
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

  // MARK: - Sekmeler

  private func tabs(_ selectedSection: LearnSection) -> some View {
    let look = look
    return ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(sections) { section in
            let on = section == selectedSection
            Button {
              Haptics.selection()
              withAnimation(.easeOut(duration: 0.2)) {
                picked = section
                selected = nil
              }
              prefs.section = section
              scrollKey = section.rawValue
            } label: {
              Text(t(section.titleKey)).font(.system(size: 13, weight: .bold)).foregroundStyle(on ? look.tabSelectedInk : look.tabInk).lineLimit(1)
                .padding(.horizontal, 15).padding(.top, 10).frame(height: 42)
                .background { LearnMihrab(rise: 10).fill(on ? look.tabSelected : look.tab) }
                .overlay { LearnMihrab(rise: 10).stroke(look.gold.opacity(on ? 1 : 0.5), lineWidth: on ? 1.5 : 0.8) }
            }
            .buttonStyle(PressableStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
            .id(section)
          }
        }.padding(.horizontal, 16)
      }
      .scrollIndicators(.hidden)
      .padding(.bottom, 4)
      .onAppear { proxy.scrollTo(selectedSection, anchor: .center) }
      .onChange(of: selectedSection) { _, next in withAnimation { proxy.scrollTo(next, anchor: .center) } }
    }
  }

  // MARK: - Yol

  @ViewBuilder private func path(_ section: LearnSection) -> some View {
    let all = units(section)
    if all.isEmpty {
      Spacer()
      EmptyState(icon: section.icon, title: t("learn.soon"), message: t("learn.sectionSoon")) { EmptyView() }
      Spacer()
    } else {
      let states = displayStates(section, all)
      let currentNode = all.flatMap(\.nodes).first { node in
        switch node.kind {
        case .lesson(let id): states[id] == .current
        case .verses: states[node.id] == .current
        default: false
        }
      }
      let target: String? = forcedUnit ?? currentNode?.id ?? all.last?.nodes.last?.id
      LearnPathList(
        units: all, states: states, linesDone: reveal.lines, unitsDone: unitsDone(section, all), nodeTitle: nodeTitle, selected: $selected,
        top: topCard(section), onStart: { node, unit in start(node, unit, section, states) },
        scrollTarget: target, scrollKey: "\(section.rawValue)\(scrollKey)\(reveal.ready)", scrollAnchor: forcedUnit == nil ? .center : .top)
      .id(section)
    }
  }

  private func topCard(_ section: LearnSection) -> AnyView? {
    if let pack = LearnDiyanetPlan.packBySection[section] { return AnyView(DiyanetPackCard(pack: pack)) }
    if section == .recite, !ReciteModelStore.shared.isReady { return AnyView(ReciteModelCard()) }
    return nil
  }

  private func start(_ node: LearnPathNode, _ unit: LearnPathUnit, _ section: LearnSection, _ states: [String: LearnNodeState]) {
    switch node.kind {
    case .lesson(let id):
      nav.path.append(.lesson(section, id))
    case .verses(let set):
      let done = ReciteProgressStore.shared.doneIDs
      nav.path.append(.recite(set.first { !done.contains($0.id) } ?? set[0]))
    case .pick:
      pickerOpen = true
    case .review:
      let cards = LearnPath.reviewCardIDs(unit: unit, deck: LearnReviewStore.shared.cards, today: Date())
      if !cards.isEmpty {
        nav.path.append(.unitReview(section, unit.id))
      } else if let lesson = LearnPath.practiceLessonID(unit: unit, states: states, pick: { Int.random(in: 0..<max(1, $0)) }) {
        nav.path.append(.practice(section, lesson))
      }
    }
  }

  // MARK: - Animasyon ve kutlamalar

  private func becameVisible() {
    selected = nil
    syncReveal()
    let progress = LearnProgressStore.shared
    if progress.justCompletedToday {
      Haptics.notify(.success)
      progress.acknowledgeCompletion()
      celebrateStreak()
    }
    checkWeek()
  }

  private func syncReveal() {
    let actual = actualPassed()
    guard reveal.ready else { reveal.settle(actual); return }
    guard nav.path.isEmpty, actual != reveal.done else { return }
    guard !actual.subtracting(reveal.done).isEmpty, !reduceMotion, let section = current else { reveal.settle(actual); return }
    var before: Set<String> = []
    reveal.play(
      actual,
      beforeUnlock: { before = unitsDone(section, units(section)) },
      afterUnlock: {
        let after = unitsDone(section, units(section))
        let fresh = after.subtracting(before).filter { LearnUnitCelebration.shouldCelebrate($0, celebrated: LearnUnitCelebration.celebrated()) }
        if !fresh.isEmpty {
          fresh.forEach(LearnUnitCelebration.mark)
          celebrateUnit(units(section).first { fresh.contains($0.id) })
        }
        scrollKey = UUID().uuidString
      })
  }

  private func celebrateUnit(_ unit: LearnPathUnit? = nil) {
    if let unit {
      withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { medal = LearnMedal(title: unit.title, glyph: LearnMedal.glyph(unit.section)) }
    } else {
      confetti += 1
    }
    LearnSounds.play(.unit)
    Haptics.notify(.success)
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
    case "unit":
      guard let section = current, let first = units(section).first else { return }
      withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { forcedUnit = first.id }
      celebrateUnit(first)
    case "week": showWeek()
    default: break
    }
    #endif
  }

  // MARK: - Menü

  private var menu: some View {
    Menu {
      Button { settingsOpen = true } label: { Label(t("learn.menuGoal"), systemImage: "target") }
      Button { settingsOpen = true } label: { Label(t("learn.menuReminder"), systemImage: "bell") }
      Menu {
        Picker(t("learn.look.title"), selection: $lookStore.style) {
          Text(t("learn.look.tezhip")).tag(LearnLookStyle.tezhip)
          Text(t("learn.look.cini")).tag(LearnLookStyle.cini)
        }
      } label: { Label(t("learn.look.title"), systemImage: "paintpalette") }
      Toggle(isOn: $prefs.soundsOn) { Label(t("learn.path.sounds"), systemImage: "speaker.wave.2") }
      Button { nav.path.append(.onboarding) } label: { Label(t("learn.menuRedo"), systemImage: "arrow.counterclockwise") }
      Button { nav.path.append(.credits) } label: { Label(t("learn.credits"), systemImage: "doc.text") }
      if ReciteModelStore.shared.isReady, AppControlStore.shared.reciteOn {
        Button(role: .destructive) { confirmDeleteModel() } label: { Label(t("learn.recite.deleteModel"), systemImage: "xmark.bin") }
      }
      if DiyanetPackStore.shared.anyReady {
        Button(role: .destructive) { confirmDeletePacks() } label: { Label(t("learn.diyanet.deletePacks"), systemImage: "xmark.bin") }
      }
      Button(role: .destructive) { confirmReset() } label: { Label(t("learn.menuReset"), systemImage: "trash") }
      if let status = LearnSync.shared.statusText { Text(status) }
    } label: {
      Ionicon("ellipsis-horizontal", size: 18, color: look.ink).frame(width: 35, height: 35)
        .background(look.chip, in: .circle).overlay(Circle().stroke(look.gold.opacity(0.5), lineWidth: 1))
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

  private func confirmDeletePacks() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.diyanet.deletePacksTitle"), t("learn.diyanet.deletePacksBody"), confirmText: t("learn.diyanet.deletePacksConfirm"), destructive: true) {
      DiyanetPackStore.shared.deleteAll()
      Toast.success(t("learn.diyanet.packsDeleted"))
    }
  }

  private func confirmReset() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.resetTitle"), t("learn.resetBody"), confirmText: t("learn.resetConfirm"), destructive: true) {
      Task {
        // Önce sunucuda silinir; ağ yoksa hata gösterilir ve yerel veri korunur (aksi halde sonraki eşitleme geri getirir).
        guard await LearnSync.shared.resetProgress() else { return }
        LocalStore.remove(LearnReminder.key)
        Haptics.notify(.success)
        Toast.success(t("learn.resetDone"))
      }
    }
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
            Toggle("", isOn: $enabled).labelsHidden().tint(tokens.learn.accent)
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
    .background(tokens.canvas)
  }
}
