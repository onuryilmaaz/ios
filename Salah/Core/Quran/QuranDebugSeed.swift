import Foundation

#if DEBUG
/// Yalnız Debug ekran görüntüsü: izole oturumda (yazma yok) örnek okuma konumu, işaret ve not.
enum QuranDebugSeed {
  static func apply(_ mode: String) {
    guard DebugLaunch.isIsolated else { return }
    let reading = QuranReadingStore.shared
    if ["home", "browse-surah", "notes", "bookmarks"].contains(mode) {
      reading.setLastRead(surahId: 36, name: "Yasin", verse: 12, now: Date().addingTimeInterval(-86_400))
      reading.setPage(442)
    }
    if mode == "bookmarks" {
      reading.toggleMark(page: 255, line: 6)
      let marks = QuranBookmarkStore.shared
      marks.toggle(1, 2, now: Date().addingTimeInterval(-7200))
      marks.toggle(1, 5, now: Date().addingTimeInterval(-86_400 * 3))
      marks.toggle(36, 1, now: Date().addingTimeInterval(-86_400 * 9))
    }
    if mode == "notes" {
      let notes = QuranNoteStore.shared
      notes.set(1, 6, text: "Doğru yola iletmesi için her namazda tekrar edilen dua.", now: Date().addingTimeInterval(-3600))
      notes.set(36, 1, text: "Cuma günü okunacak; ailece oturup meal ile birlikte.", now: Date().addingTimeInterval(-86_400 * 2))
    }
    if mode == "detail" {
      QuranBookmarkStore.shared.toggle(1, 2)
      QuranNoteStore.shared.set(1, 3, text: "Not örneği")
    }
  }
}
#endif
