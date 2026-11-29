import SwiftUI

/// Tecvid: Diyanet Elifbâ tecvid dersleri, Mushaf işaretleri ve sure uygulamaları. Renkli ayet alıştırmaları (`learn-tajweed.json`) ilgili
/// dersin son alt dersine ek alıştırma olarak girer (`LearnDiyanetTajweedMap`). Tekrar kartları `tj:<ders>:<sure>:<ayet>`.
@MainActor
final class LearnTajweedProvider: LearnDiyanetProvider {
  init() { super.init(section: .tajweed) }

  override func lesson(id: String) async -> LearnLesson? {
    guard let ref = LearnDiyanetPlan.ref(id, section: section) else { return nil }
    var extras: [LearnStep] = [], cards: [String] = []
    if ref.isLastInChapter, let data = LearnCatalog.tajweed {
      var seen = Set<LearnTajweedBuilder.Key>(), keys: [LearnTajweedBuilder.Key] = []
      for lesson in LearnDiyanetTajweedMap.lessons(for: ref.chapter.key, data: data) {
        for key in LearnTajweedBuilder.verseKeys(lesson) where seen.insert(key).inserted { keys.append(key) }
      }
      if !keys.isEmpty {
        let verses = await LearnTajweedSource.segments(keys)
        if !verses.isEmpty {
          let names = LearnSurahNames.lookup(await LearnSurahNames.load())
          (extras, cards) = LearnDiyanetBuilder.tajweedExtras(chapter: ref.chapter.key, data: data, verses: verses, surahName: names)
        }
      }
    }
    return LearnDiyanetBuilder.lesson(ref, section: section, extras: extras, extraCards: cards)
  }

  override func reviewCard(id: String) async -> LearnReviewCard? {
    guard let data = LearnCatalog.tajweed else { return nil }
    let parts = id.split(separator: ":")
    guard parts.count == 4, let s = Int(parts[2]), let a = Int(parts[3]), let segments = await LearnTajweedSource.segments(.init(s: s, a: a)) else { return nil }
    return LearnTajweedBuilder.reviewCard(id: id, data: data, verses: [.init(s: s, a: a): segments])
  }
}
