import SwiftUI

/// Kelimeler bölümü (okuma kursu): namaz sureleri (8'erli yeni lemma dersleri), sonra sık kelimeler (10'arlı).
@MainActor
final class LearnWordsProvider: LearnSectionProvider {
  let section = LearnSection.words
  /// Önceki derslerden çeldirici havuzuna alınacak kelime sayısı.
  static let poolSize = 24

  var lessonOrder: [String] { LearnWordsPlan.order }

  func lesson(id: String) async -> LearnLesson? {
    let lessons = LearnWordsPlan.lessons
    guard let index = lessons.firstIndex(where: { $0.id == id }) else { return nil }
    var plan = lessons[index]

    var infos = await LearnWordSource.infos(plan.words.map(\.key))
    // Sık kelime: ilk örnek yüklenmediyse sıradaki örnek konum denenir.
    for i in plan.words.indices where infos[plan.words[i].key] == nil {
      for alt in plan.words[i].alternatives {
        let key = LearnWordKey(s: alt.s, a: alt.a, w: alt.w ?? 1)
        if let info = await LearnWordSource.info(key) {
          (plan.words[i].s, plan.words[i].a, plan.words[i].w) = (key.s, key.a, key.w)
          infos[key] = info
          break
        }
      }
    }
    guard !infos.isEmpty else { return nil }

    let recall = LearnToday.recall(index: index, lessons: lessons, due: LearnReviewStore.shared.due().map(\.id))
    let previous = Array(lessons[..<index].reversed().flatMap { $0.words.reversed() }.prefix(Self.poolSize)).map(\.key)
    for (key, info) in await LearnWordSource.infos(previous + recall.map(\.key)) where infos[key] == nil { infos[key] = info }

    let parts = LearnWordsPlan.readingParts(plan, in: lessons, data: LearnCatalog.words)
    let refs: [LearnWordsData.Ref] =
      if case .prayer = plan.kind { parts.map(\.ref) } else { plan.words.map { .init(s: $0.s, a: $0.a, w: nil) } }
    var verses: [LearnWordsData.Ref: [LearnWordInfo]] = [:]
    for ref in refs where verses[ref] == nil { verses[ref] = await LearnWordSource.verse(s: ref.s, a: ref.a) }

    let names = LearnSurahNames.lookup(await LearnSurahNames.load())
    return LearnWordsBuilder.lesson(
      plan, infos: infos, previous: previous, recall: recall, verses: verses, parts: parts, language: Localizer.shared.language.rawValue,
      surahName: names)
  }

  func reviewCard(id: String) async -> LearnReviewCard? {
    guard let key = LearnWordKey(cardID: id), let info = await LearnWordSource.info(key) else { return nil }
    return LearnWordsBuilder.reviewCard(
      id: id, info: info, reading: LearnWordReading.all[LearnWordReading.key(key)], language: Localizer.shared.language.rawValue)
  }

  func rootView() -> AnyView { AnyView(LearnWordsListView()) }
}

struct LearnWordsListView: View {
  @State private var names: [Int: String] = [:]

  var body: some View {
    let progress = LearnProgressStore.shared
    let lessons = LearnWordsPlan.lessons
    let lookup = LearnSurahNames.lookup(names)
    let known = LearnWordsPlan.passedLemmas(lessons) { progress.status(.words, $0) }

    var groups: [LearnListGroup] = []
    var seen: [String] = []
    for lesson in lessons {
      guard case .prayer(let group, _, _) = lesson.kind, !seen.contains(group) else { continue }
      seen.append(group)
      let rows = lessons.filter { if case .prayer(let g, _, _) = $0.kind { g == group } else { false } }
        .map { LearnListRow(id: $0.id, title: LearnWordsBuilder.title($0, surahName: lookup)) }
      let name = group == "ayat_kursi" ? t("learn.ayatKursi") : LearnWordsPlan.surah(of: group).map(lookup) ?? group
      let percent = LearnWordsPlan.coverage(group: group, passedLemmas: known).map { Int(($0 * 100).rounded()) } ?? 0
      groups.append(LearnListGroup(
        id: group, heading: seen.count == 1 ? t("learn.word.sectionPrayer") : nil, title: name, subtitle: t("learn.word.coverage", ["percent": percent]), rows: rows))
    }
    let frequent = lessons.filter { if case .frequent = $0.kind { true } else { false } }
    if !frequent.isEmpty {
      groups.append(LearnListGroup(
        id: "frequent", heading: t("learn.word.sectionFrequent"), title: nil, subtitle: nil,
        rows: frequent.map { LearnListRow(id: $0.id, title: LearnWordsBuilder.title($0, surahName: lookup)) }))
    }
    return LearnSectionListView(section: .words, order: LearnWordsPlan.order, groups: groups)
      .task { names = await LearnSurahNames.load() }
  }
}
