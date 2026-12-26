import SwiftUI

/// Kurs yolu: tam ekran (push). Üstte geri, kartuş içinde kurs adı ve `...` menüsü; altında ünite kartuşları ve yıldız düğümler.
/// Ders bitince yola dönüşte ilerleme üç aşamada açılır (`LearnPathReveal`); ünite bitince madalyon kutlaması.
struct LearnCourseView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dismiss) private var dismiss
  @Bindable private var nav = LearnNavigation.shared
  @Bindable private var lookStore = LearnLookStore.shared
  let section: LearnSection
  @State private var names: [Int: String] = [:]
  @State private var surahs: [Surah] = []
  @State private var selected: String?
  @State private var reveal = LearnPathReveal()
  @State private var confetti = 0
  @State private var forcedUnit: String?
  @State private var scrollKey = ""
  @State private var pickerOpen = false
  @State private var lockedOpen = false
  @State private var medal: LearnMedal?
  @State private var debugDone = false

  private var look: LearnLook { LearnLook(style: lookStore.style, isDark: tokens.isDark) }
  private var atCourse: Bool { nav.path.last == .course(section) }

  // MARK: - Hesaplar

  private func units() -> [LearnPathUnit] { LearnPath.units(section, surahName: LearnSurahNames.lookup(names)) }

  private func nodeKey(_ lessonID: String) -> String { LearnProgressStore.lessonKey(section, lessonID) }

  /// Ekranda gösterilen durum (animasyon aşamalarına göre): ders kimliği ya da Dinlet düğüm kimliği -> durum.
  private func displayStates(_ units: [LearnPathUnit]) -> [String: LearnNodeState] {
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
    var out = LearnPath.lessonStates(order: order) { reveal.unlocked.contains(nodeKey($0)) ? .passed : .notStarted }
    for id in order where reveal.done.contains(nodeKey(id)) { out[id] = .done }
    return out
  }

  private func unitsDone(_ units: [LearnPathUnit]) -> Set<String> {
    var out = Set(units.filter { unit in !unit.lessonIDs.isEmpty && unit.lessonIDs.allSatisfy { reveal.unlocked.contains(nodeKey($0)) } }.map(\.id))
    if let forcedUnit { out.insert(forcedUnit) }
    return out
  }

  private func nodeTitle(_ node: LearnPathNode) -> String { LearnCourses.nodeTitle(node, surahs: surahs) }

  // MARK: - Gövde

  var body: some View {
    VStack(spacing: 0) {
      topBar
      path
    }
    .learnBackground(fullPattern: true)
    .overlay { LearnConfetti(trigger: confetti).ignoresSafeArea() }
    .overlay {
      if let medal {
        LearnUnitMedalView(title: medal.title, glyph: medal.glyph) {
          withAnimation(.easeOut(duration: 0.25)) { self.medal = nil }
        }.transition(.opacity)
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .sheet(isPresented: $lockedOpen) { LearnLockedSheet().environment(\.tokens, tokens) }
    .sheet(isPresented: $pickerOpen) {
      ReciteVersePickerSheet(surahs: surahs) { ref in
        pickerOpen = false
        nav.path.append(.recite(ref))
      }
      .environment(\.tokens, tokens).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
    .task { reveal.settle(LearnCourses.passedKeys()) }
    .task {
      names = await LearnSurahNames.load()
      surahs = await QuranService.surahs()
    }
    .task { await runDebugCelebration() }
    .onAppear { becameVisible() }
    .onChange(of: nav.path) { _, _ in if atCourse { becameVisible() } }
    .onChange(of: LearnCourses.passedKeys()) { _, _ in syncReveal() }
  }

  // MARK: - Üst çubuk

  private var topBar: some View {
    let look = look
    return HStack(spacing: 10) {
      Button {
        Haptics.impact(.light)
        dismiss()
      } label: {
        Ionicon(dirIcon("chevron-back"), size: 20, color: look.ink).frame(width: 35, height: 35)
          .background(look.chip, in: .circle).overlay(Circle().stroke(look.gold.opacity(0.5), lineWidth: 1))
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.back"))
      ZStack {
        LearnCartouche().fill(look.hero)
        LearnCartouche().stroke(look.gold, lineWidth: 1.5)
        Text(t(section.titleKey)).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.heroInk)
          .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 26)
      }
      .frame(height: 40).frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore).accessibilityLabel(t(section.titleKey)).accessibilityAddTraits(.isHeader)
      LearnMoreMenu(section: section)
    }
    .padding(.horizontal, 16).frame(height: 56)
  }

  // MARK: - Yol

  @ViewBuilder private var path: some View {
    let all = units()
    if all.isEmpty {
      Spacer()
      EmptyState(icon: section.icon, title: t("learn.soon"), message: t("learn.sectionSoon")) { EmptyView() }
      Spacer()
    } else {
      let states = displayStates(all)
      let currentNode = all.flatMap(\.nodes).first { node in
        switch node.kind {
        case .lesson(let id): states[id] == .current
        case .verses: states[node.id] == .current
        default: false
        }
      }
      let target: String? = forcedUnit ?? currentNode?.id ?? all.last?.nodes.last?.id
      LearnPathList(
        units: all, states: states, linesDone: reveal.lines, unitsDone: unitsDone(all), nodeTitle: nodeTitle, selected: $selected,
        top: topCard, onStart: { node, unit in start(node, unit, states) }, onLocked: { Haptics.impact(.light); openLocked() },
        scrollTarget: target, scrollKey: "\(section.rawValue)\(scrollKey)\(reveal.ready)", scrollAnchor: forcedUnit == nil ? .center : .top)
    }
  }

  private var topCard: AnyView? {
    if section == .recite, !ReciteModelStore.shared.isReady { return AnyView(ReciteModelCard()) }
    return nil
  }

  /// Kilitli düğüm: paywall, üyelik gelince `then`; üye ise (sunucu kilidi) eski sayfa.
  private func openLocked(then: @escaping () -> Void = {}) {
    if !PlusFlow.shared.unlockLesson(then: then) { lockedOpen = true }
  }

  private func start(_ node: LearnPathNode, _ unit: LearnPathUnit, _ states: [String: LearnNodeState]) {
    // Premium kilidi (katalog erişimi): kilitli düğüm ya da ünite açılmaz, "yakında" sayfası görünür.
    guard !node.isLocked, !unit.isLocked else { openLocked { start(node, unit, states) }; return }
    LearnPathPrefs.shared.section = section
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
  }

  private func syncReveal() {
    let actual = LearnCourses.passedKeys()
    guard reveal.ready else { reveal.settle(actual); return }
    guard atCourse, actual != reveal.done else { return }
    guard !actual.subtracting(reveal.done).isEmpty, !reduceMotion else { reveal.settle(actual); return }
    var before: Set<String> = []
    reveal.play(
      actual,
      beforeUnlock: { before = unitsDone(units()) },
      afterUnlock: {
        let all = units()
        let after = unitsDone(all)
        let fresh = after.subtracting(before).filter { LearnUnitCelebration.shouldCelebrate($0, celebrated: LearnUnitCelebration.celebrated()) }
        if !fresh.isEmpty {
          fresh.forEach(LearnUnitCelebration.mark)
          celebrateUnit(all.first { fresh.contains($0.id) })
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

  private func runDebugCelebration() async {
    #if DEBUG
    guard !debugDone, DebugLaunch.learnCelebrate == "unit", let first = units().first else { return }
    debugDone = true
    try? await Task.sleep(for: .milliseconds(900))
    withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { forcedUnit = first.id }
    celebrateUnit(first)
    #endif
  }
}
