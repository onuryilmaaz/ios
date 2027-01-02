import Testing

@testable import Salah

struct SurahListTests {
  /// Sure adları sunucuya bağlı değil: paketteki liste eksiksizdir.
  @Test func bundledSurahListIsComplete() {
    let list = QuranService.bundledSurahs
    #expect(list.map(\.id) == Array(1...114))
    #expect(list.reduce(0) { $0 + $1.verse_count } == 6236)
    #expect(list.allSatisfy { !$0.name.isEmpty && $0.name_arabic?.isEmpty == false && $0.page_number != nil })
    #expect(list.first?.name == "Fâtiha")
    #expect(list.last?.name == "Nâs")
  }
}
