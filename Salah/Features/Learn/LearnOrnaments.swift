import SwiftUI

// Kur'an Öğren motifleri: yalnız düz vektör çizim (gölge, parlama, renk geçişi yok). Geometri saf fonksiyonlarda, birim testli.

nonisolated enum LearnOrnaments {
  /// Sekiz köşeli yıldız: 16 nokta, dışta `r`, içte `r * inner` (dış hat Rub el-Hizb).
  static func starPoints(center: CGPoint, radius r: CGFloat, rotation: CGFloat = 0, inner: CGFloat = 0.76) -> [CGPoint] {
    (0..<16).map { i in
      let angle = CGFloat.pi / 8 * CGFloat(i) + rotation
      let rr = i % 2 == 1 ? r * inner : r
      return CGPoint(x: center.x + rr * cos(angle), y: center.y + rr * sin(angle))
    }
  }

  /// Şemse: `n` uçlu, 2n nokta.
  static func rosettePoints(center: CGPoint, radius r: CGFloat, points n: Int = 12, inner: CGFloat = 0.82) -> [CGPoint] {
    (0..<(n * 2)).map { i in
      let angle = CGFloat.pi / CGFloat(n) * CGFloat(i)
      let rr = i % 2 == 1 ? r * inner : r
      return CGPoint(x: center.x + rr * cos(angle), y: center.y + rr * sin(angle))
    }
  }

  /// Rub el-Hizb: iç içe iki kare (45 derece döndürülmüş), 4 + 4 nokta.
  static func rubSquares(center: CGPoint, radius r: CGFloat) -> [[CGPoint]] {
    [0, CGFloat.pi / 4].map { rot in
      (0..<4).map { i in
        let a = CGFloat.pi / 2 * CGFloat(i) + rot + CGFloat.pi / 4
        return CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
      }
    }
  }

  /// İki ucu sivri, altıgen benzeri kartuş (kapalı yol). Uç uzunluğu yüksekliğin yarısı.
  static func cartouche(in rect: CGRect, inset: CGFloat = 0) -> Path {
    let r = rect.insetBy(dx: inset, dy: inset)
    let tip = r.height / 2
    var p = Path()
    p.move(to: CGPoint(x: r.minX + tip, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - tip, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
    p.addLine(to: CGPoint(x: r.maxX - tip, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + tip, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.midY))
    p.closeSubpath()
    return p
  }

  /// Mihrap kemeri: altı düz, üstü sivri kemer (kapalı yol).
  static func mihrab(in rect: CGRect, rise: CGFloat = 12) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rise))
    p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + rise), control: CGPoint(x: rect.midX, y: rect.minY - rise))
    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    p.closeSubpath()
    return p
  }

  /// Sağdan sola dizilimde yatay ayna (yön işareti taşıyan motifler için).
  static func mirrored(_ points: [CGPoint], width: CGFloat) -> [CGPoint] {
    points.map { CGPoint(x: width - $0.x, y: $0.y) }
  }

  /// Rumi çizgi parçaları (başlangıçtan sona): uzun çizgi, yıldız, kısa çizgi. `rtl` ise ayna.
  static func rumiSegments(width: CGFloat, rtl: Bool) -> (long: ClosedRange<CGFloat>, star: CGFloat, short: ClosedRange<CGFloat>) {
    let long: ClosedRange<CGFloat> = 0...(width * 0.64)
    let star = width * 0.7
    let short: ClosedRange<CGFloat> = (width * 0.76)...width
    guard rtl else { return (long, star, short) }
    return ((width - long.upperBound)...(width - long.lowerBound), width - star, (width - short.upperBound)...(width - short.lowerBound))
  }

  static func polygon(_ points: [CGPoint]) -> Path {
    var p = Path()
    guard let first = points.first else { return p }
    p.move(to: first)
    for point in points.dropFirst() { p.addLine(to: point) }
    p.closeSubpath()
    return p
  }
}

// MARK: - Şekiller

nonisolated struct LearnStar: Shape {
  var rotation: CGFloat = .pi / 16
  func path(in rect: CGRect) -> Path {
    LearnOrnaments.polygon(LearnOrnaments.starPoints(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2, rotation: rotation))
  }
}

nonisolated struct LearnRosette: Shape {
  var points = 12
  func path(in rect: CGRect) -> Path {
    LearnOrnaments.polygon(LearnOrnaments.rosettePoints(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2, points: points))
  }
}

/// Rub el-Hizb çizgisi: `radiusRatio` kare köşelerinin dairesel yarıçapı (kutunun yarısına oranı).
nonisolated struct LearnRub: Shape {
  var radiusRatio: CGFloat = 1
  func path(in rect: CGRect) -> Path {
    var p = Path()
    for square in LearnOrnaments.rubSquares(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2 * radiusRatio) {
      p.addPath(LearnOrnaments.polygon(square))
    }
    return p
  }
}

nonisolated struct LearnCartouche: Shape {
  var inset: CGFloat = 0
  func path(in rect: CGRect) -> Path { LearnOrnaments.cartouche(in: rect, inset: inset) }
}

nonisolated struct LearnMihrab: Shape {
  var rise: CGFloat = 12
  func path(in rect: CGRect) -> Path { LearnOrnaments.mihrab(in: rect, rise: rise) }
}

// MARK: - Görünümler

/// Zemin deseni: 56 pt karo, Rub el-Hizb ve küçük yıldız, çok silik.
struct LearnPatternTile: View {
  let color: Color
  let opacity: Double
  static let cell: CGFloat = 56

  var body: some View {
    Canvas { ctx, size in
      let cell = Self.cell
      var tile = Path()
      for y in 0...Int(size.height / cell) + 1 {
        for x in 0...Int(size.width / cell) + 1 {
          let c = CGPoint(x: CGFloat(x) * cell + cell / 2, y: CGFloat(y) * cell + cell / 2)
          for square in LearnOrnaments.rubSquares(center: c, radius: 16) { tile.addPath(LearnOrnaments.polygon(square)) }
          tile.addPath(LearnOrnaments.polygon(LearnOrnaments.starPoints(center: c, radius: 7)))
          for corner in [CGPoint(x: -cell / 2, y: -cell / 2), CGPoint(x: cell / 2, y: -cell / 2), CGPoint(x: -cell / 2, y: cell / 2), CGPoint(x: cell / 2, y: cell / 2)] {
            for square in LearnOrnaments.rubSquares(center: CGPoint(x: c.x + corner.x, y: c.y + corner.y), radius: 16) { tile.addPath(LearnOrnaments.polygon(square)) }
          }
        }
      }
      ctx.stroke(tile, with: .color(color.opacity(opacity)), lineWidth: 1)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Başlık altı rumi çizgi: uzun çizgi, küçük yıldız, kısa çizgi (RTL'de aynalanır).
struct LearnRumiLine: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.layoutDirection) private var direction
  var width: CGFloat = 178

  var body: some View {
    let look = LearnLook(isDark: tokens.isDark)
    let seg = LearnOrnaments.rumiSegments(width: width, rtl: false)
    HStack(spacing: 0) {
      Rectangle().fill(look.gold).frame(width: seg.long.upperBound - seg.long.lowerBound, height: 1.5)
      LearnStar().fill(look.gold).frame(width: 10, height: 10).padding(.horizontal, 5)
      Rectangle().fill(look.gold).frame(width: seg.short.upperBound - seg.short.lowerBound - 10, height: 1.5)
    }
    .frame(width: width, alignment: .leading)
    .accessibilityHidden(true)
  }
}
