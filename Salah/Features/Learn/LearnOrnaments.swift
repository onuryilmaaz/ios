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

  /// İki düğüm arasındaki S eğrisi üzerinde (`t` 0...1) nokta; `LearnPathLine` ile aynı kontrol noktaları.
  static func curvePoint(from a: CGPoint, to b: CGPoint, step: CGFloat, t: CGFloat) -> CGPoint {
    let c1 = CGPoint(x: a.x, y: a.y + step * 0.5), c2 = CGPoint(x: b.x, y: b.y - step * 0.5)
    let u = 1 - t
    let x = u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x
    let y = u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y
    return CGPoint(x: x, y: y)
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

/// Yol çizgisi yerine küçük rozet noktalar: `progress` kadarı çizilir (animasyonla dolar).
nonisolated struct LearnPathDots: Shape {
  var dx0: CGFloat
  var dx1: CGFloat
  var step: CGFloat
  var progress: CGFloat = 1
  static let count = 16

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    var p = Path()
    let a = CGPoint(x: rect.midX + dx0, y: rect.midY), b = CGPoint(x: rect.midX + dx1, y: rect.midY + step)
    for k in 1..<Self.count {
      let t = CGFloat(k) / CGFloat(Self.count)
      guard t <= progress + 0.0001 else { break }
      let c = LearnOrnaments.curvePoint(from: a, to: b, step: step, t: t)
      p.addPath(LearnOrnaments.polygon(LearnOrnaments.rosettePoints(center: c, radius: 3.6, points: 4)))
    }
    return p
  }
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

/// Düğümün çevresindeki 12 küçük yıldız çelengi (yavaşça döner; hareketi azalt açıksa durur).
struct LearnWreath: View {
  let color: Color
  var radius: CGFloat = 52
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var angle = 0.0

  var body: some View {
    Canvas { ctx, size in
      let c = CGPoint(x: size.width / 2, y: size.height / 2)
      for i in 0..<12 {
        let a = CGFloat.pi / 6 * CGFloat(i)
        let at = CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
        ctx.fill(LearnOrnaments.polygon(LearnOrnaments.starPoints(center: at, radius: 3.4)), with: .color(color.opacity(0.9)))
      }
    }
    .frame(width: radius * 2 + 12, height: radius * 2 + 12)
    .rotationEffect(.degrees(angle))
    .allowsHitTesting(false)
    .task {
      guard !reduceMotion else { return }
      withAnimation(.linear(duration: 28).repeatForever(autoreverses: false)) { angle = 360 }
    }
  }
}
