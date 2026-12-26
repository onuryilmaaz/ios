#!/usr/bin/env swift
// Vakit ikonlarının widget kopyaları: uygulamadaki çizimlerden (SalahIcons.json, `prayer-*`)
// iOS için özel SF Symbol, Android için vektör drawable üretir.
//
// Kullanım (ios/ içinde): swift scripts/gen-prayer-symbols.swift
import CoreGraphics
import Foundation

let source = URL(fileURLWithPath: "Salah/Resources/SalahIcons.json")
let iosOut = URL(fileURLWithPath: "Shared/mobile/widget-src/Extension/PrayerSymbols.xcassets")
let androidOut = URL(fileURLWithPath: "../android/app/src/main/res/drawable")
let keys = ["sabah", "gunes", "ogle", "ikindi", "aksam", "yatsi"]

// Uygulamada 1.85; widget'ta ikonlar daha küçük çizildiği için çizgi biraz kalın.
let stroke = 2.1
let baseline = 696.0, capHeight = 70.459
let tx = 1389.59
let box = 118.0  // 24 birimlik kutunun 100 pt'deki genişliği (dolu SF güneşiyle aynı boy)
let scale = box / 24

func fmt(_ v: Double) -> String {
  var s = String(format: "%.2f", v)
  while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) { s.removeLast() }
  return s == "-0" ? "0" : s
}

/// Çizimler yalnız mutlak M L H V C Z kullanır (HomeIconsTest denetler).
func parse(_ d: String) -> CGPath {
  let path = CGMutablePath()
  let spaced = d.reduce(into: "") { $0 += $1.isLetter ? " \($1) " : $1 == "," ? " " : String($1) }
  var tokens = spaced.split(separator: " ").map(String.init)[...]
  var command = "M"
  func n() -> Double { Double(tokens.removeFirst())! }
  while let t = tokens.first {
    if Double(t) == nil { command = t; tokens.removeFirst() }
    switch command {
    case "M": path.move(to: CGPoint(x: n(), y: n())); command = "L"
    case "L": path.addLine(to: CGPoint(x: n(), y: n()))
    case "H": path.addLine(to: CGPoint(x: n(), y: path.currentPoint.y))
    case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: n()))
    case "C":
      let a = CGPoint(x: n(), y: n()), b = CGPoint(x: n(), y: n())
      path.addCurve(to: CGPoint(x: n(), y: n()), control1: a, control2: b)
    case "Z": path.closeSubpath()
    default: fatalError("desteklenmeyen komut: \(command)")
    }
  }
  return path
}

func svg(_ path: CGPath) -> String {
  var out: [String] = []
  path.applyWithBlock { e in
    let count: Int, letter: String
    switch e.pointee.type {
    case .moveToPoint: (letter, count) = ("M", 1)
    case .addLineToPoint: (letter, count) = ("L", 1)
    case .addQuadCurveToPoint: (letter, count) = ("Q", 2)
    case .addCurveToPoint: (letter, count) = ("C", 3)
    default: (letter, count) = ("Z", 0)
    }
    out.append(letter)
    for i in 0..<count { out += [fmt(e.pointee.points[i].x), fmt(e.pointee.points[i].y)] }
  }
  return out.joined(separator: " ")
}

func symbol(_ layers: [String]) -> String {
  let lines = CGMutablePath()
  for d in layers { lines.addPath(parse(d)) }
  // Kutunun ortası büyük harfin ortasına; y, taban çizgisine göre.
  var place = CGAffineTransform(translationX: 0, y: -capHeight / 2 - box / 2).scaledBy(x: scale, y: scale)
  let outline = lines.copy(strokingWithWidth: stroke, lineCap: .round, lineJoin: .round, miterLimit: 10)
    .normalized(using: .winding).copy(using: &place)!
  let d = svg(outline)
  var guides = "", symbols = ""
  // Xcode Regular-S, -M ve -L üçünü de ister; aynı ana hat, 430 birim aşağıda.
  for (size, dy) in [("S", 0.0), ("M", 430), ("L", 860)] {
    let base = baseline + dy, cap = base - capHeight
    for (id, y) in [("Baseline", base), ("Capline", cap)] {
      guides += "  <line id=\"\(id)-\(size)\" style=\"fill:none;stroke:#27AAE1;opacity:1;stroke-width:0.5;\" x1=\"263\" x2=\"3036\" y1=\"\(fmt(y))\" y2=\"\(fmt(y))\"/>\n"
    }
    for (id, x) in [("Left", tx), ("Right", tx + box)] {
      guides += "  <line id=\"\(id)-margin-Regular-\(size)\" style=\"fill:none;stroke:#00AEEF;stroke-width:0.5;opacity:1;\" x1=\"\(fmt(x))\" x2=\"\(fmt(x))\" y1=\"\(fmt(cap - 25))\" y2=\"\(fmt(base + 25))\"/>\n"
    }
    symbols += "  <g id=\"Regular-\(size)\" transform=\"matrix(1 0 0 1 \(fmt(tx)) \(fmt(base)))\">\n   <path d=\"\(d)\"/>\n  </g>\n"
  }
  return """
  <?xml version="1.0" encoding="UTF-8"?>
  <!--Generator: gen-prayer-symbols.swift-->
  <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
  <svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
   <g id="Notes">
    <rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/>
   </g>
   <g id="Guides">
  \(guides) </g>
   <g id="Symbols">
  \(symbols) </g>
  </svg>

  """
}

func vector(_ layers: [String]) -> String {
  let paths = layers.map {
    """
      <path
        android:pathData="\($0)"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="\(fmt(stroke))"
        android:strokeLineCap="round"
        android:strokeLineJoin="round" />
    """
  }.joined(separator: "\n")
  return """
  <?xml version="1.0" encoding="utf-8"?>
  <!-- ios/scripts/gen-prayer-symbols.swift üretir; elle düzenleme. Widget'ta renklendirilir. -->
  <vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
  \(paths)
  </vector>

  """
}

func write(_ text: String, _ url: URL) throws {
  try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try text.write(to: url, atomically: true, encoding: .utf8)
}

let icons = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: source))
let info = "\"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }"
try write("{\n  \(info)\n}\n", iosOut.appendingPathComponent("Contents.json"))
for key in keys {
  let name = "prayer-\(key)"
  guard let layers = icons[name] else { fatalError("çizim yok: \(name)") }
  let dir = iosOut.appendingPathComponent("\(name).symbolset")
  try write("{\n  \(info),\n  \"symbols\" : [\n    {\n      \"filename\" : \"\(name).svg\",\n      \"idiom\" : \"universal\"\n    }\n  ]\n}\n", dir.appendingPathComponent("Contents.json"))
  try write(symbol(layers), dir.appendingPathComponent("\(name).svg"))
  try write(vector(layers), androidOut.appendingPathComponent("salah_ic_\(key).xml"))
}
print("\(keys.count) vakit ikonu yazıldı")
