import SwiftUI

/// Plus sahnesi: onaylı prototipin (`.orkestra/paywall/index.html`) çiziminin Canvas karşılığı. Android `PlusScene`.
/// Sayılar ve sıra prototiple birebirdir; `q` sahnenin ölçeği (başlığın üst kenarı / 0.545).
struct PlusSceneClock: Equatable {
  /// Gökyüzü sırası: 0 imsak, 1 öğle, 2 ikindi, 3 akşam, 4 yatsı.
  var from = 4
  var cur = 0
  var since = Date()
  /// Mihrap açılışının başlangıcı; nil: açılış yok.
  var open0: Date?
  var wonAt: Date?

  static let hold = 4.6
  static let turn = 1.5
}

struct PlusScene: View {
  let clock: PlusSceneClock
  /// Başlığın üst kenarı.
  let copyTop: CGFloat
  var calm = false
  /// Arka planda çizim durur.
  var paused = false
  /// Sıradaki sahneye geçmeden önce şekil solar (kendiliğinden geçiş açıkken).
  var fades = true
  /// Üyelik ekranı: şekil yerine sekiz köşeli yıldız, güneş ve yıldız konumları sahne ölçeğine göre.
  var member = false

  var body: some View {
    TimelineView(.animation(minimumInterval: nil, paused: calm || paused)) { timeline in
      Canvas { context, size in
        PlusPainter(clock: clock, q: copyTop / 0.545, size: size, now: timeline.date, calm: calm, fades: fades, member: member).draw(context)
      }
    }
    // Sahne bir resim: sağdan sola dillerde aynalanmaz.
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}

private struct RGB {
  var r, g, b: Double
  init(_ hex: UInt32) {
    r = Double((hex >> 16) & 255); g = Double((hex >> 8) & 255); b = Double(hex & 255)
  }
  init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
  func mix(_ o: RGB, _ k: Double) -> RGB { RGB(r + (o.r - r) * k, g + (o.g - g) * k, b + (o.b - b) * k) }
  var color: Color { Color(red: r.rounded() / 255, green: g.rounded() / 255, blue: b.rounded() / 255) }
}

private struct Sky {
  let sky, hill, wall: [RGB]
  let sun, moon: CGPoint
  let night, lit: Double
  let glow: RGB

  static func make(_ sky: [UInt32], _ hill: [UInt32], _ wall: [UInt32], _ sun: (Double, Double), _ moon: (Double, Double), _ night: Double, _ lit: Double, _ glow: UInt32) -> Sky {
    Sky(sky: sky.map { RGB($0) }, hill: hill.map { RGB($0) }, wall: wall.map { RGB($0) }, sun: CGPoint(x: sun.0, y: sun.1),
      moon: CGPoint(x: moon.0, y: moon.1), night: night, lit: lit, glow: RGB(glow))
  }

  static let all: [Sky] = [
    make([0x0b2438, 0x3f5f78, 0xf0ab90], [0x51697a, 0x1d4350], [0x0b2b33, 0x4d5a68], (0.2, 0.53), (0.84, 0.13), 0.75, 0.9, 0xffd0a8),
    make([0x1b7f88, 0x6dbfb6, 0xeaf3d9], [0x8fc4b2, 0x2f7a6c], [0x12514c, 0xd9d9b4], (0.8, 0.13), (0.2, 0.8), 0, 0, 0xfffbe0),
    make([0x2c7a74, 0xb9b877, 0xfbd88d], [0xb3a566, 0x3f6a4c], [0x224a3c, 0xedc877], (0.86, 0.32), (0.1, 0.8), 0, 0.1, 0xffe9ab),
    make([0x2b1638, 0x9c3a4d, 0xfb9f58], [0x7b3550, 0x3a2140], [0x1d1429, 0xa34a45], (0.7, 0.535), (0.14, 0.3), 0.35, 0.9, 0xffc07a),
    make([0x02131a, 0x07302f, 0x1a6156], [0x0f4a43, 0x07302d], [0x031a1a, 0x1c5a50], (0.5, 0.95), (0.8, 0.14), 1, 1, 0xffe9b8),
  ]
}

/// Yıldızların çizdiği şekiller: -1..1 kutusunda çizgi grupları.
private enum Figure {
  static let star8: [CGPoint] = (0..<17).map { i in
    let r = i % 2 == 1 ? 0.5 : 0.86, a = Double(i) * .pi / 8 - .pi / 2
    return CGPoint(x: r * cos(a), y: r * sin(a))
  }
  private static func lines(_ raw: [[(Double, Double)]]) -> [[CGPoint]] { raw.map { $0.map { CGPoint(x: $0.0, y: $0.1) } } }
  static let all: [[[CGPoint]]] = [
    lines([[(0, -0.35), (-0.4, -0.55), (-0.9, -0.45), (-0.9, 0.45), (-0.4, 0.35), (0, 0.55), (0.4, 0.35), (0.9, 0.45), (0.9, -0.45), (0.4, -0.55), (0, -0.35), (0, 0.55)],
      [(-0.65, -0.2), (-0.25, -0.22)], [(0.25, -0.22), (0.65, -0.2)], [(-0.65, 0.08), (-0.25, 0.06)], [(0.25, 0.06), (0.65, 0.08)]]),
    lines([[(-0.85, -0.6), (0.85, -0.6), (0.95, -0.45), (0.95, 0.3), (0.85, 0.45), (-0.1, 0.45), (-0.45, 0.8), (-0.45, 0.45), (-0.85, 0.45), (-0.95, 0.3), (-0.95, -0.45), (-0.85, -0.6)],
      [(0, -0.4), (0.1, -0.17), (0.33, -0.07), (0.1, 0.03), (0, 0.26), (-0.1, 0.03), (-0.33, -0.07), (-0.1, -0.17), (0, -0.4)]]),
    lines([[(-0.9, 0.6), (0.95, 0.6)], [(-0.7, 0.6), (-0.7, 0.2), (-0.4, 0.2), (-0.4, 0.6)], [(-0.15, 0.6), (-0.15, -0.12), (0.15, -0.12), (0.15, 0.6)],
      [(0.4, 0.6), (0.4, -0.42), (0.7, -0.42), (0.7, 0.6)], [(-0.8, -0.12), (-0.25, -0.42), (0.2, -0.5), (0.8, -0.88)]]),
    lines([[(-0.8, -0.7), (-0.7, -0.8), (0.7, -0.8), (0.8, -0.7), (0.8, 0.7), (0.7, 0.8), (-0.7, 0.8), (-0.8, 0.7), (-0.8, -0.7)],
      [(-0.8, -0.05), (0.8, -0.05)], [(0, -0.05), (0, 0.8)], [(-0.5, -0.42), (0.45, -0.42)], [(-0.55, 0.38), (-0.25, 0.38)], [(0.25, 0.25), (0.4, 0.42), (0.6, 0.18)]]),
    [star8] + lines([[(0, -0.42), (0.3, -0.3), (0.42, 0), (0.3, 0.3), (0, 0.42), (-0.3, 0.3), (-0.42, 0), (-0.3, -0.3), (0, -0.42)]]),
  ]
}

/// Prototipteki tohumlu rastgele sayılar: yıldızlar ve ışık tozu her açılışta aynı yerde.
private enum Field {
  static let both: (stars: [[Double]], dust: [[Double]]) = {
    var s = 7.0
    func rnd() -> Double {
      s = (s * 16807).truncatingRemainder(dividingBy: 2147483647)
      return s / 2147483647
    }
    var stars: [[Double]] = [], dust: [[Double]] = []
    for _ in 0..<110 {
      let x = rnd(), y = rnd() * 0.52, r = 0.4 + rnd() * 1.3, f = rnd() * 6.3
      stars.append([x, y, r, f])
    }
    for _ in 0..<90 {
      let a = rnd() * 6.28, d = 0.35 + rnd() * 0.9, r = 1 + rnd() * 2.4, f = rnd()
      dust.append([a, d, r, f])
    }
    return (stars, dust)
  }()
}

private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func ease(_ k: Double) -> Double { k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2 }
private func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, v)) }
private let nightColor = Color(hex: 0x04211f)

private struct PlusPainter {
  let clock: PlusSceneClock
  let q: CGFloat
  let size: CGSize
  let now: Date
  let calm, fades, member: Bool

  func draw(_ base: GraphicsContext) {
    let W = Double(size.width), H = Double(size.height), Q = Double(q)
    guard W > 0, H > 0, Q > 0 else { return }
    let skyH = member ? Q : H
    var g = base
    let el = now.timeIntervalSince(clock.since)
    let k = calm ? 1 : ease(clamp(el / PlusSceneClock.turn))
    let a = Sky.all[clock.from], b = Sky.all[clock.cur]
    func c(_ p: KeyPath<Sky, [RGB]>, _ i: Int) -> Color { a[keyPath: p][i].mix(b[keyPath: p][i], k).color }
    func v(_ p: KeyPath<Sky, Double>) -> Double { lerp(a[keyPath: p], b[keyPath: p], k) }
    let night = v(\.night), lit = v(\.lit), glow = a.glow.mix(b.glow, k).color, Y = Q * 0.5
    let won: Double = clock.wonAt.map { calm ? 1 : clamp(now.timeIntervalSince($0) / 2.4) } ?? 0
    let tm = calm ? 0 : now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
    let wrap = clock.cur < clock.from
    let sp = wrap
      ? CGPoint(x: lerp(a.sun.x, b.sun.x, k), y: lerp(0.95, b.sun.y, k))
      : CGPoint(x: lerp(a.sun.x, b.sun.x, k), y: lerp(a.sun.y, b.sun.y, k) - sin(k * .pi) * 0.03)
    let sunX = night > 0.9 ? 0.8 : Double(sp.x)

    let all = Path(CGRect(x: 0, y: 0, width: W, height: H))
    g.fill(all, with: .linearGradient(Gradient(stops: [.init(color: c(\.sky, 0), location: 0), .init(color: c(\.sky, 1), location: 0.58), .init(color: c(\.sky, 2), location: 1)]),
      startPoint: .zero, endPoint: CGPoint(x: 0, y: Y)))

    // Girih gülü: gökyüzünde yavaşça dönen ince ağ.
    var rose = g
    rose.translateBy(x: W / 2, y: Q * 0.25)
    rose.opacity = 0.12 + won * 0.45
    for r in 0..<2 {
      rose.rotate(by: .radians((r % 2 == 1 ? -1.0 : 1.0) * (tm * 0.018 + won * 1.2) + Double(r) * 0.13))
      let R = W * (0.3 + Double(r) * 0.17) * (1 + won * 0.12)
      for _ in 0..<4 {
        rose.rotate(by: .radians(.pi / 8))
        rose.stroke(Path(CGRect(x: -R * 0.71, y: -R * 0.71, width: R * 1.42, height: R * 1.42)), with: .color(glow), lineWidth: 0.8)
      }
    }
    if night > 0.02 {
      let color = Color(hex: 0xfff8e4)
      for s in Field.both.stars {
        let x = s[0], y = s[1], r = s[2], f = s[3]
        var star = g
        star.opacity = night * (0.45 + 0.55 * pow(sin(tm * 1.6 + f), 2))
        star.fill(circle(x * W, y * skyH, r), with: .color(color))
      }
    }

    // Güneş ve hilal.
    if sp.y < 0.62 {
      let x = Double(sp.x) * W, y = Double(sp.y) * skyH, r = W * 0.062 * (member ? 0.8 : 1)
      for (m, o) in [(3.4, 0.1), (2.1, 0.16), (1.45, 0.24)] {
        var halo = g
        halo.opacity = o
        halo.fill(circle(x, y, r * m), with: .color(glow))
      }
      g.fill(circle(x, y, r), with: .color(glow))
    }
    let mp = CGPoint(x: lerp(a.moon.x, b.moon.x, k) * W, y: lerp(a.moon.y, b.moon.y, k) * skyH), mr = W * 0.055
    var moon = g
    moon.opacity = clamp(night * 1.3)
    moon.translateBy(x: mp.x, y: mp.y)
    moon.rotate(by: .radians(-0.35))
    var crescent = Path()
    crescent.addArc(center: .zero, radius: mr, startAngle: .radians(0.978), endAngle: .radians(5.305), clockwise: false)
    crescent.addArc(center: CGPoint(x: mr * 0.53, y: 0), radius: mr * 0.83, startAngle: .radians(-1.537), endAngle: .radians(1.537), clockwise: true)
    moon.fill(crescent, with: .color(Color(hex: 0xfff1cf)))

    // Kuşlar gündüz.
    if night < 0.4 {
      var birds = g
      birds.opacity = clamp(1 - night * 2.5)
      for i in 0..<6 {
        let n = Double(i)
        let x = ((tm * 0.018 + n * 0.045 + 0.1).truncatingRemainder(dividingBy: 1.2) - 0.1) * W
        let y = Q * (0.36 + 0.018 * sin(n * 2.1 + tm * 0.4)), f = sin(tm * 6 + n) * 2.5
        var p = Path()
        p.move(to: CGPoint(x: x - 6, y: y - f))
        p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - 2, y: y - 2))
        p.addQuadCurve(to: CGPoint(x: x + 6, y: y - f), control: CGPoint(x: x + 2, y: y - 2))
        birds.stroke(p, with: .color(c(\.wall, 0)), lineWidth: 1.5)
      }
    }
    let wallB = a.wall[0].mix(a.wall[1], 0.6).mix(b.wall[0].mix(b.wall[1], 0.6), k).color
    let par = (Double(clock.cur) + k - 1) * 0.35 + tm * 0.01
    hills(g, Y - Q * 0.012, Q * 0.026, 7, c(\.hill, 0), par)
    hills(g, Y + Q * 0.004, Q * 0.013, 10, c(\.hill, 1), par * 1.8 + 2)
    let u = min(W * 0.34, Q * 0.135)
    mosque(g, W / 2, Y + Q * 0.012, u, c(\.wall, 0), wallB, sunX, lit, glow, 1)

    // Su ve yansıma.
    let y0 = Y + Q * 0.012
    g.fill(Path(CGRect(x: 0, y: y0, width: W, height: max(0, H - y0))), with: .linearGradient(
      Gradient(stops: [.init(color: c(\.sky, 1), location: 0), .init(color: c(\.hill, 1), location: 0.35), .init(color: nightColor, location: 1)]),
      startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y0 + Q * 0.13)))
    var mirror = g
    mirror.clip(to: Path(CGRect(x: 0, y: y0, width: W, height: Q * 0.09)))
    mirror.translateBy(x: 0, y: 2 * y0)
    mirror.scaleBy(x: 1, y: -1)
    mosque(mirror, W / 2, y0, u, c(\.wall, 0), wallB, sunX, lit, glow, 0.22)
    let lx = sp.y < 0.62 ? Double(sp.x) * W : Double(mp.x)
    for i in 0..<16 {
      let n = Double(i)
      let w = W * (0.03 + 0.012 * n) * (0.6 + 0.4 * sin(tm * 1.5 + n * 1.9))
      var ripple = g
      ripple.opacity = 0.42 * (1 - n / 16)
      ripple.fill(Path(CGRect(x: lx - w / 2 + sin(tm + n) * 4, y: y0 + 4 + n * Q * 0.0055, width: w, height: 1.5)), with: .color(glow))
    }

    // Yıldızların çizdiği özellik.
    if won < 0.3 { figure(g, W, Q, el, tm, won) }
    if let wonAt = clock.wonAt { celebrate(g, W, Q, tm, won, now.timeIntervalSince(wonAt)) }
    gate(&g, W, H, Q)
  }

  private func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
    Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
  }

  private func hills(_ g: GraphicsContext, _ y: Double, _ a: Double, _ n: Double, _ color: Color, _ shift: Double) {
    let W = Double(size.width), H = Double(size.height)
    var p = Path()
    p.move(to: CGPoint(x: 0, y: H))
    for x in stride(from: 0, through: W + 8, by: 8) {
      p.addLine(to: CGPoint(x: x, y: y - a * (sin(x / W * n + shift) * 0.6 + sin(x / W * n * 2.3 + shift * 2) * 0.4)))
    }
    p.addLine(to: CGPoint(x: W, y: H))
    g.fill(p, with: .color(color))
  }

  // Sivri mihrap kemeri.
  private func arch(_ p: inout Path, _ cx: Double, _ base: Double, _ w: Double, _ h: Double) {
    let t = base - h, sp = base - h * 0.52
    p.move(to: CGPoint(x: cx - w, y: base))
    p.addLine(to: CGPoint(x: cx - w, y: sp))
    p.addCurve(to: CGPoint(x: cx, y: t), control1: CGPoint(x: cx - w, y: sp - h * 0.24), control2: CGPoint(x: cx - w * 0.42, y: t + h * 0.1))
    p.addCurve(to: CGPoint(x: cx + w, y: sp), control1: CGPoint(x: cx + w * 0.42, y: t + h * 0.1), control2: CGPoint(x: cx + w, y: sp - h * 0.24))
    p.addLine(to: CGPoint(x: cx + w, y: base))
    p.closeSubpath()
  }

  private func dome(_ p: inout Path, _ x: Double, _ y: Double, _ r: Double) {
    p.move(to: CGPoint(x: x - r, y: y))
    p.addCurve(to: CGPoint(x: x, y: y - r * 1.22), control1: CGPoint(x: x - r * 1.12, y: y - r * 0.62), control2: CGPoint(x: x - r * 0.5, y: y - r * 0.98))
    p.addCurve(to: CGPoint(x: x + r, y: y), control1: CGPoint(x: x + r * 0.5, y: y - r * 0.98), control2: CGPoint(x: x + r * 1.12, y: y - r * 0.62))
    p.closeSubpath()
  }

  private func finial(_ p: inout Path, _ x: Double, _ y: Double, _ r: Double) {
    p.addRect(CGRect(x: x - 0.6, y: y - r, width: 1.2, height: r))
    p.addEllipse(in: CGRect(x: x - r * 0.32, y: y - r * 1.64, width: r * 0.64, height: r * 0.64))
  }

  private func minaret(_ p: inout Path, _ x: Double, _ y: Double, _ h: Double, _ w: Double) {
    p.addRect(CGRect(x: x - w / 2, y: y - h * 0.8, width: w, height: h * 0.8))
    for k in [0.36, 0.58, 0.78] { p.addRect(CGRect(x: x - w * 0.95, y: y - h * k, width: w * 1.9, height: w * 0.42)) }
    p.move(to: CGPoint(x: x - w * 0.62, y: y - h * 0.8))
    p.addLine(to: CGPoint(x: x, y: y - h))
    p.addLine(to: CGPoint(x: x + w * 0.62, y: y - h * 0.8))
    p.closeSubpath()
    finial(&p, x, y - h + 1, w * 0.9)
  }

  private func mosque(_ g: GraphicsContext, _ cx: Double, _ y: Double, _ u: Double, _ A: Color, _ B: Color, _ sunX: Double, _ lit: Double, _ glow: Color, _ dim: Double) {
    let fill = GraphicsContext.Shading.linearGradient(Gradient(colors: sunX > 0.5 ? [A, B] : [B, A]),
      startPoint: CGPoint(x: cx - u * 1.5, y: 0), endPoint: CGPoint(x: cx + u * 1.5, y: 0))
    var solid = g, edge = g
    solid.opacity = dim
    edge.opacity = 0.3 * dim
    func paint(_ build: (inout Path) -> Void) {
      var p = Path()
      build(&p)
      solid.fill(p, with: fill)
      edge.stroke(p, with: .color(glow), lineWidth: 1)
    }
    var towers = Path()
    for (d, h) in [(-1.34, 1.85), (1.34, 1.85), (-0.94, 1.45), (0.94, 1.45)] { minaret(&towers, cx + d * u, y, h * u, u * 0.075) }
    solid.fill(towers, with: fill)
    paint { p in
      dome(&p, cx - u * 0.62, y - u * 0.42, u * 0.24)
      dome(&p, cx + u * 0.62, y - u * 0.42, u * 0.24)
      p.addRect(CGRect(x: cx - u * 0.86, y: y - u * 0.43, width: u * 1.72, height: u * 0.45))
    }
    paint { p in
      dome(&p, cx - u * 0.38, y - u * 0.6, u * 0.27)
      dome(&p, cx + u * 0.38, y - u * 0.6, u * 0.27)
      p.addRect(CGRect(x: cx - u * 0.64, y: y - u * 0.61, width: u * 1.28, height: u * 0.3))
    }
    paint { p in
      p.addRect(CGRect(x: cx - u * 0.42, y: y - u * 0.76, width: u * 0.84, height: u * 0.2))
      dome(&p, cx, y - u * 0.75, u * 0.44)
      finial(&p, cx, y - u * 1.28, u * 0.1)
    }
    // Kasnak ve cephe ışıkları.
    var lights = g
    lights.opacity = (lit > 0.05 ? lit * 0.92 : 1) * dim
    var p = Path()
    for i in -4..<5 { arch(&p, cx + Double(i) * u * 0.088, y - u * 0.61, u * 0.02, u * 0.095) }
    for i in -6..<7 where abs(i) > 1 { arch(&p, cx + Double(i) * u * 0.125, y - u * 0.12, u * 0.032, u * 0.18) }
    arch(&p, cx, y + 1, u * 0.13, u * 0.36)
    lights.fill(p, with: .color(lit > 0.05 ? glow : .black.opacity(0.2)))
  }

  private func figure(_ base: GraphicsContext, _ W: Double, _ Q: Double, _ el: Double, _ tm: Double, _ won: Double) {
    let t = calm ? 1 : clamp((el - 0.65) / 1.7)
    let out = calm || !fades ? 1 : 1 - clamp((el - PlusSceneClock.hold + 0.45) / 0.45)
    let S = min(W * 0.2, Q * 0.095)
    var g = base
    g.translateBy(x: W / 2, y: Q * 0.195 + sin(tm * 0.9) * 3)
    g.opacity = clamp(out * (1 - won * 3.3))
    var total = 0.0
    var segments: [(a: CGPoint, b: CGPoint, start: Double, length: Double)] = []
    for line in member ? [Figure.star8] : Figure.all[clock.cur] {
      for i in line.indices.dropFirst() {
        let o = line[i - 1], p = line[i], d = hypot(p.x - o.x, p.y - o.y)
        segments.append((o, p, total, d))
        total += d
      }
    }
    let L = ease(t) * total
    var path = Path()
    for s in segments {
      let f = clamp((L - s.start) / s.length)
      if f <= 0 { continue }
      path.move(to: CGPoint(x: s.a.x * S, y: s.a.y * S))
      path.addLine(to: CGPoint(x: lerp(s.a.x, s.b.x, f) * S, y: lerp(s.a.y, s.b.y, f) * S))
    }
    g.stroke(path, with: .color(nightColor.opacity(0.33)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
    g.stroke(path, with: .color(Color(hex: 0xfff3cf)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
    let ink = Color(hex: 0xfffdf2)
    if t > 0 {
      for s in segments {
        for (point, at) in [(s.a, s.start), (s.b, s.start + s.length)] where L >= at - 0.001 {
          let pop = 1 + clamp(1 - (L - at) * 1.4) * 1.6 * (t < 1 ? 1 : 0)
          g.fill(circle(point.x * S, point.y * S, 2.5 * pop), with: .color(ink))
        }
      }
    }
    if t > 0, t < 1, let h = segments.first(where: { L <= $0.start + $0.length }) ?? segments.last {
      let f = clamp((L - h.start) / h.length), x = lerp(h.a.x, h.b.x, f) * S, y = lerp(h.a.y, h.b.y, f) * S
      var pen = Path()
      for i in 0..<8 {
        let r = i % 2 == 1 ? 2.0 : 10.0, A = Double(i) * .pi / 4
        let p = CGPoint(x: x + r * cos(A), y: y + r * sin(A))
        if i == 0 { pen.move(to: p) } else { pen.addLine(to: p) }
      }
      pen.closeSubpath()
      g.fill(pen, with: .color(ink))
    }
  }

  /// Kutlama: altın 8 köşeli yıldız açar, ışık tozu yükselir.
  private func celebrate(_ base: GraphicsContext, _ W: Double, _ Q: Double, _ tm: Double, _ won: Double, _ since: Double) {
    let e = 1 - pow(1 - won, 4), cx = W / 2, cy = Q * 0.24, R = W * 0.2 * e
    var g = base
    g.translateBy(x: cx, y: cy)
    g.rotate(by: .radians((1 - e) * 2.2 + tm * 0.05))
    let gold = Color(hex: 0xf6cf82)
    for _ in 0..<2 {
      g.rotate(by: .radians(.pi / 4))
      g.fill(Path(CGRect(x: -R * 0.71, y: -R * 0.71, width: R * 1.42, height: R * 1.42)), with: .color(gold))
    }
    for _ in 0..<2 {
      g.rotate(by: .radians(.pi / 4))
      g.stroke(Path(CGRect(x: -R * 0.58, y: -R * 0.58, width: R * 1.16, height: R * 1.16)), with: .color(nightColor), lineWidth: 1.6)
    }
    let m = clamp((won - 0.35) * 3)
    if m > 0 {
      let P = [(-0.36, 0.02), (-0.1, 0.28), (0.38, -0.26)].map { CGPoint(x: cx + $0.0 * R * 1.1, y: cy + $0.1 * R * 1.1) }
      let m1 = clamp(m * 2.4), m2 = clamp((m - 0.42) / 0.58)
      var check = Path()
      check.move(to: P[0])
      check.addLine(to: CGPoint(x: lerp(P[0].x, P[1].x, m1), y: lerp(P[0].y, P[1].y, m1)))
      if m2 > 0 { check.addLine(to: CGPoint(x: lerp(P[1].x, P[2].x, m2), y: lerp(P[1].y, P[2].y, m2))) }
      base.stroke(check, with: .color(nightColor), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
    }
    let dust = Color(hex: 0xffe7ad)
    for d in Field.both.dust {
      let A = d[0], far = d[1], r = d[2], f = d[3]
      let z = calm ? 0.6 : (since / 3.8 + f * 0.35).truncatingRemainder(dividingBy: 1)
      let D = W * 0.62 * far * (1 - pow(1 - z, 3))
      var p = base
      p.opacity = (1 - z) * 0.95
      p.translateBy(x: cx + cos(A) * D, y: cy + sin(A) * D * 0.95 - z * 20)
      p.rotate(by: .radians(A + tm))
      p.fill(Path(CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(dust))
    }
  }

  /// Açılış: mihrap kapısı büyüyerek ekranı açar.
  private func gate(_ g: inout GraphicsContext, _ W: Double, _ H: Double, _ Q: Double) {
    guard !calm, let open0 = clock.open0 else { return }
    let o = clamp((now.timeIntervalSince(open0) - 0.25) / 1.9)
    guard o < 1 else { return }
    let e = ease(o), h = Q * lerp(0.2, 3.2, e), w = W * lerp(0.13, 2.1, e), by = lerp(Q * 0.52, Q * 2.1, e)
    var wall = Path(CGRect(x: 0, y: 0, width: W, height: H))
    arch(&wall, W / 2, by, w, h)
    g.fill(wall, with: .color(nightColor), style: FillStyle(eoFill: true))
    for (d, l) in [(0.0, 2.4), (9.0, 1.0)] {
      var line = Path()
      arch(&line, W / 2, by + d, w + d, h + d * 2)
      g.stroke(line, with: .color(Color(hex: 0xf6cf82)), lineWidth: l)
    }
  }
}
