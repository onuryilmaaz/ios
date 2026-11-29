import SwiftUI

enum LearnRoute: Hashable {
  case section(LearnSection)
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
      LearnHubView()
        .navigationDestination(for: LearnRoute.self) { route in
          switch route {
          case .section(let section): LearnGate(section) { LearnSectionView(section: section) }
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
    .onChange(of: nav.path) { _, _ in showSection() }
  }

  /// `salah://ogren/<bölüm>` ve eski bölüm rotası: yolda o bölümün sekmesi açılır.
  private func showSection() {
    guard nav.path.count == 1, case .section(let section) = nav.path[0] else { return }
    LearnPathPrefs.shared.section = section
    nav.path = []
  }

  /// -SalahDebugRoute learn|learn-onboarding|learn-demo|learn-credits|learn-elifba|learn-elifba-lesson|learn-tajweed|learn-tajweed-lesson|learn-words|learn-words-lesson|learn-recite|learn-recite-verse|learn-recite-bench (Debug).
  private func openDebug() {
    guard !debugOpened, let mode = DebugLaunch.learn else { return }
    debugOpened = true
    switch mode {
    case "learn-onboarding": nav.path = [.onboarding]
    #if DEBUG
    case "learn-demo": nav.path = [.demo]
    #endif
    case "learn-credits": nav.path = [.credits]
    case "learn-elifba": nav.path = [.section(.elifba)]
    case "learn-elifba-lesson":
      // -SalahDebugLearnLesson <ders/alt ders>: ilk alt ders yerine bu alt ders (Debug).
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.elifba).first { nav.path = [.section(.elifba), .lesson(.elifba, id)] }
    case "learn-tajweed": nav.path = [.section(.tajweed)]
    case "learn-tajweed-lesson":
      if let id = UserDefaults.standard.string(forKey: "SalahDebugLearnLesson") ?? LearnDiyanetPlan.order(.tajweed).first { nav.path = [.section(.tajweed), .lesson(.tajweed, id)] }
    case "learn-recite": nav.path = [.section(.recite)]
    case "learn-recite-verse": nav.path = [.section(.recite), .recite(TopicRef(s: 1, a: 1))]
    #if DEBUG
    case "learn-recite-bench": nav.path = [.section(.recite), .reciteBench]
    #endif
    case "learn-words": nav.path = [.section(.words)]
    case "learn-words-lesson":
      if let id = LearnWordsPlan.order.first { nav.path = [.section(.words), .lesson(.words, id)] }
    default: nav.path = []
    }
  }
}
