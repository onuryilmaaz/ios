import SwiftUI

// Okuma dersinin ortak parçaları ve ayet kelimeleri adımı.

/// Latin okunuş: arayüz dili ne olursa olsun soldan sağa.
struct LearnReadingText: View {
  @Environment(\.tokens) private var tokens
  let text: String
  var size: Double = 15
  var color: Color?

  var body: some View {
    Text(verbatim: text).font(.system(size: size, weight: .semibold)).foregroundStyle(color ?? tokens.learn.accent)
      .multilineTextAlignment(.center).environment(\.layoutDirection, .leftToRight)
  }
}

/// Sivri kemerli mihrap çerçevesi.
nonisolated struct LearnPointedArch: Shape {
  func path(in rect: CGRect) -> Path {
    let spring = rect.minY + rect.height * 0.42
    var p = Path()
    p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    p.addLine(to: CGPoint(x: rect.minX, y: spring))
    p.addCurve(
      to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.2),
      control2: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.minY + rect.height * 0.12))
    p.addCurve(
      to: CGPoint(x: rect.maxX, y: spring), control1: CGPoint(x: rect.maxX - rect.width * 0.3, y: rect.minY + rect.height * 0.12),
      control2: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.2))
    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    p.closeSubpath()
    return p
  }
}

/// Okunacak kelime: altın kenarlı mihrap içinde büyük Arapça, altında isteğe bağlı okunuş.
struct LearnMihrabWord: View {
  @Environment(\.tokens) private var tokens
  let arabic: String
  var reading: String?
  /// `arabic` içinde vurgulanacak aralık: üç parçanın ortası (tek metin kalır, harfler bitişik).
  var parts: [String]?

  private var text: AttributedString {
    guard let parts, parts.count == 3 else { return AttributedString(QuranFont.text(arabic)) }
    var out = AttributedString()
    for (i, part) in parts.enumerated() {
      var piece = AttributedString(QuranFont.text(part))
      piece.foregroundColor = i == 1 ? tokens.learn.gold : tokens.textPrimary
      out += piece
    }
    return out
  }

  var body: some View {
    let look = tokens.learn
    VStack(spacing: 7) {
      Text(text).font(.custom(QuranFont.name, size: 58)).foregroundStyle(tokens.textPrimary)
        .lineLimit(1).minimumScaleFactor(0.5).environment(\.layoutDirection, .rightToLeft)
      if let reading { LearnReadingText(text: reading, size: 24) }
    }
    .padding(.horizontal, 21).padding(.top, 62).padding(.bottom, 21)
    .frame(maxWidth: 270, minHeight: 240)
    .background { LearnPointedArch().fill(look.quranCard) }
    .overlay { LearnPointedArch().stroke(look.gold, lineWidth: 1.5) }
    .overlay { LearnPointedArch().stroke(look.gold.opacity(0.45), lineWidth: 0.8).padding(8) }
    .overlay(alignment: .top) { LearnStar().stroke(look.gold, lineWidth: 1.2).frame(width: 20, height: 20).padding(.top, 34) }
    .frame(maxWidth: .infinity)
  }
}

/// Kelime seslerini sırayla çalar; çalan kelimenin sırası `current`.
@MainActor
@Observable
final class LearnWordSequence {
  private(set) var current: Int?
  private(set) var isPlaying = false
  @ObservationIgnored private var task: Task<Void, Never>?

  func play(_ audios: [LearnAudio?]) {
    stop()
    QuranAudioPlayer.shared.stop()
    isPlaying = true
    task = Task {
      let player = LearnAudioPlayer.shared
      for (i, audio) in audios.enumerated() {
        guard let audio else { continue }
        current = i
        player.play(audio)
        // Yüklenemeyen ses bitiş bildirmez: en çok 6 sn beklenir.
        var waited = 0
        while player.playing == audio, waited < 6000 {
          try? await Task.sleep(for: .milliseconds(60))
          if Task.isCancelled { return }
          waited += 60
        }
      }
      current = nil
      isPlaying = false
    }
  }

  func stop() {
    guard isPlaying else { return }
    task?.cancel()
    task = nil
    current = nil
    isPlaying = false
    LearnAudioPlayer.shared.stop()
  }
}

/// Kelime sesleri için "Dinle" düğmesi.
struct LearnSequenceButton: View {
  @Environment(\.tokens) private var tokens
  let sequence: LearnWordSequence
  let audios: [LearnAudio?]

  var body: some View {
    Button {
      Haptics.impact(.light)
      if sequence.isPlaying { sequence.stop() } else { sequence.play(audios) }
    } label: {
      HStack(spacing: 7) {
        Ionicon(sequence.isPlaying ? "stop-circle-outline" : "volume-high-outline", size: 18, color: tokens.learn.accent)
        Text(t("learn.listen")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent)
      }
      .padding(.horizontal, 17.5).frame(height: 44)
      .background(tokens.learn.accentSoft, in: .capsule)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("learn.listen"))
  }
}

/// Adım başlığı kartı.
struct LearnStepHeading: View {
  @Environment(\.tokens) private var tokens
  let title: String
  var hint: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(learnDirectional(title)).font(.system(size: 22, weight: .bold)).foregroundStyle(tokens.textPrimary)
      if let hint { Text(learnDirectional(hint)).font(.system(size: 15)).foregroundStyle(tokens.textSecondary) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Satırları ortalayan akış düzeni (RTL'yi SwiftUI aynalar).
struct CenteredFlowLayout: Layout {
  var spacing: CGFloat = 8

  private func rows(_ subviews: Subviews, width: CGFloat) -> [(items: [(Int, CGSize)], size: CGSize)] {
    var out: [(items: [(Int, CGSize)], size: CGSize)] = []
    for (i, view) in subviews.enumerated() {
      let size = view.sizeThatFits(.unspecified)
      if let last = out.last, last.size.width + spacing + size.width <= width {
        out[out.count - 1].items.append((i, size))
        out[out.count - 1].size = CGSize(width: last.size.width + spacing + size.width, height: max(last.size.height, size.height))
      } else {
        out.append(([(i, size)], size))
      }
    }
    return out
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let list = rows(subviews, width: proposal.width ?? .infinity)
    return CGSize(
      width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? list.map(\.size.width).max() ?? 0,
      height: list.map(\.size.height).reduce(0, +) + spacing * CGFloat(max(0, list.count - 1)))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for row in rows(subviews, width: bounds.width) {
      var x = bounds.minX + (bounds.width - row.size.width) / 2
      for (i, size) in row.items {
        subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
        x += size.width + spacing
      }
      y += row.size.height + spacing
    }
  }
}

/// Dinle-seç sorusunun büyük yuvarlak dinle düğmesi.
struct LearnRoundListen: View {
  @Environment(\.tokens) private var tokens
  let audio: LearnAudio

  var body: some View {
    let playing = LearnAudioPlayer.shared.playing == audio
    Button {
      Haptics.impact(.light)
      LearnAudioPlayer.shared.play(audio)
    } label: {
      Ionicon("volume-high-outline", size: 44, color: tokens.learn.onAccent).frame(width: 112, height: 112)
        .background(tokens.learn.accent, in: .circle)
        .overlay(Circle().stroke(tokens.learn.gold, lineWidth: playing ? 3 : 0).padding(-7))
    }
    .buttonStyle(PressableStyle()).accessibilityLabel(t("learn.listen"))
  }
}

/// Ayetin kelime kutuları: "Dinle" sırayla çalar; dokunulan kelime çalar ve okunuşu açılır.
struct LearnVerseWordsCard: View {
  @Environment(\.tokens) private var tokens
  let step: LearnVerseWordsStep
  @State private var sequence = LearnWordSequence()
  @State private var opened = Set<Int>()

  var body: some View {
    VStack(spacing: 14) {
      LearnStepHeading(title: t("learn.read.verseTitle"), hint: step.words.contains { $0.reading != nil } ? t("learn.read.verseHint") : nil)
      Text(learnDirectional(step.title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.textSecondary)
      Spacer(minLength: 0)
      CenteredFlowLayout(spacing: 7) {
        ForEach(Array(step.words.enumerated()), id: \.offset) { i, word in box(i, word) }
      }
      .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity)
      Spacer(minLength: 0)
      LearnSequenceButton(sequence: sequence, audios: step.words.map(\.audio))
    }
    .onDisappear { sequence.stop() }
  }

  private func box(_ i: Int, _ word: LearnReadingWord) -> some View {
    let playing = sequence.current == i
    let shown = opened.contains(i)
    return Button {
      Haptics.impact(.light)
      sequence.stop()
      opened.insert(i)
      if let audio = word.audio { LearnAudioPlayer.shared.play(audio) }
    } label: {
      VStack(spacing: 3.5) {
        Text(QuranFont.text(word.arabic)).font(.custom(QuranFont.name, size: 34))
          .foregroundStyle(word.isNew ? tokens.learn.accent : tokens.textPrimary)
        // Yer baştan ayrılır: okunuş açılınca kutular kaymaz.
        if let reading = word.reading { LearnReadingText(text: reading, size: 15, color: tokens.textSecondary).opacity(shown ? 1 : 0) }
      }
      .padding(.horizontal, 10.5).padding(.vertical, 7).frame(minWidth: 44, minHeight: 44)
      .background(word.isNew ? tokens.learn.accentSoft : tokens.learn.quranCard, in: .rect(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(playing ? tokens.learn.gold : tokens.learn.quranLine, lineWidth: playing ? 2 : 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(shown ? [word.arabic, word.reading].compactMap { $0 }.joined(separator: ", ") : word.arabic)
    .accessibilityAddTraits(playing ? .isSelected : [])
  }
}
