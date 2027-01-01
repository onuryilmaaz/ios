import SwiftUI

enum LearnRoute: Hashable {
  case section(LearnSection)
  /// Kurs yolu (tam ekran).
  case course(LearnSection)
  case lesson(LearnSection, String)
  case onboarding
  case review
  case credits
  case recite(TopicRef)
  /// Yol ekranındaki ünite tekrarı (bölüm, ünite kimliği).
  case unitReview(LearnSection, String)
  /// Tekrar kartı yokken ünitenin bir dersi, ilerleme kaydı olmadan (bölüm, ders kimliği).
  case practice(LearnSection, String)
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
          case .course(let section): LearnGate(section) { LearnCourseView(section: section) }
          case .lesson(let section, let id): LearnGate(section) { LearnLessonLoaderView(section: section, lessonID: id) }
          case .onboarding: LearnGate { LearnOnboardingView() }
          case .review: LearnGate { LearnReviewSessionView() }
          case .credits: LearnGate { LearnCreditsView() }
          case .recite(let ref): LearnGate(.recite) { ReciteReadingView(target: ref) }
          case .unitReview(let section, let id):
            LearnGate(section) { LearnReviewSessionView(unit: LearnPath.units(section).first { $0.id == id }) }
          case .practice(let section, let id): LearnGate(section) { LearnLessonLoaderView(section: section, lessonID: id, practice: true) }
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

  /// `salah://ogren/<bölüm>` ve eski bölüm rotası: o kursun yolu tam ekran açılır.
  private func showSection() {
    guard nav.path.count == 1, case .section(let section) = nav.path[0] else { return }
    nav.path = [.course(section)]
  }

  /// -SalahDebugRoute learn|learn-course|learn-onboarding|learn-demo|learn-credits|learn-elifba|learn-elifba-lesson|learn-tajweed|learn-tajweed-lesson|learn-words|learn-words-lesson|learn-recite|learn-recite-verse|learn-recite-bench (Debug).
  private func openDebug() {
    guard !debugOpened, let mode = DebugLaunch.learn else { return }
    debugOpened = true
    switch mode {
    case "learn-onboarding": nav.path = [.onboarding]
    #if DEBUG
    case "learn-demo": nav.path = [.demo]
    #endif
    case "learn-credits": nav.path = [.credits]
    case "learn": if let section = DebugLaunch.learnSection { nav.path = [.course(section)] }
    case "learn-course": nav.path = [.course(DebugLaunch.learnSection ?? .elifba)]
    case "learn-elifba": nav.path = [.course(.elifba)]
    case "learn-elifba-lesson":
      // -SalahDebugLearnLesson <ders/alt ders>: ilk alt ders yerine bu alt ders (Debug).
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.elifba).first { nav.path = [.course(.elifba), .lesson(.elifba, id)] }
    case "learn-tajweed": nav.path = [.course(.tajweed)]
    case "learn-tajweed-lesson":
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.tajweed).first { nav.path = [.course(.tajweed), .lesson(.tajweed, id)] }
    case "learn-recite": nav.path = [.course(.recite)]
    case "learn-recite-verse": nav.path = [.course(.recite), .recite(TopicRef(s: 1, a: 1))]
    #if DEBUG
    case "learn-recite-bench": nav.path = [.course(.recite), .reciteBench]
    #endif
    case "learn-words": nav.path = [.course(.words)]
    case "learn-words-lesson":
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnWordsPlan.order.first { nav.path = [.course(.words), .lesson(.words, id)] }
    default: nav.path = []
    }
  }
}
