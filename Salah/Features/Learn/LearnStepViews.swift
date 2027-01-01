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
      text: "", segments: LearnVerseWords.joined(verse.words, keep: verse.highlight), color: tokens.textPrimary, accent: tokens.learn.accent, size: size
    )
    .lineSpacing(size * 0.7).multilineTextAlignment(.center).frame(maxWidth: .infinity, alignment: .center)
    .environment(\.layoutDirection, .rightToLeft)
  }

  private var chips: some View {
    FlowLayout(spacing: 7) {
      ForEach(Array(verse.words.enumerated()), id: \.offset) { i, word in
        let marked = verse.marked.contains(i)
        Text(QuranFont.text(word.text)).font(.custom(QuranFont.name, size: 24)).foregroundStyle(marked ? tokens.learn.accent : tokens.textPrimary)
          .padding(.horizontal, 10.5).padding(.vertical, 7)
          .background(marked ? tokens.learn.accentSoft : tokens.learn.fill, in: .rect(cornerRadius: 14))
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
      .background(tokens.learn.card, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
      FlowLayout(spacing: 9) {
        ForEach(Array(step.verse.words.enumerated()), id: \.offset) { i, word in wordButton(i, word, picked: picked) }
      }
      .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
    }
  }

  private func wordButton(_ i: Int, _ word: LearnVerseWord, picked: Int?) -> some View {
    let answered = picked != nil
    let isTarget = step.targets.contains(i), isPicked = picked == i
    let border: Color = !answered ? tokens.learn.line : isTarget ? tokens.learn.accent : isPicked ? tokens.danger : tokens.learn.line
    let segments = LearnVerseWords.segments(of: word, keep: answered && isTarget ? step.verse.highlight : [])
    return Button {
      guard !answered else { return }
      Haptics.notify(session.answer(i) ? .success : .error)
    } label: {
      QuranArabicText.styled(text: "", segments: segments, color: tokens.textPrimary, accent: tokens.learn.accent, size: 26)
        .padding(.horizontal, 12.25).padding(.vertical, 8.75).frame(minHeight: 44)
        .background(answered && isTarget ? tokens.learn.accentSoft : tokens.learn.card, in: .rect(cornerRadius: 17.5))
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
  @State private var sequence = LearnWordSequence()
  @State private var check: ReciteCheck?
  @Bindable private var modelStore = ReciteModelStore.shared

  private struct ReciteCheck: Identifiable {
    let id = UUID()
    var target: TopicRef
    var samples: [Float]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let verse = step.verse, step.isReading {
        // Okuma dersi: ayet ortada ve büyük, kayıt altta.
        LearnStepHeading(title: step.prompt)
        Spacer(minLength: 0)
        LearnVerseView(verse: verse, size: 36)
        if !step.wordAudios.isEmpty { LearnSequenceButton(sequence: sequence, audios: step.wordAudios).frame(maxWidth: .infinity) }
        Spacer(minLength: 0)
      } else { VStack(alignment: .leading, spacing: 14) {
        Text(learnDirectional(step.prompt)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        if let verse = step.verse {
          LearnVerseView(verse: verse)
        } else {
          if !step.arabic.isEmpty { LearnArabic(text: step.arabic, size: 30, color: tokens.textPrimary) }
          if let audio = step.audio { LearnListenButton(audio: audio).frame(maxWidth: .infinity, alignment: .center) }
        }
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.learn.card, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1)) }
      recordCard
    }
    .onAppear { recorder.refreshPermission() }
    .onChange(of: phase) { _, next in
      if next == .active { recorder.refreshPermission() }
      if next == .background { recorder.stopRecording(); recorder.stopPlayback() }
    }
    .onDisappear {
      sequence.stop()
      recorder.discard()
    }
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
            Ionicon("mic-off-outline", size: 18, color: tokens.learn.accent)
            Text(t("learn.rec.denied")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent).multilineTextAlignment(.leading)
          }.frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(PressableStyle())
      } else {
        Button {
          Haptics.impact(.medium)
          sequence.stop()
          if recorder.phase == .recording { recorder.stopRecording() } else { Task { await recorder.start() } }
        } label: {
          HStack(spacing: 7) {
            Ionicon(recorder.phase == .recording ? "stop-circle" : "mic", size: 20, color: recorder.phase == .recording ? tokens.learn.onAccent : tokens.learn.accent)
            Text(t(recorder.phase == .recording ? "learn.rec.stop" : recorder.phase == .idle ? "learn.rec.record" : "learn.rec.again"))
              .font(.system(size: 15, weight: .semibold)).foregroundStyle(recorder.phase == .recording ? tokens.learn.onAccent : tokens.learn.accent)
          }
          .frame(maxWidth: .infinity, minHeight: 46)
          .background(recorder.phase == .recording ? tokens.learn.accent : tokens.learn.accentSoft, in: .capsule)
        }.buttonStyle(PressableStyle())
        if recorder.phase == .recorded || recorder.phase == .playing {
          Button {
            Haptics.impact(.light)
            if recorder.phase == .playing { recorder.stopPlayback() } else { recorder.play() }
          } label: {
            HStack(spacing: 7) {
              Ionicon(recorder.phase == .playing ? "stop-circle-outline" : "play-circle-outline", size: 20, color: tokens.learn.accent)
              Text(t(recorder.phase == .playing ? "learn.rec.stop" : "learn.rec.playback")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .overlay(Capsule().stroke(tokens.learn.accent, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
        if recorder.phase == .recorded, step.canCheck, let verse = step.verse, modelStore.isReady, AppControlStore.shared.reciteOn {
          Button {
            Haptics.impact(.light)
            if let samples = recorder.recordedSamples(), !samples.isEmpty { check = ReciteCheck(target: verse.ref, samples: samples) } else { Toast.info(t("learn.recite.noSpeech")) }
          } label: {
            HStack(spacing: 7) {
              Ionicon("checkmark-done-outline", size: 20, color: tokens.learn.accent)
              Text(t("learn.recite.check")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .overlay(Capsule().stroke(tokens.learn.accent, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
        if recorder.failed { Text(t("learn.rec.failed")).font(.system(size: 13)).foregroundStyle(tokens.danger) }
      }
      Text(t("learn.rec.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
    }
    .padding(14).frame(maxWidth: .infinity)
    .background(tokens.learn.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
  }
}
