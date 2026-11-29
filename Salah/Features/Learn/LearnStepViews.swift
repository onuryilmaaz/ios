import SwiftUI

/// Ders ve tekrar kartlarındaki ayet: Tecvid'de akan metin (yalnız `highlight` sınıfları renkli),
/// Kelimeler'de kelimeler ayrı kutular; altında isteğe bağlı meal ve ayet sesi.
struct LearnVerseView: View {
  @Environment(\.tokens) private var tokens
  let verse: LearnVerse
  var size: Double = 28

  var body: some View {
    VStack(spacing: 14) {
      if verse.chips { chips } else { flowing }
      if let translation = verse.translation, !translation.isEmpty {
        Text(learnDirectional(translation)).font(.system(size: 15)).lineSpacing(4).foregroundStyle(tokens.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
      }
      if verse.showsAudio { VerseListenButton(refs: [verse.ref], showsTitle: true) }
    }
  }

  private var flowing: some View {
    QuranArabicText.styled(
      text: "", segments: LearnVerseWords.joined(verse.words, keep: verse.highlight), color: tokens.textPrimary, accent: tokens.accent, size: size
    )
    .lineSpacing(size * 0.7).multilineTextAlignment(.center).frame(maxWidth: .infinity, alignment: .center)
    .environment(\.layoutDirection, .rightToLeft)
  }

  private var chips: some View {
    FlowLayout(spacing: 7) {
      ForEach(Array(verse.words.enumerated()), id: \.offset) { i, word in
        let marked = verse.marked.contains(i)
        Text(QuranFont.text(word.text)).font(.custom(QuranFont.name, size: 24)).foregroundStyle(marked ? tokens.accent : tokens.textPrimary)
          .padding(.horizontal, 10.5).padding(.vertical, 7)
          .background(marked ? tokens.accentSoft : tokens.fill, in: .rect(cornerRadius: 14))
      }
    }
    .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
  }
}

/// Ayette kelimeye dokunma sorusu (tapInVerse). Cevaplanınca hedef kelimeler tecvid renginde, seçilen kelime çerçeveli görünür.
struct LearnTapInVerseCard: View {
  @Environment(\.tokens) private var tokens
  let step: LearnTapInVerseStep
  let session: LearnLessonSession

  var body: some View {
    let picked = session.selected
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 10.5) {
        Text(learnDirectional(step.prompt)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Text(t("learn.tj.tapHint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.surface, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.line, lineWidth: 1))
      FlowLayout(spacing: 9) {
        ForEach(Array(step.verse.words.enumerated()), id: \.offset) { i, word in wordButton(i, word, picked: picked) }
      }
      .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  private func wordButton(_ i: Int, _ word: LearnVerseWord, picked: Int?) -> some View {
    let answered = picked != nil
    let isTarget = step.targets.contains(i), isPicked = picked == i
    let border: Color = !answered ? tokens.line : isTarget ? tokens.accent : isPicked ? tokens.danger : tokens.line
    let segments = LearnVerseWords.segments(of: word, keep: answered && isTarget ? step.verse.highlight : [])
    return Button {
      guard !answered else { return }
      Haptics.notify(session.answer(i) ? .success : .error)
    } label: {
      QuranArabicText.styled(text: "", segments: segments, color: tokens.textPrimary, accent: tokens.accent, size: 26)
        .padding(.horizontal, 12.25).padding(.vertical, 8.75).frame(minHeight: 44)
        .background(answered && isTarget ? tokens.accentSoft : tokens.surface, in: .rect(cornerRadius: 17.5))
        .overlay(RoundedRectangle(cornerRadius: 17.5).stroke(border, lineWidth: answered && (isTarget || isPicked) ? 1.5 : 1))
    }
    .buttonStyle(PressableStyle())
    .disabled(answered && !isPicked && !isTarget)
  }
}

/// Kaydet ve karşılaştır adımı: Arapça metin, "Dinle" (kâri), "Kaydet" (dokun-başlat / dokun-durdur, en fazla 15 sn), "Kendini dinle".
/// Değerlendirme yok; "Devam" ile geçilir. Kayıt geçici dosyadadır, adımdan çıkınca silinir.
struct LearnListenRepeatCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var phase
  let step: LearnListenRepeatStep
  @State private var recorder = LearnRecorder()
  @State private var check: ReciteCheck?
  @Bindable private var modelStore = ReciteModelStore.shared

  private struct ReciteCheck: Identifiable {
    let id = UUID()
    var target: TopicRef
    var samples: [Float]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 14) {
        Text(learnDirectional(step.prompt)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        if let verse = step.verse {
          LearnVerseView(verse: verse)
        } else {
          LearnArabic(text: step.arabic, size: 30, color: tokens.textPrimary)
          if let audio = step.audio { LearnListenButton(audio: audio).frame(maxWidth: .infinity, alignment: .center) }
        }
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.surface, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.line, lineWidth: 1))
      recordCard
    }
    .onAppear { recorder.refreshPermission() }
    .onChange(of: phase) { _, next in if next == .active { recorder.refreshPermission() } }
    .onDisappear { recorder.discard() }
    .sheet(item: $check) { item in
      ReciteCheckSheet(target: item.target, samples: item.samples).environment(\.tokens, tokens).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
  }

  private var recordCard: some View {
    VStack(spacing: 10.5) {
      if recorder.permission == .denied {
        Button {
          Haptics.impact(.light)
          if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
          HStack(spacing: 7) {
            Ionicon("mic-off-outline", size: 18, color: tokens.accent)
            Text(t("learn.rec.denied")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.accent).multilineTextAlignment(.leading)
          }.frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(PressableStyle())
      } else {
        Button {
          Haptics.impact(.medium)
          if recorder.phase == .recording { recorder.stopRecording() } else { Task { await recorder.start() } }
        } label: {
          HStack(spacing: 7) {
            Ionicon(recorder.phase == .recording ? "stop-circle" : "mic", size: 20, color: recorder.phase == .recording ? tokens.onAccent : tokens.accent)
            Text(t(recorder.phase == .recording ? "learn.rec.stop" : recorder.phase == .idle ? "learn.rec.record" : "learn.rec.again"))
              .font(.system(size: 15, weight: .semibold)).foregroundStyle(recorder.phase == .recording ? tokens.onAccent : tokens.accent)
          }
          .frame(maxWidth: .infinity, minHeight: 46)
          .background(recorder.phase == .recording ? tokens.accent : tokens.accentSoft, in: .capsule)
        }.buttonStyle(PressableStyle())
        if recorder.phase == .recorded || recorder.phase == .playing {
          Button {
            Haptics.impact(.light)
            if recorder.phase == .playing { recorder.stopPlayback() } else { recorder.play() }
          } label: {
            HStack(spacing: 7) {
              Ionicon(recorder.phase == .playing ? "stop-circle-outline" : "play-circle-outline", size: 20, color: tokens.accent)
              Text(t(recorder.phase == .playing ? "learn.rec.stop" : "learn.rec.playback")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .overlay(Capsule().stroke(tokens.accent, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
        if recorder.phase == .recorded, let verse = step.verse, modelStore.isReady, AppControlStore.shared.reciteOn {
          Button {
            Haptics.impact(.light)
            if let samples = recorder.recordedSamples(), !samples.isEmpty { check = ReciteCheck(target: verse.ref, samples: samples) } else { Toast.info(t("learn.recite.noSpeech")) }
          } label: {
            HStack(spacing: 7) {
              Ionicon("checkmark-done-outline", size: 20, color: tokens.accent)
              Text(t("learn.recite.check")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .overlay(Capsule().stroke(tokens.accent, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
        if recorder.failed { Text(t("learn.rec.failed")).font(.system(size: 13)).foregroundStyle(tokens.danger) }
      }
      Text(t("learn.rec.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
    }
    .padding(14).frame(maxWidth: .infinity)
    .background(tokens.surface, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }
}

// MARK: - Elif-Ba harf tanıtımı

/// Harfin dört yazılışı: tek, başta, ortada, sonda (sağdan sola dizilir).
struct LearnFormsRow: View {
  @Environment(\.tokens) private var tokens
  let forms: [String]

  var body: some View {
    HStack(spacing: 7) {
      ForEach(Array(["isolated", "initial", "medial", "final"].enumerated()), id: \.offset) { i, name in
        VStack(spacing: 5) {
          Text(forms.indices.contains(i) ? forms[i] : "").font(.system(size: 32)).foregroundStyle(tokens.textPrimary).frame(height: 50)
          Text(t("elifba.form.\(name)")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(tokens.fill, in: .rect(cornerRadius: 17.5))
      }
    }
    .environment(\.layoutDirection, .rightToLeft)
  }
}

/// Sesin çıktığı yer: boğazdan dudaklara şerit, harfin yeri altın noktayla, altında kısa not.
struct LearnMakhrajView: View {
  @Environment(\.tokens) private var tokens
  let makhraj: LearnMakhraj

  private static let zones: [(key: String, from: Double, to: Double)] = [("throat", 0, 0.35), ("tongue", 0.35, 0.91), ("lips", 0.91, 1)]
  private var isCavity: Bool { makhraj.group == "cavity" }
  private var zone: String { Self.zones.first { makhraj.point >= $0.from && makhraj.point < $0.to }?.key ?? "lips" }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(learnDirectional(t("elifba.makhraj.title"))).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
      GeometryReader { geo in
        let w = geo.size.width
        ZStack(alignment: .leading) {
          Capsule().fill(tokens.fill).frame(height: 14)
          if isCavity {
            Capsule().fill(tokens.accentSoft).overlay(Capsule().stroke(tokens.accent, lineWidth: 1.5)).frame(height: 14)
          } else if let z = Self.zones.first(where: { $0.key == zone }) {
            Capsule().fill(tokens.accentSoft).overlay(Capsule().stroke(tokens.accent, lineWidth: 1.5))
              .frame(width: w * (z.to - z.from), height: 14).offset(x: w * z.from)
            Circle().fill(tokens.gold).frame(width: 18, height: 18).overlay(Circle().stroke(tokens.surface, lineWidth: 3))
              .offset(x: w * makhraj.point - 9)
          }
        }.frame(height: 18)
      }
      .frame(height: 18)
      .environment(\.layoutDirection, .leftToRight)
      HStack {
        ForEach(Self.zones, id: \.key) { z in
          Text(t("elifba.makhraj.zone.\(z.key)")).font(.system(size: 12, weight: z.key == zone && !isCavity ? .semibold : .regular))
            .foregroundStyle(z.key == zone || isCavity ? tokens.accent : tokens.textSecondary)
            .frame(maxWidth: .infinity, alignment: z.key == "throat" ? .leading : z.key == "lips" ? .trailing : .center)
        }
      }
      .environment(\.layoutDirection, .leftToRight)
      Text(learnDirectional(t("elifba.makhraj.\(makhraj.group)"))).font(.system(size: 14)).foregroundStyle(tokens.textPrimary).fixedSize(horizontal: false, vertical: true)
    }
    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.fill, in: .rect(cornerRadius: 21))
  }
}

/// Harfin geçtiği örnek Kur'an kelimesi: Arapça, okunuş, ayet yeri ve kelime sesi.
struct LearnExampleRow: View {
  @Environment(\.tokens) private var tokens
  let example: LearnExampleWord

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(learnDirectional(t("elifba.example.title"))).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          if let reading = example.reading, !reading.isEmpty { Text(learnDirectional(reading)).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary) }
          if let ref = example.ref { Text(learnDirectional(t("elifba.example.ref", ["ref": ref]))).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).tabularNumbers() }
        }.frame(maxWidth: .infinity, alignment: .leading)
        LearnArabic(text: example.arabic, size: 34, color: tokens.textPrimary, center: false).fixedSize()
      }
      if let audio = example.audio { LearnListenButton(audio: audio).frame(maxWidth: .infinity, alignment: .center) }
    }
    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.fill, in: .rect(cornerRadius: 21))
  }
}
