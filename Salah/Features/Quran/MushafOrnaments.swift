import CoreImage
import SwiftUI
import UIKit

// Basılı Mushaf görünümü: tezhip çerçevesi, sure kartuşu, kenar işaretleri, cilt ve kağıt.
// Desenler uygulamaya özgüdür (Medine Mushafı tezhibinin kopyası değildir); renkler Mushaf temasından gelir.
// Tasarım dilinin "gölge/geçiş yok" kuralına tek istisna bu sayfadır: cilt gölgesi ve kağıt dokusu (CLAUDE.md).

/// Sekiz köşeli yıldız (rub'ül-hizb): biri 45° döndürülmüş iki kare.
nonisolated struct RubElHizbShape: Shape {
  func path(in rect: CGRect) -> Path {
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let r = min(rect.width, rect.height) / 2
    var path = Path()
    for offset in [0.0, 45.0] {
      for k in 0..<4 {
        let a = (offset + 45 + Double(k) * 90) * .pi / 180
        let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
      }
      path.closeSubpath()
    }
    return path
  }
}

/// Basit SVG yolu çözücü (yalnız mutlak M, L, H, V, C, Z): önizlemedeki yolları olduğu gibi taşımak için.
nonisolated enum OrnamentSVG {
  static func parse(_ d: String) -> Path {
    var path = Path()
    var tokens: [String] = []
    var current = ""
    for ch in d {
      if ch.isLetter {
        if !current.isEmpty { tokens.append(current); current = "" }
        tokens.append(String(ch))
      } else if ch == " " || ch == "," {
        if !current.isEmpty { tokens.append(current); current = "" }
      } else if ch == "-" {
        if !current.isEmpty { tokens.append(current); current = "" }
        current = "-"
      } else { current.append(ch) }
    }
    if !current.isEmpty { tokens.append(current) }
    var i = 0
    var cmd = "M"
    var pos = CGPoint.zero
    func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i]) ?? 0) }
    while i < tokens.count {
      if let first = tokens[i].first, first.isLetter { cmd = tokens[i]; i += 1; if cmd == "Z" { path.closeSubpath(); continue } }
      switch cmd {
      case "M": pos = CGPoint(x: num(), y: num()); path.move(to: pos); cmd = "L"
      case "L": pos = CGPoint(x: num(), y: num()); path.addLine(to: pos)
      case "H": pos.x = num(); path.addLine(to: pos)
      case "V": pos.y = num(); path.addLine(to: pos)
      case "C":
        let c1 = CGPoint(x: num(), y: num()), c2 = CGPoint(x: num(), y: num()), end = CGPoint(x: num(), y: num())
        path.addCurve(to: end, control1: c1, control2: c2); pos = end
      default: i += 1
      }
    }
    return path
  }
}

/// Hatayi ve Sade kalem süslemelerinin çizim parçaları (önizlemedeki 300x430 kart ölçüleri).
enum Tezhip {
  static func star(_ c: CGPoint, _ r: CGFloat) -> Path { RubElHizbShape().path(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }

  static func lozenge(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: c.x, y: c.y - ry))
    p.addLine(to: CGPoint(x: c.x + rx, y: c.y))
    p.addLine(to: CGPoint(x: c.x, y: c.y + ry))
    p.addLine(to: CGPoint(x: c.x - rx, y: c.y))
    p.closeSubpath()
    return p
  }

  /// Palmet: merkez (0,0), tepe yukarı, yaklaşık 9 birim.
  static let palmet = OrnamentSVG.parse("M0 -9 C5 -6 7 0 3 5 C2 3 0 2 0 7 C0 2 -2 3 -3 5 C-7 0 -5 -6 0 -9Z")
  private static let cornerArc = OrnamentSVG.parse("M0 40 C0 16 16 0 40 0")
  private static let cornerLeaf = OrnamentSVG.parse("M5 30 C1 16 14 4 28 6 C18 8 10 15 12 26Z")
  private static let cornerCurl = OrnamentSVG.parse("M14 22 C16 16 20 13 25 13")
  /// Levha: 70...230 x 34...68 kutusuna sığar; ogee uçlu.
  private static let plaque = OrnamentSVG.parse("M70 51 C80 34 92 34 100 36 H200 C208 34 220 34 230 51 C220 68 208 68 200 66 H100 C92 68 80 68 70 51Z")

  /// Köşebent (sol üst biçimi): kavis, yaprak, kıvrım ve 45° palmet. `mirror` ile diğer köşeler.
  static func corner(_ ctx: GraphicsContext, at c: CGPoint, scale s: CGFloat, mirrorX: Bool, mirrorY: Bool, palette: MushafPalette) {
    let t = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: mirrorX ? -s : s, y: mirrorY ? -s : s)
    ctx.stroke(cornerArc.applying(t), with: .color(palette.gold), lineWidth: 0.9)
    ctx.fill(cornerLeaf.applying(t), with: .color(palette.accent))
    ctx.stroke(cornerCurl.applying(t), with: .color(palette.gold), lineWidth: 0.6)
    let m = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: mirrorX ? -s : s, y: mirrorY ? -s : s)
      .translatedBy(x: 9, y: 9).rotated(by: -.pi / 4)
    ctx.fill(palmet.applying(m), with: .color(palette.gold))
  }

  /// Dışa bakan palmet; `angle` derece (0 yukarı).
  static func edgePalmet(_ ctx: GraphicsContext, at c: CGPoint, scale s: CGFloat, angle: Double, color: Color) {
    let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle * .pi / 180).scaledBy(x: s, y: s)
    ctx.fill(palmet.applying(t), with: .color(color))
  }

  static func plaquePath(in rect: CGRect) -> Path {
    plaque.applying(CGAffineTransform(translationX: -70, y: -34).scaledBy(x: 1, y: 1))
      .applying(CGAffineTransform(scaleX: rect.width / 160, y: rect.height / 34))
      .applying(CGAffineTransform(translationX: rect.minX, y: rect.minY))
  }

  /// Sure başlığına göre levha ya da kapsül genişliğinin oranı (ad uzadıkça büyür, en az yarım).
  static func plaqueFraction(_ name: String) -> Double { min(0.74, max(0.5, 0.34 + Double(name.count) * 0.024)) }
}

extension MushafOrnament {
  /// Çerçeve kalınlığı ve çerçeveden metne boşluk.
  var frameBand: CGFloat { self == .hatayi ? 12 : 6 }
  var frameGap: CGFloat { self == .hatayi ? 8 : 6 }
}

/// Sure başlığı: Hatayi'de kıvrık uçlu accent levha, Sade kalemde altın kenarlı kapsül.
struct SurahCartouche: View {
  let name: String
  let font: Double
  let palette: MushafPalette
  var ornament: MushafOrnament?

  var body: some View {
    let style = ornament ?? QuranReadingStore.shared.mushafOrnament
    let height = font * 1.9
    let fraction = Tezhip.plaqueFraction(name)
    GeometryReader { geo in
      let w = geo.size.width
      let plaqueW = w * fraction
      ZStack {
        Canvas { ctx, size in
          switch style {
          case .hatayi: drawHatayi(ctx, size)
          case .sadeKalem: drawSade(ctx, size)
          }
        }
        Text(name)
          .font(.custom(QuranFont.name, size: font * 0.95)).foregroundStyle(style == .hatayi ? Gold.s300 : palette.accent)
          .lineLimit(1).minimumScaleFactor(0.6)
          .frame(width: max(0, plaqueW - height * 0.9))
      }
    }
    .frame(maxWidth: .infinity).frame(height: height)
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityElement(children: .ignore).accessibilityLabel(name)
  }

  private func drawHatayi(_ ctx: GraphicsContext, _ size: CGSize) {
    let w = size.width, h = size.height
    let plaqueW = w * Tezhip.plaqueFraction(name), plaqueH = h * 0.86
    let rect = CGRect(x: (w - plaqueW) / 2, y: (h - plaqueH) / 2, width: plaqueW, height: plaqueH)
    let path = Tezhip.plaquePath(in: rect)
    ctx.fill(path, with: .color(palette.accent))
    ctx.stroke(path, with: .color(palette.gold), lineWidth: 1.1)
    let inner = Tezhip.plaquePath(in: rect.insetBy(dx: plaqueW * 0.04, dy: plaqueH * 0.14))
    ctx.stroke(inner, with: .color(Gold.s300), lineWidth: 0.6)
    let scale = h * 0.034
    let y = h / 2
    for side in [-1.0, 1.0] {
      let edge = side < 0 ? rect.minX : rect.maxX
      let pc = CGPoint(x: edge + side * (scale * 9 + 3), y: y)
      Tezhip.edgePalmet(ctx, at: pc, scale: scale, angle: side < 0 ? -90 : 90, color: palette.accent)
      ctx.stroke(Tezhip.palmetOutline(at: pc, scale: scale, angle: side < 0 ? -90 : 90), with: .color(palette.gold), lineWidth: 0.6)
      let dot = CGPoint(x: pc.x + side * (scale * 9 + 5), y: y)
      ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 1.8, y: dot.y - 1.8, width: 3.6, height: 3.6)), with: .color(palette.gold))
    }
  }

  private func drawSade(_ ctx: GraphicsContext, _ size: CGSize) {
    let w = size.width, h = size.height
    let capW = w * Tezhip.plaqueFraction(name), capH = h * 0.74
    let rect = CGRect(x: (w - capW) / 2, y: (h - capH) / 2, width: capW, height: capH)
    ctx.stroke(Capsule().path(in: rect), with: .color(palette.gold), lineWidth: 0.9)
    let y = h / 2
    for side in [-1.0, 1.0] {
      let edge = side < 0 ? rect.minX : rect.maxX
      let c = CGPoint(x: edge + side * 11, y: y)
      ctx.fill(Tezhip.lozenge(c, 5, 5), with: .color(palette.gold))
      let from = CGPoint(x: c.x + side * 9, y: y)
      let to = CGPoint(x: max(2, min(w - 2, c.x + side * 25)), y: y)
      var line = Path(); line.move(to: from); line.addLine(to: to)
      ctx.stroke(line, with: .color(palette.gold), lineWidth: 0.6)
    }
  }
}

extension Tezhip {
  static func palmetOutline(at c: CGPoint, scale s: CGFloat, angle: Double) -> Path {
    palmet.applying(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle * .pi / 180).scaledBy(x: s, y: s))
  }
}

/// Metin bloğunu saran çerçeve. Hatayi: dışta altın çizgi, içte ince accent çizgi, köşelerde rumi köşebent,
/// kenar ortalarında palmet. Sade kalem: iki kıl çizgi, köşelerde gül.
struct MushafFrame: View {
  let palette: MushafPalette
  /// Çerçevenin toplam kalınlığı.
  let band: CGFloat
  var ornament: MushafOrnament?

  var body: some View {
    let style = ornament ?? QuranReadingStore.shared.mushafOrnament
    Canvas { ctx, size in
      let rect = CGRect(origin: .zero, size: size)
      let w = size.width, h = size.height
      switch style {
      case .hatayi:
        ctx.stroke(Path(rect.insetBy(dx: 0.6, dy: 0.6)), with: .color(palette.gold), lineWidth: 1.2)
        ctx.stroke(Path(rect.insetBy(dx: 5.6, dy: 5.6)), with: .color(palette.accent), lineWidth: 0.6)
        let s: CGFloat = 0.68, o: CGFloat = 1.8
        for (c, mx, my) in [(CGPoint(x: o, y: o), false, false), (CGPoint(x: w - o, y: o), true, false),
                            (CGPoint(x: o, y: h - o), false, true), (CGPoint(x: w - o, y: h - o), true, true)] {
          Tezhip.corner(ctx, at: c, scale: s, mirrorX: mx, mirrorY: my, palette: palette)
        }
        let m = band / 2
        for (c, angle) in [(CGPoint(x: w / 2, y: m), 0.0), (CGPoint(x: w / 2, y: h - m), 180.0),
                           (CGPoint(x: m, y: h / 2), -90.0), (CGPoint(x: w - m, y: h / 2), 90.0)] {
          Tezhip.edgePalmet(ctx, at: c, scale: 0.6, angle: angle, color: palette.gold)
        }
      case .sadeKalem:
        ctx.stroke(Path(rect.insetBy(dx: 0.45, dy: 0.45)), with: .color(palette.gold), lineWidth: 0.9)
        ctx.stroke(Path(rect.insetBy(dx: 4.2, dy: 4.2)), with: .color(palette.gold), lineWidth: 0.4)
        for c in [CGPoint(x: 4.2, y: 4.2), CGPoint(x: w - 4.2, y: 4.2), CGPoint(x: 4.2, y: h - 4.2), CGPoint(x: w - 4.2, y: h - 4.2)] {
          ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(palette.canvas))
          ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(palette.gold), lineWidth: 0.8)
          ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.4, y: c.y - 1.4, width: 2.8, height: 2.8)), with: .color(palette.gold))
        }
      }
    }
    .allowsHitTesting(false)
  }
}

/// Ayet durağı (uygulamanın kendi çizdiği yerlerde): Hatayi'de noktalı altın halka, Sade kalemde düz altın halka; içinde rakam.
struct MushafVerseStop: View {
  let number: Int
  let size: CGFloat
  let palette: MushafPalette
  let ornament: MushafOrnament

  var body: some View {
    ZStack {
      Canvas { ctx, sz in
        let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
        let r = min(sz.width, sz.height) / 2
        switch ornament {
        case .hatayi:
          let ringR = r - 1.6
          for k in 0..<14 {
            let a = Double(k) / 14 * 2 * .pi
            let p = CGPoint(x: c.x + ringR * cos(a), y: c.y + ringR * sin(a))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2)), with: .color(palette.gold))
          }
          ctx.stroke(Path(ellipseIn: CGRect(x: c.x - (r - 4), y: c.y - (r - 4), width: 2 * (r - 4), height: 2 * (r - 4))), with: .color(palette.gold), lineWidth: 0.6)
        case .sadeKalem:
          ctx.stroke(Path(ellipseIn: CGRect(x: c.x - (r - 0.5), y: c.y - (r - 0.5), width: 2 * r - 1, height: 2 * r - 1)), with: .color(palette.gold), lineWidth: 1)
        }
      }
      Text("\(number)").font(.system(size: size * (number > 99 ? 0.3 : 0.38), weight: .semibold)).monospacedDigit()
        .foregroundStyle(palette.accent).minimumScaleFactor(0.5)
    }.frame(width: size, height: size)
  }

  /// `Text` içine gömülecek görüntü (aynı rakam, stil ve renk için bir kez çizilir).
  @MainActor static var cache: [String: UIImage] = [:]
  @MainActor static func image(number: Int, size: CGFloat, palette: MushafPalette, ornament: MushafOrnament, theme: MushafTheme) -> UIImage? {
    let key = "\(number)|\(size)|\(ornament.rawValue)|\(theme.rawValue)|\(UIColor(palette.accent).cgColor.components?.map { String(format: "%.3f", $0) }.joined(separator: ",") ?? "")"
    if let hit = cache[key] { return hit }
    let renderer = ImageRenderer(content: MushafVerseStop(number: number, size: size, palette: palette, ornament: ornament))
    renderer.scale = 3
    guard let image = renderer.uiImage else { return nil }
    if cache.count > 600 { cache.removeAll() }
    cache[key] = image
    return image
  }
}

/// Ayarlardaki küçük canlı önizleme: çerçeve, sure başlığı ve birkaç yazı çizgisi.
struct MushafOrnamentPreview: View {
  let ornament: MushafOrnament
  let palette: MushafPalette

  var body: some View {
    let band = ornament.frameBand
    ZStack {
      palette.canvas
      MushafFrame(palette: palette, band: band, ornament: ornament)
      VStack(spacing: 5) {
        SurahCartouche(name: "الفاتحة", font: 10, palette: palette, ornament: ornament)
        ForEach(0..<4, id: \.self) { _ in Capsule().fill(palette.muted.opacity(0.28)).frame(height: 2.5) }
        Spacer(minLength: 0)
      }.padding(.horizontal, band + 6).padding(.top, band + 4).padding(.bottom, band)
    }
    .frame(height: 96)
    .clipShape(.rect(cornerRadius: 10))
  }
}

/// Kenar notu: basılı Mushaf'taki gibi kenara dik yazılmış Arapça (۞ ربع الحزب ١٨, الجزء ٥, سجدة ۩).
struct MushafMarginMark: View {
  let kind: MushafMarks.Kind
  let palette: MushafPalette
  /// Sağ kenarda yukarıdan aşağı, sol kenarda aşağıdan yukarı okunur.
  let rightSide: Bool

  var body: some View {
    Text(verbatim: kind.printed)
      .font(.system(size: 8.5, weight: .semibold)).foregroundStyle(palette.gold)
      .environment(\.layoutDirection, .rightToLeft)
      .fixedSize()
      .rotationEffect(.degrees(rightSide ? 90 : -90))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(kind.a11yLabel)
  }
}

/// Kitap düzeninde (Duo) sayfanın cilt ve dış kenarı: ciltte gölge, dışta okunan/kalan sayfa destesi.
struct BookPageEdges: View {
  let page: Int
  let palette: MushafPalette
  let insets: EdgeInsets

  var body: some View {
    // Tek sayfa sağda: cilt solunda, destesi sağında. Sağdaki deste okunan, soldaki kalan sayfalardır.
    let right = page % 2 == 1
    let fraction = right ? Double(page) / 604 : Double(604 - page) / 604
    let sheets = 1 + Int((fraction * 6).rounded())
    HStack(spacing: 0) {
      if right { spine(leading: true) } else { stack(sheets, leading: true) }
      Spacer(minLength: 0)
      if right { stack(sheets, leading: false) } else { spine(leading: false) }
    }
    .environment(\.layoutDirection, .leftToRight)
    .allowsHitTesting(false)
  }

  private func spine(leading: Bool) -> some View {
    LinearGradient(colors: [.black.opacity(palette.isDark ? 0.35 : 0.13), .clear],
      startPoint: leading ? .leading : .trailing, endPoint: leading ? .trailing : .leading)
      .frame(width: 26)
  }

  private func stack(_ sheets: Int, leading: Bool) -> some View {
    HStack(spacing: 1.5) {
      ForEach(0..<sheets, id: \.self) { _ in Rectangle().fill(palette.border.opacity(0.45)).frame(width: 0.6) }
    }
    .padding(.vertical, 6)
    .padding(.top, insets.top)
    .padding(.bottom, insets.bottom)
    .padding(leading ? .leading : .trailing, 2)
  }
}

/// Kağıt dokusu: bir kez üretilen gri gürültü, sayfada döşenir.
enum PaperTexture {
  static let image: UIImage? = {
    let context = CIContext()
    guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage,
      let mono = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: noise, kCIInputSaturationKey: 0, kCIInputContrastKey: 0.6])?.outputImage,
      let cg = context.createCGImage(mono, from: CGRect(x: 0, y: 0, width: 192, height: 192))
    else { return nil }
    return UIImage(cgImage: cg, scale: 2, orientation: .up)
  }()
}

extension View {
  /// Sayfa zeminine hafif kağıt dokusu: yazının altında, zeminin üstünde (`.background(canvas)`'tan önce verilir).
  func paperTexture(_ palette: MushafPalette) -> some View {
    background {
      if let image = PaperTexture.image {
        Image(uiImage: image).resizable(resizingMode: .tile)
          .opacity(palette.isDark ? 0.035 : 0.06).blendMode(palette.isDark ? .screen : .multiply)
          .allowsHitTesting(false)
      }
    }
  }
}
