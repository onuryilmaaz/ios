import Testing
import UIKit
@testable import Salah

@MainActor
struct OverlayWindowTests {
  @Test func rootViewPassesTouchesThrough() {
    let root = UIView()
    let card = UIView()
    root.addSubview(card)
    #expect(PassthroughWindow.passes(root, root: root))
    #expect(!PassthroughWindow.passes(card, root: root))
  }

  @Test func insightsResetClearsData() {
    InsightsStore.shared.reset()
    #expect(InsightsStore.shared.history == nil)
    #expect(InsightsStore.shared.recaps.isEmpty)
    #expect(InsightsStore.shared.quran == nil)
  }
}
