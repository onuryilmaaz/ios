import Foundation
import Testing
@testable import Salah

struct LockVersesTests {
  @Test func poolDecodesAndIsNotEmpty() throws {
    let url = try #require(Bundle(for: BundleToken.self).url(forResource: "lockVerses", withExtension: "json")
      ?? Bundle.main.url(forResource: "lockVerses", withExtension: "json"))
    let refs = LockVerses.pool(from: try Data(contentsOf: url))
    #expect(!refs.isEmpty)
    #expect(refs.allSatisfy { $0.s > 0 && $0.a > 0 })
  }

  @Test func shuffleIsDeterministicAndDiffersByDate() {
    let refs = (1...28).map { TopicRef(s: 2, a: $0) }
    let a = LockVerses.order(refs, date: "2026-11-30")
    #expect(a == LockVerses.order(refs, date: "2026-11-30"))
    #expect(a != LockVerses.order(refs, date: "2026-12-01"))
    #expect(Set(a.map(\.id)) == Set(refs.map(\.id)))
  }

  @Test func hourMapsToItemIndex() {
    #expect(LockVerses.index(hour: 5, count: 28) == 5)
    #expect(LockVerses.index(hour: 23, count: 10) == 3)
    #expect(LockVerses.index(hour: 3, count: 0) == nil)
  }

  @Test func dateMismatchFallsBack() {
    #expect(LockVerses.index(storedDate: "2026-11-30", day: "2026-11-30", hour: 7, count: 24) == 7)
    #expect(LockVerses.index(storedDate: "2026-11-29", day: "2026-11-30", hour: 7, count: 24) == nil)
  }
}

private final class BundleToken {}
