import SwiftUI

/// Genel ders ekranı: üstte ilerleme çubuğu ve kapat (onaylı), adım kartı, altta "Devam". Bitince sonuç ekranı.
/// Push ya da tam ekran sunumda çalışır; kapanış `dismiss` ile. Bölümler dersi `LearnSectionProvider.lesson(id:)` ile üretir.
struct LearnLessonView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let lesson: LearnLesson
  /// Sonuç ekranında "Devam" ile çıkarken (sonuçla) çağrılır.
  var onContinue: ((LearnLessonResult) -> Void)?
  @State private var session: LearnLessonSession
  @State private var recorded = false

  init(lesson: LearnLesson, onContinue: ((LearnLessonResult) -> Void)? = nil) {
    self.lesson = lesson
    self.onContinue = onContinue
    _session = State(initialValue: LearnLessonSession(lesson: lesson))
  }

  var body: some View {
    VStack(spacing: 0) {
      topBar
      if !session.isFinished { LearnAudioStrip(section: lesson.section) }
      if session.isFinished {
        resultView
      } else if let step = session.current {
        ScrollView {
          stepCard(step).padding(16)
        }.scrollIndicators(.hidden)
        footer
      } else {
        Spacer()
      }
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .learnActiveTime()
    .onAppear {
      if lesson.recordsProgress { LearnProgressStore.shared.start(lesson.section, lesson.id) }
      #if DEBUG
      // -SalahDebugLearnStep N [-SalahDebugLearnWrong 1]: ilk N adımı otomatik geçer (ekran görüntüsü için).
      let skip = UserDefaults.standard.integer(forKey: "SalahDebugLearnStep")
      for _ in 0..<skip {
        switch session.current {
        case .choice(let c)?: session.answer(c.correct)
        case .tapInVerse(let t)?: session.answer(t.targets.min() ?? 0)
        default: break
        }
        session.advance()
      }
      #endif
    }
    .onDisappear { stopAudio() }
    .onChange(of: session.isFinished) { _, finished in
      guard finished, !recorded else { return }
      recorded = true
      let result = session.result
      if lesson.recordsProgress {
        LearnProgressStore.shared.complete(lesson.section, lesson.id, result: result)
        if result.passed { LearnReviewStore.shared.add(lesson.reviewCardIDs) }
      }
      Haptics.notify(result.passed ? .success : .warning)
    }
  }

  // MARK: - Üst çubuk ve alt düğme

  private var topBar: some View {
    HStack(spacing: 14) {
      Button {
        Haptics.impact(.light)
        if session.isFinished { dismiss() } else {
          AppAlert.confirm(t("learn.closeTitle"), t("learn.closeBody"), confirmText: t("learn.closeConfirm"), destructive: true) { dismiss() }
        }
      } label: {
        Ionicon("close", size: 20, color: tokens.ink).frame(width: 35, height: 35)
          .background(tokens.learn.card, in: .circle).overlay(Circle().stroke(tokens.learn.line, lineWidth: 1))
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
      GeometryReader { geo in
        Capsule().fill(tokens.learn.fill).overlay(alignment: .leading) {
          Capsule().fill(tokens.learn.accent).frame(width: max(8, geo.size.width * session.progress))
        }
      }.frame(height: 8).animation(.easeInOut(duration: 0.25), value: session.progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("learn.stepOf", ["current": min(session.index + 1, session.queue.count), "total": session.queue.count]))
    }.padding(.horizontal, 16).frame(height: 56)
  }

  private var footer: some View {
    VStack(spacing: 7) {
      if let right = session.answeredRight {
        Text(t(right ? "learn.correct" : "learn.wrongShowRight"))
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(right ? tokens.learn.accent : tokens.danger)
      }
      if readOnlyEnd {
        markReadButton
      } else {
        LearnButton(title: t("learn.continue"), disabled: !session.canContinue) {
          Haptics.impact(.medium)
          stopAudio()
          session.advance()
        }
      }
    }.padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 7)
  }

  /// "Okundu": tam yuvarlak, altın zemin, koyu yazı, solunda küçük yıldız.
  private var markReadButton: some View {
    let look = tokens.learn
    return Button {
      Haptics.impact(.medium)
      stopAudio()
      session.advance()
    } label: {
      HStack(spacing: 8) {
        LearnStar().fill(look.hero).frame(width: 12, height: 12)
        Text(t("learn.diyanet.markRead")).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.hero)
      }
      .frame(maxWidth: .infinity, minHeight: 52).background(look.goldLight, in: .capsule)
      .opacity(session.canContinue ? 1 : 0.5)
    }.buttonStyle(PressableStyle(pressedOpacity: 0.8)).disabled(!session.canContinue)
  }

  /// Soru içermeyen (yalnız okunan) Diyanet alt dersinin son adımı: "Devam" yerine "Okundu".
  private var readOnlyEnd: Bool {
    guard case .tileBoard = session.current, session.total == 0 else { return false }
    return session.index == session.queue.count - 1
  }

  private func stopAudio() {
    LearnAudioPlayer.shared.stop()
    QuranAudioPlayer.shared.stop()
  }

  // MARK: - Adımlar

  @ViewBuilder
  private func stepCard(_ step: LearnStep) -> some View {
    switch step {
    case .info(let info): infoCard(info)
    case .choice(let choice): choiceCard(choice)
    case .tapInVerse(let tap): LearnTapInVerseCard(step: tap, session: session).id(tap.id + "#\(session.index)")
    case .listenRepeat(let repeatStep): LearnListenRepeatCard(step: repeatStep).id(repeatStep.id)
    case .tileBoard(let board): LearnTileBoardCard(step: board, section: lesson.section, lessonTitle: lesson.title).id(board.id)
    case .recite: EmptyView()
    }
  }

  private func infoCard(_ info: LearnInfoStep) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      if let arabic = info.arabic, !arabic.isEmpty, info.arabicSize > 30 {
        // Kelime kartı: büyük Arapça üstte, anlam altında.
        LearnArabic(text: arabic, size: info.arabicSize, color: tokens.textPrimary)
        infoTitle(info)
      } else {
        infoTitle(info)
        if let arabic = info.arabic, !arabic.isEmpty { LearnArabic(text: arabic, size: info.arabicSize, color: tokens.textPrimary) }
      }
      if let verse = info.verse { LearnVerseView(verse: verse) }
      if !info.text.isEmpty { Text(learnDirectional(info.text)).font(.system(size: 15)).lineSpacing(4).foregroundStyle(tokens.textPrimary) }
      if let audio = info.audio { LearnListenButton(audio: audio).frame(maxWidth: .infinity, alignment: .center) }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.learn.card, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
  }

  @ViewBuilder
  private func infoTitle(_ info: LearnInfoStep) -> some View {
    if !info.title.isEmpty {
      HStack(spacing: 7) {
        Text(learnDirectional(info.title)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        if let badge = info.badge {
          Text(badge).font(.system(size: 11, weight: .bold)).foregroundStyle(tokens.textSecondary)
            .padding(.horizontal, 7).padding(.vertical, 2.5).background(tokens.learn.fill, in: .capsule)
        }
      }
    }
  }

  private func choiceCard(_ step: LearnChoiceStep) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 14) {
        Text(learnDirectional(step.prompt)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        if let arabic = step.arabic, !arabic.isEmpty { LearnArabic(text: arabic, size: 30, color: tokens.textPrimary) }
        if let verse = step.verse { LearnVerseView(verse: verse) }
        if let audio = step.audio { LearnListenButton(audio: audio).frame(maxWidth: .infinity, alignment: .center) }
      }
      .task(id: step.id) {
        if step.autoplay, let audio = step.audio {
          try? await Task.sleep(for: .milliseconds(350))
          if !Task.isCancelled { LearnAudioPlayer.shared.play(audio) }
        }
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.learn.card, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
      VStack(spacing: 10.5) {
        ForEach(Array(step.options.enumerated()), id: \.offset) { i, option in optionButton(step, i, option) }
      }
    }
  }

  private func optionButton(_ step: LearnChoiceStep, _ i: Int, _ option: LearnChoiceOption) -> some View {
    let answered = session.selected != nil
    let isCorrect = i == step.correct, isPicked = session.selected == i
    let border: Color = !answered ? tokens.learn.line : isCorrect ? tokens.learn.accent : isPicked ? tokens.danger : tokens.learn.line
    return Button {
      guard !answered else { return }
      let right = session.answer(i)
      Haptics.notify(right ? .success : .error)
      if !right { LearnSounds.play(.error) }
    } label: {
      HStack(spacing: 10.5) {
        VStack(spacing: 3.5) {
          if let arabic = option.arabic { LearnArabic(text: arabic, size: 24, color: tokens.textPrimary) }
          if let text = option.text {
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: option.arabic == nil ? .leading : .center)
          }
        }.frame(maxWidth: .infinity)
        if answered, isCorrect || isPicked {
          Ionicon(isCorrect ? "checkmark-circle" : "close-circle", size: 22, color: isCorrect ? tokens.learn.accent : tokens.danger)
        }
      }
      .padding(.horizontal, 17.5).padding(.vertical, 14).frame(maxWidth: .infinity, minHeight: 56)
      .background(answered && isCorrect ? tokens.learn.accentSoft : tokens.learn.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(border, lineWidth: answered && (isCorrect || isPicked) ? 1.5 : 1))
    }
    .buttonStyle(PressableStyle())
    .disabled(answered && !isPicked && !isCorrect)
  }

  // MARK: - Sonuç

  private var resultView: some View {
    LearnLessonResultView(
      result: session.result,
      onRetry: {
        recorded = false
        session = LearnLessonSession(lesson: lesson)
      },
      onContinue: {
        onContinue?(session.result)
        dismiss()
      })
  }
}

#if DEBUG
/// Yalnız Debug: `learn-demo` örnek dersi (3 bilgi, 5 soru; learn-tajweed.json'dan). İlerlemeye yazılmaz.
struct LearnDemoView: View {
  @Environment(\.tokens) private var tokens
  @State private var lesson: LearnLesson?
  @State private var loaded = false

  var body: some View {
    Group {
      if let lesson {
        LearnLessonView(lesson: lesson)
      } else {
        VStack(spacing: 0) {
          StandardHeader(title: t("learn.title"))
          Spacer()
          if loaded { Text("learn-tajweed.json").font(.system(size: 13)).foregroundStyle(tokens.textSecondary) } else { AppSpinner(color: tokens.learn.accent) }
          Spacer()
        }.learnBackground(fullPattern: true).toolbar(.hidden, for: .navigationBar)
      }
    }
    .task {
      var verse: (arabic: String, source: String)?
      if let ref = LearnCatalog.tajweed?.lessons.first?.examples?.first, let text = await VerseTextCache.load(TopicRef(s: ref.s, a: ref.a)) {
        verse = (text.arabic, text.source)
      }
      lesson = LearnDemo.lesson(verse: verse)
      loaded = true
    }
  }
}
#endif
