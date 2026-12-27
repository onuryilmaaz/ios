import SwiftUI
import UIKit

/// Diyanet PNG önbelleği: ham yükleme, satır içi ölçekli şablon ve iki renkli şedde şemaları için tema boyama.
@MainActor
private enum DiyanetImageCache {
  private static var raw: [String: UIImage] = [:]
  private static var inline: [String: UIImage] = [:]
  private static var tinted: [String: UIImage] = [:]

  static func load(_ rel: String) -> UIImage? {
    if let cached = raw[rel] { return cached }
    guard let url = DiyanetImage.url(rel), let img = UIImage(contentsOfFile: url.path) else { return nil }
    raw[rel] = img
    return img
  }

  static func inlineScaled(_ rel: String, height: CGFloat) -> UIImage? {
    let key = "\(rel)|\(Int(height.rounded()))"
    if let cached = inline[key] { return cached }
    guard let cg = load(rel)?.cgImage, cg.height > 0 else { return nil }
    let img = UIImage(cgImage: cg, scale: CGFloat(cg.height) / height, orientation: .up).withRenderingMode(.alwaysTemplate)
    inline[key] = img
    return img
  }

  /// İki renkli şedde şeması (`ders/eb/12/1..9.png`): koyu harf piksellerini `ink`, kırmızı ok/çemberi `highlight` yapar.
  static func recolored(_ rel: String, ink: Color, highlight: Color, isDark: Bool) -> UIImage? {
    let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
    let inkRGBA = rgba(UIColor(ink).resolvedColor(with: traits))
    let hiRGBA = rgba(UIColor(highlight).resolvedColor(with: traits))
    let key = "\(rel)|\(inkRGBA.0),\(inkRGBA.1),\(inkRGBA.2)|\(hiRGBA.0),\(hiRGBA.1),\(hiRGBA.2)"
    if let cached = tinted[key] { return cached }
    guard let cg = load(rel)?.cgImage else { return nil }
    let w = cg.width, h = cg.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpaceCreateDeviceRGB()
    let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) else {
      return nil
    }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    let ir = Double(inkRGBA.0), ig = Double(inkRGBA.1), ib = Double(inkRGBA.2)
    let hr = Double(hiRGBA.0), hg = Double(hiRGBA.1), hb = Double(hiRGBA.2)
    for i in stride(from: 0, to: bytes.count, by: 4) {
      let a = Int(bytes[i + 3])
      if a == 0 { continue }
      let r = min(255, Int(bytes[i]) * 255 / a)
      let g = min(255, Int(bytes[i + 1]) * 255 / a)
      let b = min(255, Int(bytes[i + 2]) * 255 / a)
      let redness = min(1.0, max(0.0, Double(r - max(g, b)) / 150.0))
      let nr = ir + (hr - ir) * redness
      let ng = ig + (hg - ig) * redness
      let nb = ib + (hb - ib) * redness
      let af = Double(a) / 255.0
      bytes[i] = UInt8(min(255, max(0, Int((nr * af).rounded()))))
      bytes[i + 1] = UInt8(min(255, max(0, Int((ng * af).rounded()))))
      bytes[i + 2] = UInt8(min(255, max(0, Int((nb * af).rounded()))))
    }
    guard let outCG = ctx.makeImage() else { return nil }
    let img = UIImage(cgImage: outCG, scale: 1, orientation: .up)
    tinted[key] = img
    return img
  }

  private static func rgba(_ color: UIColor) -> (Int, Int, Int) {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    return (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
  }
}

/// Paket içi Diyanet görseli: iki renkli şedde şemaları tema renklerine uyarlanır; tek renkli işaretler şablon olarak boyanır.
private struct DiyanetGraphic: View {
  @Environment(\.tokens) private var tokens
  let rel: String
  let ink: Color
  let accent: Color

  var body: some View {
    if DiyanetImage.isTwoColorDiagram(rel), let img = DiyanetImageCache.recolored(rel, ink: ink, highlight: accent, isDark: tokens.isDark) {
      Image(uiImage: img).resizable().scaledToFit()
    } else if let img = DiyanetImageCache.load(rel) {
      Image(uiImage: img).renderingMode(.template).resizable().scaledToFit()
        .foregroundStyle(DiyanetImage.isInkSymbol(rel) ? ink : accent)
    } else {
      Ionicon("volume-high-outline", size: 20, color: ink)
    }
  }
}

/// `**kalın**`, `⟦red:x⟧` (altın kalın) ve `⟦img:...⟧` (satır içi görsel) destekli Diyanet metni.
@MainActor
func learnRichText(_ text: String, accent: Color, inlineHeight: CGFloat = 17) -> Text {
  let segments = LearnDiyanetBuilder.richSegments(learnDirectional(text))
  guard !segments.isEmpty else { return Text("") }
  return segments.reduce(Text("")) { acc, seg in
    switch seg {
    case .plain(let s):
      return acc + Text(s)
    case .bold(let s):
      return acc + Text(s).bold()
    case .accent(let s):
      return acc + Text(s).bold().foregroundStyle(accent)
    case .image(let rel):
      guard let img = DiyanetImageCache.inlineScaled(rel, height: inlineHeight) else { return acc }
      return acc + Text(Image(uiImage: img)).foregroundStyle(accent)
    }
  }
}

/// `**kalın**` işaretli metin (satır sonları korunur). Çözülemezse düz metin.
func learnMarkdown(_ text: String) -> AttributedString {
  let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
  return (try? AttributedString(markdown: learnDirectional(text), options: options)) ?? AttributedString(learnDirectional(text))
}

/// Odak harfi `{}` içinde işaretli Arapça: odak harfi vurgu renginde, gerisi düz.
func learnMarkedArabic(_ marked: String, size: Double, color: Color, accent: Color) -> AttributedString {
  var out = AttributedString()
  var inside = false
  var buffer = String.UnicodeScalarView()
  func flush() {
    guard !buffer.isEmpty else { return }
    var piece = AttributedString(QuranFont.text(String(buffer)))
    piece.font = .custom(QuranFont.name, size: size)
    piece.foregroundColor = inside ? accent : color
    out.append(piece)
    buffer.removeAll()
  }
  // Karakter değil skaler: hareke ya da birleştirici `{` işaretine yapışınca tek karakter sayılır ve parantez ekranda görünürdü.
  for scalar in marked.unicodeScalars {
    if scalar == "{" { flush(); inside = true } else if scalar == "}" { flush(); inside = false } else { buffer.append(scalar) }
  }
  flush()
  return out
}

/// Diyanet alt dersi (`tileBoard`): başlık, açıklama ve "Açıklamayı dinle"; gruplar halinde dokununca sesi çalan karolar.
/// Karoya dokununca sesi çalar ve karo vurgulanır; satırın "Ritmik oku" düğmesi satırı baştan sona çalar ve satırın karolarını vurgular.
struct LearnTileBoardCard: View {
  @Environment(\.tokens) private var tokens
  let step: LearnTileBoardStep
  /// Okuma sayfası etiketi için (yalnız metin adımlarında kullanılır).
  var section: LearnSection?
  var lessonTitle: String?
  @State private var active: String?
  @Bindable private var player = LearnAudioPlayer.shared

  var body: some View {
    Group {
      if step.isReadingPage, let section {
        LearnReadingPage(step: step, section: section, lessonTitle: lessonTitle)
      } else {
        VStack(alignment: .leading, spacing: 14) {
          header
          ForEach(step.groups) { group in groupView(group) }
        }
      }
    }
    .onChange(of: player.playing) { _, playing in if playing == nil { active = nil } }
    .onDisappear { active = nil }
  }

  // MARK: Ses

  private func play(_ audio: LearnAudio?, id: String) {
    guard let audio else { return }
    Haptics.impact(.light)
    if audio.needsPack { Toast.info(t("learn.diyanet.needPack")); return }
    if active == id, player.playing == audio {
      player.stop()
      active = nil
      return
    }
    player.play(audio)
    if player.failed { Toast.error(t("learn.audioFailed")); active = nil } else { active = id }
  }

  private func pill(_ title: String, icon: String = "volume-high-outline", audio: LearnAudio, id: String) -> some View {
    let on = active == id
    return Button { play(audio, id: id) } label: {
      HStack(spacing: 7) {
        Ionicon(on ? "stop-circle-outline" : icon, size: 18, color: tokens.learn.accent)
        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent)
      }
      .padding(.horizontal, 17.5).frame(height: 42)
      .background(tokens.learn.accentSoft, in: .capsule)
    }
    .buttonStyle(PressableStyle())
    .opacity(audio.needsPack ? 0.55 : 1)
  }

  private func smallListen(_ audio: LearnAudio, id: String) -> some View {
    let on = active == id
    return Button { play(audio, id: id) } label: {
      Ionicon(on ? "stop-circle-outline" : "volume-high-outline", size: 17, color: tokens.learn.accent)
        .frame(width: 36, height: 36).background(tokens.learn.accentSoft, in: .circle)
    }
    .buttonStyle(PressableStyle())
    .opacity(audio.needsPack ? 0.55 : 1)
    .accessibilityLabel(t("learn.listen"))
  }

  // MARK: Başlık

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 12) {
        Text(learnDirectional(step.title)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .frame(maxWidth: .infinity, alignment: .leading)
        if let titleImage = step.titleImage, DiyanetImage.url(titleImage) != nil {
          DiyanetGraphic(rel: titleImage, ink: tokens.textPrimary, accent: tokens.learn.gold)
            .frame(maxWidth: 112, maxHeight: 44)
        }
      }
      if let description = step.description, !description.isEmpty {
        learnRichText(description, accent: tokens.learn.gold).font(.system(size: 15)).lineSpacing(4).foregroundStyle(tokens.textPrimary)
      }
      if let audio = step.descriptionAudio { pill(t("learn.diyanet.listenDescription"), audio: audio, id: "description") }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.learn.card, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
  }

  // MARK: Grup

  private func groupView(_ group: LearnTileGroup) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      if let title = group.title, !title.isEmpty {
        HStack(spacing: 10) {
          Text(learnDirectional(title)).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let audio = group.titleAudio { smallListen(audio, id: group.id + ".title") }
        }.padding(.top, 4)
      }
      if let note = group.preNote, !note.isEmpty { noteCard(note, audio: group.preNoteAudio, id: group.id + ".pre") }
      if let ritmik = group.ritmik { pill(t("learn.diyanet.ritmik"), icon: "musical-notes-outline", audio: ritmik, id: group.id + ".ritmik") }
      let reserve = group.rows.contains { $0.ritmik != nil }
      if reserve {
        Text(learnDirectional(t("learn.diyanet.ritmikHint"))).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
      ForEach(group.rows) { row in rowView(row, reserve: reserve, groupRitmik: active == group.id + ".ritmik") }
      ForEach(group.verses) { verse in verseView(verse) }
      if let reference = group.reference, !reference.isEmpty {
        Text(learnDirectional(reference)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
      }
      ForEach(group.footerVerses) { verse in verseView(verse) }
      if let note = group.note, !note.isEmpty { noteCard(note, audio: group.noteAudio, id: group.id + ".note") }
    }
  }

  /// Not: Arapça paragraflar (Kur'an yazı tipiyle) ve düz paragraflar; yanında küçük dinle düğmesi.
  private func noteCard(_ note: String, audio: LearnAudio?, id: String) -> some View {
    let paragraphs = note.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    return HStack(alignment: .top, spacing: 10) {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
          if LearnDiyanetBuilder.hasLatin(paragraph) {
            learnRichText(paragraph, accent: tokens.learn.gold).font(.system(size: 15)).lineSpacing(4).foregroundStyle(tokens.textPrimary)
          } else {
            LearnArabic(text: paragraph, size: 26, color: tokens.textPrimary)
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      if let audio { smallListen(audio, id: id) }
    }
    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.learn.fill, in: .rect(cornerRadius: 21))
  }

  // MARK: Satır ve karo

  private func rowView(_ row: LearnTileRow, reserve: Bool, groupRitmik: Bool) -> some View {
    let rowActive = active == row.id || groupRitmik
    return HStack(spacing: 8) {
      if let ritmik = row.ritmik {
        Button { play(ritmik, id: row.id) } label: {
          Ionicon(active == row.id ? "stop-circle-outline" : "musical-notes-outline", size: 17, color: tokens.learn.accent)
            .frame(width: 36, height: 36).background(tokens.learn.accentSoft, in: .circle)
        }
        .buttonStyle(PressableStyle())
        .opacity(ritmik.needsPack ? 0.55 : 1)
        .accessibilityLabel(t("learn.diyanet.ritmik"))
      } else if reserve {
        Color.clear.frame(width: 36, height: 36)
      }
      HStack(spacing: 6) {
        ForEach(row.tiles) { tile in tileView(tile, count: row.tiles.count, rowActive: rowActive) }
      }
      .environment(\.layoutDirection, .rightToLeft)
    }
    .padding(row.highlighted ? 6 : 0)
    .background(row.highlighted ? tokens.learn.fill : Color.clear, in: .rect(cornerRadius: 17.5))
  }

  private func tileView(_ tile: LearnTile, count: Int, rowActive: Bool, fill: Bool = true) -> some View {
    let lit = rowActive || active == tile.id
    let size: Double = [1: 34, 2: 30, 3: 28, 4: 26][count] ?? 23
    let textColor: Color = lit ? tokens.learn.onAccent : tile.header ? tokens.learn.accent : tokens.textPrimary
    return Button { play(tile.audio, id: tile.id) } label: {
      Group {
        switch tile.content {
        case .arabic(let text, let marked):
          if let marked, marked.contains("{") {
            Text(learnMarkedArabic(marked, size: size, color: textColor, accent: lit ? tokens.learn.onAccent : tokens.learn.gold))
          } else {
            Text(QuranFont.text(text)).font(.custom(QuranFont.name, size: size)).foregroundStyle(textColor)
          }
        case .label(let text):
          Text(learnDirectional(text)).font(.system(size: count == 1 ? 15 : 13, weight: tile.header ? .semibold : .regular)).foregroundStyle(textColor)
            .multilineTextAlignment(.center)
        case .image(let rel, let label):
          let highlight = lit ? tokens.learn.onAccent : tokens.learn.gold
          if let label {
            HStack(alignment: .center, spacing: 10) {
              if DiyanetImage.url(rel) != nil {
                DiyanetGraphic(rel: rel, ink: textColor, accent: highlight).frame(width: 28, height: 18)
              }
              Text(learnDirectional(DiyanetImage.stripLeadingSign(label)))
                .font(.system(size: count == 1 ? 15 : 13, weight: tile.header ? .semibold : .regular))
                .foregroundStyle(textColor)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .environment(\.layoutDirection, Localizer.shared.language.isRTL ? .rightToLeft : .leftToRight)
          } else if DiyanetImage.isTwoColorDiagram(rel) {
            DiyanetGraphic(rel: rel, ink: textColor, accent: highlight)
              .frame(maxWidth: .infinity).frame(height: 96)
          } else {
            DiyanetGraphic(rel: rel, ink: textColor, accent: highlight)
              .frame(maxWidth: .infinity).frame(height: 40)
          }
        case .speaker:
          Ionicon("volume-high-outline", size: 20, color: textColor)
        }
      }
      .lineLimit(count == 1 ? nil : 2).minimumScaleFactor(0.5)
      .padding(.horizontal, 6).padding(.vertical, 8)
      .frame(maxWidth: fill ? .infinity : nil, minHeight: 54)
      .background(lit ? tokens.learn.accent : tile.header ? tokens.learn.accentSoft : tokens.learn.card, in: .rect(cornerRadius: 17.5))
      .overlay(RoundedRectangle(cornerRadius: 17.5).stroke(lit ? Color.clear : tokens.learn.line, lineWidth: 1))
      .opacity(tile.audio?.needsPack == true ? 0.7 : 1)
    }
    .buttonStyle(PressableStyle())
    .disabled(tile.audio == nil)
  }

  // MARK: Ayet

  private func verseView(_ verse: LearnTileVerse) -> some View {
    let lit = active == verse.id
    return VStack(alignment: .leading, spacing: 8) {
      if verse.words.isEmpty {
        Button { play(verse.audio, id: verse.id) } label: {
          LearnArabic(text: verse.arabic, size: 26, color: lit ? tokens.learn.onAccent : tokens.textPrimary)
            .padding(14).frame(maxWidth: .infinity)
            .background(lit ? tokens.learn.accent : tokens.learn.card, in: .rect(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(lit ? Color.clear : tokens.learn.line, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(verse.audio == nil)
      } else {
        FlowLayout(spacing: 8) {
          ForEach(verse.words) { word in tileView(word, count: 1, rowActive: false, fill: false) }
        }
        .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
      }
      if let number = verse.number {
        Text("\(number)").font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.textSecondary).tabularNumbers().padding(.horizontal, 6)
      }
    }
  }
}
