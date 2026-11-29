import SwiftUI

/// Okumayı öğren (Elif-Ba): 8 ünite altında 29 ders. İçerik `elifba.json`; sesler pakette (`elifba/<öğe-id>.m4a`), kelime sesi quran.com.
@MainActor
final class LearnElifbaProvider: LearnSectionProvider {
  let section = LearnSection.elifba

  var lessonOrder: [String] { LearnElifbaPlan.order }

  func lesson(id: String) async -> LearnLesson? {
    guard let data = LearnCatalog.elifba else { return nil }
    return LearnElifbaBuilder.lesson(id: id, data: data)
  }

  func reviewCard(id: String) async -> LearnReviewCard? {
    guard let data = LearnCatalog.elifba else { return nil }
    return LearnElifbaBuilder.reviewCard(id: id, data: data)
  }

  func rootView() -> AnyView { AnyView(LearnElifbaListView()) }
}

struct LearnElifbaListView: View {
  var body: some View {
    let data = LearnCatalog.elifba
    let groups = (data?.units ?? []).map { unit in
      LearnListGroup(
        id: unit.id, heading: nil, title: t("elifba.unit.\(unit.id).title"), subtitle: t("elifba.unit.\(unit.id).desc"),
        rows: unit.lessons.map { LearnListRow(id: $0.id, title: LearnElifbaBuilder.title($0.id)) })
    }
    LearnSectionListView(section: .elifba, order: LearnElifbaPlan.order, groups: groups)
  }
}
