#!/usr/bin/env swift
// Zikir kontrolü için sayılı daire SF Symbol şablonları (dhikr.count.0 ... dhikr.count.999, dhikr.count.999plus).
//
// Kullanım:
//   swift scripts/gen-dhikr-count-symbols.swift <Inter-VF.ttf> [çıktı .xcassets klasörü]
//   varsayılan çıktı: Shared/mobile/widget-src/Extension/DhikrCountSymbols.xcassets
//
// Font: Inter (değişken font, `Inter[opsz,wght].ttf`), SIL Open Font License 1.1.
//   https://github.com/google/fonts/tree/main/ofl/inter  (lisans: OFL.txt aynı klasörde; telif: The Inter Project Authors)
//   Font depoya eklenmez; yalnız rakam ana hatları sembollere dönüştürülür (OFL buna izin verir).
//   SF Pro kullanılmaz (lisans belirsiz). Ağırlık semibold (wght=600) olarak ayarlanır.
//
// Her sembol yalnız `Regular-S` katmanı içerir. Halka dolgu ana hat (iki daire, ters sarım), stroke yok.
import CoreGraphics
import CoreText
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
  FileHandle.standardError.write(Data("kullanım: gen-dhikr-count-symbols.swift <font.ttf> [çıktı.xcassets]\n".utf8))
  exit(1)
}
let fontURL = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args.count > 2 ? args[2] : "Shared/mobile/widget-src/Extension/DhikrCountSymbols.xcassets")

// MARK: Font (semibold)
guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor], let base = descriptors.first else {
  fatalError("font açılamadı")
}
let wghtAxis = 0x77676874 as Int  // 'wght'
let descriptor = CTFontDescriptorCreateCopyWithVariation(base, wghtAxis as CFNumber, 600)
let font = CTFontCreateWithFontDescriptor(descriptor, 1000, nil)

// MARK: Geometri (100 pt Regular-S, SVG y aşağı)
let baseline = 696.0
let tx = 1389.59  // Regular-S grubunun x başlangıcı
let pad = 5.0  // yan boşluk (margin ile halka arası)
let outerD = 96.0
let ringT = 7.0
let cx = pad + outerD / 2
let cy = baseline - 35.2  // büyük H'nin dikey ortası; halka buradan ortalanır
let innerD = outerD - 2 * ringT

func fmt(_ v: Double) -> String {
  var s = String(format: "%.2f", v)
  while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) { s.removeLast() }
  return s == "-0" ? "0" : s
}

func circle(_ cx: Double, _ cy: Double, _ r: Double, clockwise: Bool) -> String {
  let k = 0.5522847498 * r
  let l = (cx - r, cy), t = (cx, cy - r), rt = (cx + r, cy), b = (cx, cy + r)
  var d = "M \(fmt(l.0)) \(fmt(l.1))"
  if clockwise {  // sol, üst, sağ, alt (ekranda saat yönü)
    d += " C \(fmt(l.0)) \(fmt(l.1 - k)) \(fmt(t.0 - k)) \(fmt(t.1)) \(fmt(t.0)) \(fmt(t.1))"
    d += " C \(fmt(t.0 + k)) \(fmt(t.1)) \(fmt(rt.0)) \(fmt(rt.1 - k)) \(fmt(rt.0)) \(fmt(rt.1))"
    d += " C \(fmt(rt.0)) \(fmt(rt.1 + k)) \(fmt(b.0 + k)) \(fmt(b.1)) \(fmt(b.0)) \(fmt(b.1))"
    d += " C \(fmt(b.0 - k)) \(fmt(b.1)) \(fmt(l.0)) \(fmt(l.1 + k)) \(fmt(l.0)) \(fmt(l.1))"
  } else {
    d += " C \(fmt(l.0)) \(fmt(l.1 + k)) \(fmt(b.0 - k)) \(fmt(b.1)) \(fmt(b.0)) \(fmt(b.1))"
    d += " C \(fmt(b.0 + k)) \(fmt(b.1)) \(fmt(rt.0)) \(fmt(rt.1 + k)) \(fmt(rt.0)) \(fmt(rt.1))"
    d += " C \(fmt(rt.0)) \(fmt(rt.1 - k)) \(fmt(t.0 + k)) \(fmt(t.1)) \(fmt(t.0)) \(fmt(t.1))"
    d += " C \(fmt(t.0 - k)) \(fmt(t.1)) \(fmt(l.0)) \(fmt(l.1 - k)) \(fmt(l.0)) \(fmt(l.1))"
  }
  return d + " Z"
}

// MARK: Metin ana hatları
struct GlyphRun {
  var path = CGMutablePath()
  var bounds: CGRect { path.boundingBoxOfPath }
}

func textPath(_ text: String) -> CGPath {
  let run = CGMutablePath()
  var x = 0.0
  for ch in text.utf16 {
    var c = ch
    var g: CGGlyph = 0
    CTFontGetGlyphsForCharacters(font, &c, &g, 1)
    if let gp = CTFontCreatePathForGlyph(font, g, nil) {
      run.addPath(gp, transform: CGAffineTransform(translationX: x, y: 0))
    }
    var adv = CGSize.zero
    CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
    x += adv.width
  }
  return run
}

func svgPath(_ path: CGPath, map: (CGPoint) -> CGPoint) -> String {
  var out = ""
  path.applyWithBlock { e in
    let p = e.pointee.points
    switch e.pointee.type {
    case .moveToPoint:
      let a = map(p[0]); out += "M \(fmt(a.x)) \(fmt(a.y)) "
    case .addLineToPoint:
      let a = map(p[0]); out += "L \(fmt(a.x)) \(fmt(a.y)) "
    case .addQuadCurveToPoint:
      let a = map(p[0]), b = map(p[1]); out += "Q \(fmt(a.x)) \(fmt(a.y)) \(fmt(b.x)) \(fmt(b.y)) "
    case .addCurveToPoint:
      let a = map(p[0]), b = map(p[1]), c = map(p[2])
      out += "C \(fmt(a.x)) \(fmt(a.y)) \(fmt(b.x)) \(fmt(b.y)) \(fmt(c.x)) \(fmt(c.y)) "
    case .closeSubpath:
      out += "Z "
    @unknown default: break
    }
  }
  return out.trimmingCharacters(in: .whitespaces)
}

/// Rakam yüksekliği ve izin verilen en geniş ölçü. Hane arttıkça küçülür ve yatayda sıkışır.
func layout(for text: String) -> (height: Double, maxWidth: Double) {
  switch text.count {
  case 1: return (38, 60)
  case 2: return (38, 62)
  case 3: return (31, 60)
  default: return (27, 62)  // "999+"
  }
}

func glyphs(for text: String) -> String {
  let raw = textPath(text)
  let b = raw.boundingBoxOfPath
  let (h, maxW) = layout(for: text)
  let sy = h / b.height
  var sx = sy
  if b.width * sx > maxW { sx = maxW / b.width }  // yatay sıkıştır
  let ty = cy  // mürekkep kutusunun dikey ortası halka merkezinde
  return svgPath(raw) { pt in
    CGPoint(x: cx + (pt.x - b.midX) * sx, y: ty - (pt.y - b.midY) * sy)
  }
}

func symbolSVG(_ text: String) -> String {
  let ring = circle(cx, cy, outerD / 2, clockwise: true) + " " + circle(cx, cy, innerD / 2, clockwise: false)
  let d = ring + " " + glyphs(for: text)
  let left = tx, right = tx + outerD + 2 * pad
  // Xcode Regular-S, -M ve -L üçünü de ister; M ve L aynı ana hat, 430 birim aşağıda (şablon yerleşimi).
  func guideLine(_ id: String, _ y: Double, _ x1: Double = 263, _ x2: Double = 3036, color: String = "#27AAE1") -> String {
    "  <line id=\"\(id)\" style=\"fill:none;stroke:\(color);opacity:1;stroke-width:0.5;\" x1=\"\(fmt(x1))\" x2=\"\(fmt(x2))\" y1=\"\(fmt(y))\" y2=\"\(fmt(y))\"/>\n"
  }
  func margin(_ id: String, _ x: Double, _ dy: Double) -> String {
    "  <line id=\"\(id)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1;\" x1=\"\(fmt(x))\" x2=\"\(fmt(x))\" y1=\"\(fmt(cy - 60 + dy))\" y2=\"\(fmt(cy + 60 + dy))\"/>\n"
  }
  func sizeGuides(_ size: String, _ dy: Double) -> String {
    guideLine("Baseline-\(size)", baseline + dy) + guideLine("Capline-\(size)", cap + dy)
      + margin("Left-margin-Regular-\(size)", left, dy) + margin("Right-margin-Regular-\(size)", right, dy)
  }
  func symbolGroup(_ size: String, _ dy: Double) -> String {
    "    <g id=\"Regular-\(size)\" transform=\"matrix(1 0 0 1 \(fmt(tx)) \(fmt(baseline + dy)))\">\n     <path d=\"\(shift(d))\"/>\n    </g>\n"
  }
  let cap = baseline - 70.459
  return """
  <?xml version="1.0" encoding="UTF-8"?>
  <!--Generator: gen-dhikr-count-symbols.swift (font: Inter semibold, OFL 1.1)-->
  <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
  <svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
   <g id="Notes">
    <rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/>
   </g>
   <g id="Guides">
  \(sizeGuides("S", 0))\(sizeGuides("M", 430))\(sizeGuides("L", 860)) </g>
   <g id="Symbols">
  \(symbolGroup("S", 0))\(symbolGroup("M", 430))\(symbolGroup("L", 860)) </g>
    </svg>

  """
}

/// Grup baseline'a taşındığı için y koordinatlarını baseline'a göre göreli yaz; x zaten grup başlangıcına göre.
func shift(_ d: String) -> String {
  // Yollar mutlak (baseline = 696) üretildi; grup dönüşümü (tx, 696) uyguladığı için y'den 696 çıkar.
  var out: [String] = []
  var isY = false
  for tok in d.split(separator: " ") {
    if let v = Double(tok) {
      out.append(fmt(isY ? v - baseline : v))
      isY.toggle()
    } else {
      out.append(String(tok))
      isY = false
    }
  }
  return out.joined(separator: " ")
}

// MARK: Yaz
let fm = FileManager.default
try? fm.removeItem(at: outDir)
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
let info = "{\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n}\n"
try info.write(to: outDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

var names: [(String, String)] = (0...999).map { ("dhikr.count.\($0)", "\($0)") }
names.append(("dhikr.count.999plus", "999+"))
for (name, text) in names {
  let dir = outDir.appendingPathComponent("\(name).symbolset")
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let contents = "{\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  },\n  \"symbols\" : [\n    {\n      \"filename\" : \"\(name).svg\",\n      \"idiom\" : \"universal\"\n    }\n  ]\n}\n"
  try contents.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
  try symbolSVG(text).write(to: dir.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
}
print("\(names.count) sembol yazıldı: \(outDir.path)")
