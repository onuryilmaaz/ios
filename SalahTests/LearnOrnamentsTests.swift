import CoreGraphics
import Testing

@testable import Salah

@MainActor
struct LearnOrnamentsTests {
  @Test func starHasSixteenPoints() {
    let pts = LearnOrnaments.starPoints(center: .zero, radius: 10)
    #expect(pts.count == 16)
    let outer = hypot(pts[0].x, pts[0].y), inner = hypot(pts[1].x, pts[1].y)
    #expect(abs(outer - 10) < 0.001 && abs(inner - 7.6) < 0.001)
  }

  @Test func rosetteAndRubPointCounts() {
    #expect(LearnOrnaments.rosettePoints(center: .zero, radius: 5, points: 12).count == 24)
    let rub = LearnOrnaments.rubSquares(center: .zero, radius: 5)
    #expect(rub.count == 2 && rub.allSatisfy { $0.count == 4 })
  }

  @Test func cartoucheAndMihrabPathsAreClosed() {
    let rect = CGRect(x: 0, y: 0, width: 300, height: 60)
    for path in [LearnOrnaments.cartouche(in: rect), LearnOrnaments.cartouche(in: rect, inset: 5), LearnOrnaments.mihrab(in: rect)] {
      var closed = false
      path.forEach { if case .closeSubpath = $0 { closed = true } }
      #expect(closed)
      #expect(rect.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingRect))
    }
  }

  @Test func mirrorFlipsHorizontally() {
    let pts = [CGPoint(x: 10, y: 3), CGPoint(x: 90, y: 7)]
    let m = LearnOrnaments.mirrored(pts, width: 100)
    #expect(m[0] == CGPoint(x: 90, y: 3) && m[1] == CGPoint(x: 10, y: 7))
    #expect(LearnOrnaments.mirrored(m, width: 100) == pts)
    let ltr = LearnOrnaments.rumiSegments(width: 100, rtl: false), rtl = LearnOrnaments.rumiSegments(width: 100, rtl: true)
    #expect(abs(ltr.star + rtl.star - 100) < 0.001)
    #expect(abs(ltr.long.lowerBound - (100 - rtl.long.upperBound)) < 0.001)
  }

  @Test func lookStoreDefaultsToTezhipAndColorsDiffer() {
    #expect(LearnLookStyle.allCases == [.tezhip, .cini])
    #expect(LearnLook(style: .tezhip, isDark: false).canvas != LearnLook(style: .cini, isDark: false).canvas)
  }
}
