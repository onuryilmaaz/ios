import Foundation
import Testing
@testable import Salah

@MainActor
struct QuranIndexTests {
  let index = QuranIndex.shared

  @Test func dataIsComplete() {
    #expect(index.isReady)
    #expect(QuranIndex.verseCounts.count == 114 && QuranIndex.verseCounts.reduce(0, +) == 6236)
  }
  @Test func pageRanges() throws {
    let first = try #require(index.range(page: 1))
    #expect(first.start == .init(surah: 1, verse: 1) && first.end == .init(surah: 1, verse: 7))
    let second = try #require(index.range(page: 2))
    #expect(second.start == .init(surah: 2, verse: 1) && second.end == .init(surah: 2, verse: 5))
    let last = try #require(index.range(page: 604))
    #expect(last.start == .init(surah: 112, verse: 1) && last.end == .init(surah: 114, verse: 6))
    #expect(index.range(page: 0) == nil && index.range(page: 605) == nil)
  }
  @Test func juzAndPages() {
    #expect(index.juzStart(2) == .init(surah: 2, verse: 142))
    #expect(index.juzStartPage(2) == 22 && index.juzStartPage(1) == 1)
    #expect(index.page(of: 36, 1) == 440 && index.juz(of: 36, 1) == 22)
    #expect(index.page(of: 114, 6) == 604 && index.juz(of: 114, 6) == 30)
    #expect(index.juz(ofPage: 22) == 2 && index.juz(ofPage: 1) == 1)
  }
  @Test func pagesAreContiguous() throws {
    var previousEnd = QuranIndex.Ref(surah: 0, verse: 0)
    for page in 1...604 {
      let range = try #require(index.range(page: page))
      let expected = previousEnd.surah == 0 ? QuranIndex.Ref(surah: 1, verse: 1)
        : previousEnd.verse < QuranIndex.verseCounts[previousEnd.surah - 1] ? .init(surah: previousEnd.surah, verse: previousEnd.verse + 1) : .init(surah: previousEnd.surah + 1, verse: 1)
      #expect(range.start == expected)
      previousEnd = range.end
    }
  }
  @Test func verseReferenceSearch() {
    #expect(QuranSearch.reference("2:255")?.surah == 2 && QuranSearch.reference("2 255")?.verse == 255)
    #expect(QuranSearch.reference("2:300") == nil && QuranSearch.reference("115:1") == nil && QuranSearch.reference("bakara") == nil)
  }
  @Test func bookmarksAndNotes() {
    var saved: [String: String] = [:]
    let marks = QuranBookmarkStore(get: { _ in nil }, write: { saved[$0] = $1 })
    #expect(marks.toggle(2, 255) && marks.contains(2, 255))
    #expect(!marks.toggle(2, 255) && marks.items.isEmpty)
    let notes = QuranNoteStore(get: { _ in nil }, write: { saved[$0] = $1 })
    notes.set(1, 1, text: "  a  ")
    notes.set(1, 1, text: "b")
    #expect(notes.items.count == 1 && notes.note(1, 1)?.text == "b")
    notes.set(1, 1, text: "   ")
    #expect(notes.items.isEmpty && saved["QURAN_NOTES_V1"] == "[]")
  }
  @Test func latinIsSeparateFromArabic() {
    let old = [#"{"showArabic":false,"translationScale":1.3,"arabicScale":0.9}"#]
    let store = QuranReadingStore(get: { $0 == "QURAN_SETTINGS_V2" ? old[0] : nil }, write: { _, _ in })
    #expect(!store.settings.showLatin && store.settings.latinScale == 1.3)
    store.updateSettings { $0.translationScale = 0.8 }
    #expect(store.settings.latinScale == 1.3)
    store.updateSettings { $0.toggle(\.showArabic, hasLatin: true) }
    #expect(store.settings.showArabic && !store.settings.showLatin)
    store.updateSettings { $0.toggle(\.showLatin, hasLatin: true) }
    store.updateSettings { $0.toggle(\.showArabic, hasLatin: true) }
    store.updateSettings { $0.toggle(\.showTranslation, hasLatin: true) }
    store.updateSettings { $0.toggle(\.showLatin, hasLatin: true) } // Son yazı kapanmaz.
    #expect(store.settings.showLatin && !store.settings.showArabic && !store.settings.showTranslation)
    var meal = QuranReadingSettings()
    meal.showArabic = false
    meal.toggle(\.showTranslation, hasLatin: false) // Okunuş yoksa Latin sayılmaz.
    #expect(meal.showTranslation)
  }
  @Test func settingsMigrateAndFavorites() {
    let entries = ["QURAN_SETTINGS_V2": #"{"fontSize":"lg"}"#, "QURAN_FAVORITE_SURAHS": "[18,18,200,1]", "QURAN_RECITER": "ea.husary"]
    let store = QuranReadingStore(get: { entries[$0] }, write: { _, _ in })
    #expect(store.settings.translationScale == 1.18 && store.settings.arabicScale == 1.18 && store.settings.showTranslation)
    #expect(store.favoriteSurahs == [18, 1] && store.reciter == "ea.husary")
    let empty = QuranReadingStore(get: { _ in nil }, write: { _, _ in })
    #expect(empty.favoriteSurahs == [36, 56, 67] && empty.reciter == "ar.alafasy")
    // Altıdan fazla sure eklenebilir ve yeniden açılışta korunur.
    var saved: [String: String] = [:]
    QuranReadingStore(get: { saved[$0] }, write: { saved[$0] = $1 }).setFavorites(Array(1...9))
    #expect(QuranReadingStore(get: { saved[$0] }, write: { _, _ in }).favoriteSurahs == Array(1...9))
  }
}
