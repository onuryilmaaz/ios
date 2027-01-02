import SwiftUI

enum LearnRoute: Hashable {
  /// Bölüm rotası (derin bağlantı); Dinlet'te dinletme ana ekranı, diğerleri plana çevrilir.
  case section(LearnSection)
  /// Aşama ayrıntısı.
  case stage(String)
  case lesson(LearnSection, String)
  case onboarding
  case review
  case credits
  case recite(TopicRef)
  #if DEBUG
  case demo
  case reciteBench
  case debugResult
  #endif
}

@Observable
final class LearnNavigation {
  static let shared = LearnNavigation()
  var path: [LearnRoute] = []
}

/// Öğren sekmesi: kökte Kur'an Öğren ana ekranı, kendi gezinme yığını.
struct LearnTabView: View {
  @Bindable private var nav = LearnNavigation.shared
  @State private var debugOpened = false

  var body: some View {
    NavigationStack(path: $nav.path) {
      LearnEntryView()
        .navigationDestination(for: LearnRoute.self) { route in
          switch route {
          case .section(let section): LearnGate(section) { LearnSectionView(section: section) }
          case .stage(let id): LearnGate { LearnStageView(stageID: id) }
          case .lesson(let section, let id): LearnGate(section) { LearnLessonLoaderView(section: section, lessonID: id) }
          case .onboarding: LearnGate { LearnOnboardingView() }
          case .review: LearnGate { LearnReviewSessionView() }
          case .credits: LearnGate { LearnCreditsView() }
          case .recite(let ref): LearnGate(.recite) { ReciteReadingView(target: ref) }
          #if DEBUG
          case .demo: LearnGate { LearnDemoView() }
          case .reciteBench: LearnGate(.recite) { LearnReciteBenchView() }
          case .debugResult: LearnGate { LearnDebugResultView() }
          #endif
          }
        }
    }
    .task {
      openDebug()
      showSection()
    }
    .onAppear { catalogAppeared() }
    .onChange(of: nav.path) { _, path in
      showSection()
      if path.isEmpty { LearnCatalogStore.shared.applyPending() }
    }
    .onChange(of: LearnCatalogStore.shared.pendingRevision) { _, _ in
      if nav.path.isEmpty { LearnCatalogStore.shared.applyPending() }
    }
  }

  /// Sekme görününce: ders açık değilse bekleyen katalog/içerik etkinleşir, sonra (ETag ile) yenileme istenir.
  private func catalogAppeared() {
    if nav.path.isEmpty { LearnCatalogStore.shared.applyPending() }
    Task { await LearnCatalogStore.shared.refreshIfDue(minInterval: 60) }
  }

  /// `salah://ogren/<bölüm>`: plandaki karşılığı açılır. Kapalı bölüm olduğu gibi kalır ("kapalı" ekranı).
  private func showSection() {
    guard nav.path.count == 1, case .section(let section) = nav.path[0], section != .recite, AppControlStore.shared.isOn(section.module) else { return }
    let state = LearnPlanState.live()
    nav.path = state.plan.routes(for: section, current: state.current)
  }

  /// -SalahDebugRoute learn|learn-course|learn-onboarding|learn-plan-ready|learn-check|learn-demo|learn-credits|learn-elifba|learn-elifba-lesson|learn-tajweed|learn-tajweed-lesson|learn-words|learn-words-lesson|learn-recite|learn-recite-verse|learn-recite-bench (Debug).
  private func openDebug() {
    guard !debugOpened, let mode = DebugLaunch.learn else { return }
    debugOpened = true
    let state = LearnPlanState.live()
    func routes(_ section: LearnSection) -> [LearnRoute] { state.plan.routes(for: section, current: state.current) }
    switch mode {
    case "learn-onboarding", "learn-plan-ready", "learn-check": nav.path = [.onboarding]
    #if DEBUG
    case "learn-demo": nav.path = [.demo]
    #endif
    case "learn-credits": nav.path = [.credits]
    case "learn": if let section = DebugLaunch.learnSection { nav.path = routes(section) }
    case "learn-course": nav.path = (state.current ?? state.plan.stages.last).map { [.stage($0.id)] } ?? []
    case "learn-elifba": nav.path = routes(.elifba)
    case "learn-elifba-lesson":
      // -SalahDebugLearnLesson <ders/alt ders>: ilk alt ders yerine bu alt ders (Debug).
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.elifba).first { nav.path = [.lesson(.elifba, id)] }
    case "learn-tajweed": nav.path = routes(.tajweed)
    case "learn-tajweed-lesson":
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.tajweed).first { nav.path = [.lesson(.tajweed, id)] }
    case "learn-recite": nav.path = [.section(.recite)]
    case "learn-recite-verse": nav.path = [.section(.recite), .recite(TopicRef(s: 1, a: 1))]
    #if DEBUG
    case "learn-recite-bench": nav.path = [.section(.recite), .reciteBench]
    #endif
    case "learn-words": nav.path = routes(.words)
    case "learn-words-lesson":
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnWordsPlan.order.first { nav.path = [.lesson(.words, id)] }
    default: nav.path = []
    }
  }
}
