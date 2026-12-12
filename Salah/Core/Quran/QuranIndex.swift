import Foundation

/// Mushaf sayfa ve cüz dizini (Medine mushafı, 604 sayfa). Veri `quran-pages.json`: her sayfanın ve cüzün ilk ayeti.
/// Saf yardımcı: ağ ya da depo yok.
struct QuranIndex: Sendable {
  struct Ref: Equatable, Hashable, Sendable {
    var surah: Int
    var verse: Int
  }

  /// Surelerin ayet sayıları (114 sure, toplam 6236).
  static let verseCounts: [Int] = [
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135, 112, 78, 118, 64, 77, 227,
    93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96,
    29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17,
    19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
  ]
  static let pageCount = 604
  static let juzCount = 30

  private let pages: [Ref]
  private let juzStarts: [Ref]

  init(pages: [[Int]], juz: [[Int]]) {
    self.pages = pages.compactMap { $0.count == 2 ? Ref(surah: $0[0], verse: $0[1]) : nil }
    self.juzStarts = juz.compactMap { $0.count == 2 ? Ref(surah: $0[0], verse: $0[1]) : nil }
  }

  private struct File: Decodable { var pages: [[Int]]; var juz: [[Int]] }

  static let shared: QuranIndex = {
    guard let url = Bundle.main.url(forResource: "quran-pages", withExtension: "json"), let data = try? Data(contentsOf: url),
      let file = try? JSONDecoder().decode(File.self, from: data), file.pages.count == pageCount, file.juz.count == juzCount
    else { return QuranIndex(pages: [], juz: []) }
    return QuranIndex(pages: file.pages, juz: file.juz)
  }()

  var isReady: Bool { pages.count == Self.pageCount && juzStarts.count == Self.juzCount }

  private static func before(_ a: Ref, _ b: Ref) -> Bool { (a.surah, a.verse) <= (b.surah, b.verse) }

  /// Ayetin içinde bulunduğu sayfa (1...604).
  func page(of surah: Int, _ verse: Int) -> Int {
    guard isReady else { return 1 }
    let target = Ref(surah: surah, verse: verse)
    var low = 0, high = pages.count - 1
    while low < high {
      let mid = (low + high + 1) / 2
      if Self.before(pages[mid], target) { low = mid } else { high = mid - 1 }
    }
    return low + 1
  }

  /// Ayetin cüzü (1...30).
  func juz(of surah: Int, _ verse: Int) -> Int {
    guard isReady else { return 1 }
    let target = Ref(surah: surah, verse: verse)
    return max(1, juzStarts.lastIndex { Self.before($0, target) }.map { $0 + 1 } ?? 1)
  }

  func juz(ofPage page: Int) -> Int {
    guard let start = range(page: page)?.start else { return 1 }
    return juz(of: start.surah, start.verse)
  }

  /// Sayfanın ilk ve son ayeti. Sayfa N'nin sonu, N+1'in başından bir önceki ayettir; 604. sayfa 114:6'da biter.
  func range(page: Int) -> (start: Ref, end: Ref)? {
    guard isReady, (1...Self.pageCount).contains(page) else { return nil }
    let start = pages[page - 1]
    guard page < Self.pageCount else { return (start, Ref(surah: 114, verse: 6)) }
    let next = pages[page]
    let end = next.verse > 1 ? Ref(surah: next.surah, verse: next.verse - 1) : Ref(surah: max(1, next.surah - 1), verse: Self.verseCounts[max(0, next.surah - 2)])
    return (start, end)
  }

  func juzStart(_ n: Int) -> Ref? { (1...Self.juzCount).contains(n) && isReady ? juzStarts[n - 1] : nil }
  func juzStartPage(_ n: Int) -> Int { juzStart(n).map { page(of: $0.surah, $0.verse) } ?? 1 }
  /// Surenin başladığı sayfa.
  func surahPage(_ surah: Int) -> Int { page(of: surah, 1) }
  func juz(ofSurah surah: Int) -> Int { juz(of: surah, 1) }

  /// Sayfanın ilk ayetinin (sure, ayet) sırası: Hızlı Git'te sayfa değişince.
  func pageStart(_ page: Int) -> Ref { range(page: page)?.start ?? Ref(surah: 1, verse: 1) }
}

extension QuranSearch {
  /// `2:255` ya da `2 255` biçimi: geçerli sure ve ayet numarası.
  static func reference(_ query: String) -> (surah: Int, verse: Int)? {
    let parts = normalize(query).split(whereSeparator: { $0 == ":" || $0 == " " || $0 == "." || $0 == "/" }).map(String.init)
    guard parts.count == 2, let surah = Int(parts[0]), let verse = Int(parts[1]), (1...114).contains(surah),
      (1...QuranIndex.verseCounts[surah - 1]).contains(verse) else { return nil }
    return (surah, verse)
  }
}
