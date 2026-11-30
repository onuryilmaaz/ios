import SwiftUI

extension DebugLaunch {
  /// -SalahDebugLearnReadingActive 1: okuma sayfasında ilk paragrafı "çalıyor" gösterir (yalnız Debug, ses çalmaz).
  static var learnReadingActive: Bool {
    #if DEBUG
    return UserDefaults.standard.bool(forKey: "SalahDebugLearnReadingActive")
    #else
    return false
    #endif
  }
}

extension LearnTileBoardStep {
  /// Yalnız not ve açıklama metni olan adım (Ön Söz, Giriş, Son Söz): okuma sayfası olarak çizilir.
  var isReadingPage: Bool {
    let hasText = groups.contains { ($0.preNote?.isEmpty == false) || ($0.note?.isEmpty == false) } || (description?.isEmpty == false)
    return hasText && groups.allSatisfy { $0.rows.isEmpty && $0.verses.isEmpty && $0.footerVerses.isEmpty && $0.ritmik == nil }
  }
}

/// Okuma sayfası: ünite kartuşu başlığı, mihrap kemerinde kurs animasyonu, tezhip çerçeveli tek "sayfa" ve süslü ayraçlar.
/// Davranış `LearnTileBoardCard` ile aynıdır: paragraf başına ses, paket yoksa düğmeler pasif.
struct LearnReadingPage: View {
  @Environment(\.tokens) private var tokens
  let step: LearnTileBoardStep
  let section: LearnSection
  var lessonTitle: String?
  @State private var active: String?
  @Bindable private var player = LearnAudioPlayer.shared

  private struct Block: Identifiable {
    var id: String
    var heading: String?
    var headingAudio: LearnAudio?
    var text: String
    var audio: LearnAudio?
  }

  private var look: LearnLook { LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark) }

  private var blocks: [Block] {
    var out: [Block] = []
    if let description = step.description, !description.isEmpty {
      out.append(Block(id: "description", text: description, audio: step.descriptionAudio))
    }
    for group in step.groups {
      var heading = group.title.flatMap { $0.isEmpty ? nil : $0 }
      if let note = group.preNote, !note.isEmpty {
        out.append(Block(id: group.id + ".pre", heading: heading, headingAudio: group.titleAudio, text: note, audio: group.preNoteAudio))
        heading = nil
      }
      if let note = group.note, !note.isEmpty {
        out.append(Block(id: group.id + ".note", heading: heading, headingAudio: group.titleAudio, text: note, audio: group.noteAudio))
      }
    }
    return out
  }

  var body: some View {
    let look = look
    VStack(spacing: 12) {
      ZStack {
        LearnMihrab(rise: 14).stroke(look.gold, lineWidth: 1).frame(width: 96, height: 92)
        LearnCourseLottie(section: section).frame(width: 72, height: 72).offset(y: 4)
      }
      .padding(.top, 4).accessibilityHidden(true)
      LearnPathUnitHeader(title: step.title, subtitle: "", done: false, featured: false)
      Text(learnDirectional([t(section.titleKey), lessonTitle].compactMap { $0 }.joined(separator: " · ")))
        .font(.system(size: 13)).foregroundStyle(look.gold).multilineTextAlignment(.center)
      page(look)
    }
    .onAppear { if DebugLaunch.learnReadingActive { active = blocks.first?.id } }
    .onChange(of: player.playing) { _, playing in if playing == nil, !DebugLaunch.learnReadingActive { active = nil } }
    .onDisappear { active = nil }
  }

  // MARK: Sayfa

  private func page(_ look: LearnLook) -> some View {
    let list = blocks
    return VStack(alignment: .leading, spacing: 14) {
      ForEach(Array(list.enumerated()), id: \.element.id) { index, block in
        if index > 0 { divider(look) }
        blockView(block, look)
      }
    }
    .padding(.horizontal, 18).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.card, in: .rect(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).stroke(look.gold, lineWidth: 1.5))
    .overlay(RoundedRectangle(cornerRadius: 18).stroke(look.gold.opacity(0.7), lineWidth: 0.75).padding(5.5))
    .overlay { corners(look) }
  }

  private func corners(_ look: LearnLook) -> some View {
    VStack {
      HStack { star(look); Spacer(); star(look) }
      Spacer()
      HStack { star(look); Spacer(); star(look) }
    }.padding(1).allowsHitTesting(false).accessibilityHidden(true)
  }

  private func star(_ look: LearnLook) -> some View {
    LearnStar().fill(look.gold).frame(width: 9, height: 9).padding(4).background(look.card, in: .circle)
  }

  private func divider(_ look: LearnLook) -> some View {
    HStack(spacing: 8) {
      Rectangle().fill(look.gold.opacity(0.5)).frame(width: 28, height: 1)
      LearnStar().fill(look.gold.opacity(0.7)).frame(width: 9, height: 9)
      Rectangle().fill(look.gold.opacity(0.5)).frame(width: 28, height: 1)
    }.frame(maxWidth: .infinity).accessibilityHidden(true)
  }

  // MARK: Paragraf

  private func blockView(_ block: Block, _ look: LearnLook) -> some View {
    let on = active == block.id
    let paragraphs = block.text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let highlight: Color = look.style == .tezhip ? (tokens.isDark ? Gold.s300.opacity(0.12) : Gold.s50) : (tokens.isDark ? Color(hex: 0x3fb2b0).opacity(0.14) : Color(hex: 0xe6f4f3))
    return VStack(alignment: .leading, spacing: 8) {
      if let heading = block.heading {
        HStack(spacing: 10) {
          Text(learnDirectional(heading)).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink).frame(maxWidth: .infinity, alignment: .leading)
          if let audio = block.headingAudio { listenButton(audio, id: block.id + ".heading", look) }
        }
      }
      HStack(alignment: .top, spacing: 10) {
        if let audio = block.audio { listenButton(audio, id: block.id, look) }
        VStack(alignment: .leading, spacing: 14) {
          ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
            paragraphView(paragraph, look)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.horizontal, 8).padding(.vertical, 8)
    .background(on ? highlight : Color.clear, in: .rect(cornerRadius: 12))
    .overlay(alignment: .leading) { if on { Capsule().fill(look.gold).frame(width: 2).padding(.vertical, 6) } }
  }

  @ViewBuilder private func paragraphView(_ paragraph: String, _ look: LearnLook) -> some View {
    if LearnDiyanetBuilder.hasLatin(paragraph) {
      body(paragraph, look)
    } else {
      LearnArabic(text: paragraph, size: 26, color: look.ink)
    }
  }

  /// Metin 17 pt, rahat satır aralığı.
  private func body(_ text: String, _ look: LearnLook) -> some View {
    learnRichText(text, accent: look.gold, inlineHeight: 19).font(.system(size: 17)).foregroundStyle(look.ink)
      .lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: Ses

  private func listenButton(_ audio: LearnAudio, id: String, _ look: LearnLook) -> some View {
    let on = active == id
    return Button { play(audio, id: id) } label: {
      Ionicon(on ? "stop" : "play", size: 12, color: look.gold).frame(width: 28, height: 28)
        .overlay(Circle().stroke(look.gold.opacity(on ? 1 : 0.6), lineWidth: 1))
        .frame(width: 36, height: 36).contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .opacity(audio.needsPack ? 0.4 : 1)
    .disabled(audio.needsPack)
    .accessibilityLabel(t("learn.listen"))
  }

  private func play(_ audio: LearnAudio, id: String) {
    Haptics.impact(.light)
    if active == id, player.playing == audio {
      player.stop()
      active = nil
      return
    }
    player.play(audio)
    if player.failed { Toast.error(t("learn.audioFailed")); active = nil } else { active = id }
  }
}
