import SwiftUI

// Okuma dersinin puansız etkinlikleri: heceleme, eşleştirme, sıralama.

/// Yanlış dokunuşta kısa sallanma (hareketi azalt açıksa yalnız titreşim).
private struct LearnReadingShake: GeometryEffect {
  var count: CGFloat
  var animatableData: CGFloat {
    get { count }
    set { count = newValue }
  }
  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: 5 * sin(count * .pi * 4), y: 0))
  }
}

/// Hece kutuları sırayla dokunulur; hepsi açılınca "Birleştir" bütün kelimeyi okutur.
struct LearnSpellCard: View {
  @Environment(\.tokens) private var tokens
  let step: LearnSpellStep
  let onDone: () -> Void
  @State private var opened = 0
  @State private var joined = false

  var body: some View {
    VStack(spacing: 14) {
      LearnStepHeading(title: t("learn.read.spellTitle"))
      Spacer(minLength: 0)
      HStack(spacing: 9) {
        ForEach(Array(step.syllables.enumerated()), id: \.offset) { i, syllable in box(i, syllable) }
      }
      .environment(\.layoutDirection, .rightToLeft)
      if joined {
        Button {
          Haptics.impact(.light)
          play()
        } label: {
          LearnMihrabWord(arabic: step.word.arabic, reading: step.word.reading)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel([step.word.arabic, step.word.reading].compactMap { $0 }.joined(separator: ", "))
      } else if opened == step.syllables.count {
        LearnButton(title: t("learn.read.join")) {
          Haptics.impact(.medium)
          joined = true
          play()
          onDone()
        }
      }
      Spacer(minLength: 0)
    }
  }

  private func play() {
    if let audio = step.word.audio { LearnAudioPlayer.shared.play(audio) }
  }

  private func box(_ i: Int, _ syllable: LearnSyllable) -> some View {
    let open = i < opened, next = i == opened
    return Button {
      guard next else { return }
      Haptics.impact(.light)
      opened += 1
    } label: {
      VStack(spacing: 3.5) {
        Text(QuranFont.text(syllable.arabic)).font(.custom(QuranFont.name, size: 40)).foregroundStyle(tokens.textPrimary)
        if let reading = syllable.reading { LearnReadingText(text: reading, size: 17).opacity(open ? 1 : 0) }
      }
      .lineLimit(1).minimumScaleFactor(0.6)
      .padding(.horizontal, 5).padding(.vertical, 7).frame(maxWidth: 110, minHeight: 116)
      .background(open ? tokens.learn.accentSoft : tokens.learn.quranCard, in: .rect(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(next ? tokens.learn.accent : tokens.learn.quranLine, lineWidth: next ? 2 : 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(open ? [syllable.arabic, syllable.reading].compactMap { $0 }.joined(separator: ", ") : syllable.arabic)
  }
}

/// Kelime ile okunuşunu (Arapça arayüzde sesini) eşleştirme.
struct LearnMatchCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let step: LearnMatchStep
  let onDone: () -> Void
  private struct Pick: Equatable {
    var isWord: Bool
    var index: Int
  }
  @State private var picked: Pick?
  @State private var matched = Set<Int>()
  @State private var wrong: [Pick] = []
  @State private var shakes: CGFloat = 0

  private var hear: Bool { step.words.allSatisfy { $0.reading == nil } }

  var body: some View {
    VStack(spacing: 14) {
      LearnStepHeading(title: t(hear ? "learn.read.matchHear" : "learn.read.matchTitle"))
      Spacer(minLength: 0)
      HStack(alignment: .top, spacing: 10.5) {
        VStack(spacing: 10.5) { ForEach(step.order, id: \.self) { cell(Pick(isWord: false, index: $0)) } }
        VStack(spacing: 10.5) { ForEach(step.words.indices, id: \.self) { cell(Pick(isWord: true, index: $0)) } }
      }
      Spacer(minLength: 0)
    }
  }

  private func cell(_ pick: Pick) -> some View {
    let word = step.words[pick.index]
    let done = matched.contains(pick.index), selected = picked == pick, bad = wrong.contains(pick)
    let border: Color = bad ? tokens.danger : done || selected ? tokens.learn.accent : tokens.learn.quranLine
    return Button { tap(pick) } label: {
      Group {
        if pick.isWord {
          Text(QuranFont.text(word.arabic)).font(.custom(QuranFont.name, size: 26)).foregroundStyle(tokens.textPrimary)
        } else if let reading = word.reading {
          LearnReadingText(text: reading, size: 16, color: tokens.textPrimary)
        } else {
          Ionicon("volume-high-outline", size: 24, color: tokens.learn.accent)
        }
      }
      .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 84)
      .background(done || selected ? tokens.learn.accentSoft : tokens.learn.card, in: .rect(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(border, lineWidth: selected || bad ? 1.5 : 1))
      .opacity(done ? 0.55 : 1)
    }
    .buttonStyle(PressableStyle())
    .disabled(done)
    .modifier(LearnReadingShake(count: bad ? shakes : 0))
    .accessibilityLabel(pick.isWord ? word.arabic : word.reading ?? t("learn.listen"))
    .accessibilityAddTraits(selected || done ? .isSelected : [])
  }

  private func tap(_ pick: Pick) {
    Haptics.impact(.light)
    // Arapça arayüzde kelimeye dokunmak sesi vermez (cevabı ele verirdi).
    if pick.isWord != hear, let audio = step.words[pick.index].audio { LearnAudioPlayer.shared.play(audio) }
    wrong = []
    guard let first = picked, first.isWord != pick.isWord else {
      picked = picked == pick ? nil : pick
      return
    }
    picked = nil
    if first.index == pick.index {
      matched.insert(pick.index)
      Haptics.notify(.success)
      if matched.count == step.words.count { onDone() }
    } else {
      Haptics.notify(.error)
      wrong = [first, pick]
      shakes = 0
      if !reduceMotion { withAnimation(.linear(duration: 0.35)) { shakes = 1 } }
      Task {
        try? await Task.sleep(for: .milliseconds(500))
        if wrong == [first, pick] { wrong = [] }
      }
    }
  }
}

/// Ayeti dinle, karışık kelimeleri doğru sırayla diz; yanlış dokunuş kabul edilmez.
struct LearnOrderCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let step: LearnOrderStep
  let onDone: () -> Void
  @State private var placed: [Int] = []
  @State private var wrong: Int?
  @State private var shakes: CGFloat = 0

  var body: some View {
    VStack(spacing: 14) {
      LearnStepHeading(title: t("learn.read.orderTitle"))
      VerseListenButton(refs: [step.ref], showsTitle: true)
      Spacer(minLength: 0)
      CenteredFlowLayout(spacing: 7) {
        ForEach(Array(placed.enumerated()), id: \.offset) { _, index in
          Text(QuranFont.text(step.words[index])).font(.custom(QuranFont.name, size: 26)).foregroundStyle(tokens.textPrimary)
            .padding(.horizontal, 10.5).padding(.vertical, 5).background(tokens.learn.accentSoft, in: .rect(cornerRadius: 14))
        }
      }
      .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, minHeight: 66, alignment: .top)
      Rectangle().fill(tokens.learn.line).frame(height: 1)
      CenteredFlowLayout(spacing: 9) {
        ForEach(step.bank, id: \.self) { tile($0) }
      }
      .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity)
      Spacer(minLength: 0)
    }
    .task {
      let verses = await VerseAudio.verses([step.ref])
      guard !verses.isEmpty, !Task.isCancelled else { return }
      let player = QuranAudioPlayer.shared
      player.configure(verses)
      player.repeatMode = .off
      player.play(index: 0)
    }
    .onDisappear { QuranAudioPlayer.shared.stop() }
  }

  private func tile(_ index: Int) -> some View {
    let used = placed.contains(index), bad = wrong == index
    return Button {
      guard step.accepts(index, at: placed.count) else {
        Haptics.notify(.error)
        wrong = index
        shakes = 0
        if !reduceMotion { withAnimation(.linear(duration: 0.35)) { shakes = 1 } }
        return
      }
      Haptics.impact(.light)
      wrong = nil
      placed.append(index)
      if placed.count == step.words.count {
        Haptics.notify(.success)
        onDone()
      }
    } label: {
      Text(QuranFont.text(step.words[index])).font(.custom(QuranFont.name, size: 26)).foregroundStyle(tokens.textPrimary)
        .padding(.horizontal, 12).padding(.vertical, 7).frame(minWidth: 44, minHeight: 52)
        .background(tokens.learn.card, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(bad ? tokens.danger : tokens.learn.line, lineWidth: bad ? 1.5 : 1))
    }
    .buttonStyle(PressableStyle())
    .modifier(LearnReadingShake(count: bad ? shakes : 0))
    .disabled(used)
    .opacity(used ? 0 : 1)
    .accessibilityHidden(used)
    .accessibilityLabel(step.words[index])
  }
}
