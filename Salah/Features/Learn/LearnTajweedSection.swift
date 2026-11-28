import SwiftUI

/// Tecvid bölümü: 3 seviye altında 12 ders. İçerik `learn-tajweed.json` + quran.com tecvid renkli ayetler.
@MainActor
final class LearnTajweedProvider: LearnSectionProvider {
  let section = LearnSection.tajweed

  static var sortedLessons: [LearnTajweedData.Lesson] { (LearnCatalog.tajweed?.lessons ?? []).sorted { ($0.order ?? 0) < ($1.order ?? 0) } }
  var lessonOrder: [String] { Self.sortedLessons.map(\.id) }

  func lesson(id: String) async -> LearnLesson? {
    guard let data = LearnCatalog.tajweed, let lesson = data.lessons.first(where: { $0.id == id }) else { return nil }
    let verses = await LearnTajweedSource.segments(LearnTajweedBuilder.verseKeys(lesson))
    guard !verses.isEmpty else { return nil }
    let names = LearnSurahNames.lookup(await LearnSurahNames.load())
    return LearnTajweedBuilder.lesson(lesson, data: data, verses: verses, surahName: names)
  }

  func reviewCard(id: String) async -> LearnReviewCard? {
    guard let data = LearnCatalog.tajweed else { return nil }
    let parts = id.split(separator: ":")
    guard parts.count == 4, let s = Int(parts[2]), let a = Int(parts[3]), let segments = await LearnTajweedSource.segments(.init(s: s, a: a)) else { return nil }
    return LearnTajweedBuilder.reviewCard(id: id, data: data, verses: [.init(s: s, a: a): segments])
  }

  func rootView() -> AnyView { AnyView(LearnTajweedListView()) }
}

struct LearnTajweedListView: View {
  var body: some View {
    let lessons = LearnTajweedProvider.sortedLessons
    let language = Localizer.shared.language.rawValue
    let levels = Array(Set(lessons.map { $0.level ?? 1 })).sorted()
    let groups = levels.map { level in
      LearnListGroup(
        id: "level\(level)", title: t("learn.level", ["level": level]), subtitle: nil,
        rows: lessons.filter { ($0.level ?? 1) == level }.map { LearnListRow(id: $0.id, title: LearnCatalog.text($0.title, language: language) ?? $0.id) })
    }
    LearnSectionListView(section: .tajweed, order: lessons.map(\.id), groups: groups)
  }
}
