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
  /// Bu dersle biten aşama: sonuç ekranından sonra kutlanır.
  @State private var doneStage: LearnPlanStage?
  @State private var showStageDone = false
  @State private var names: [Int: String] = [:]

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
        GeometryReader { geo in
          ScrollView {
            stepCard(step).padding(16).frame(minHeight: geo.size.height, alignment: .top)
          }.scrollIndicators(.hidden)
        }
        footer
      } else {
        Spacer()
      }
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .learnActiveTime()
    .overlay {
      if showStageDone, let doneStage {
        LearnStageDoneView(done: doneStage, next: LearnPlanState.live().current) {
          onContinue?(session.result)
          if LearnNavigation.shared.path.isEmpty { dismiss() } else { LearnNavigation.shared.path = [] }
        }
      }
    }
    .task { names = await LearnSurahNames.load() }
    .onAppear {
      if lesson.recordsProgress { LearnProgressStore.shared.start(lesson.section, lesson.id) }
      #if DEBUG
      // -SalahDebugLearnStep N [-SalahDebugLearnWrong 1]: ilk N adımı otomatik geçer (ekran görüntüsü için).
      let skip = UserDefaults.standard.integer(forKey: "SalahDebugLearnStep")
      for _ in 0..<skip {
        switch session.current {
        case .choice(let c)?: session.answer(c.correct)
        case .tapInVerse(let t)?: session.answer(t.targets.min() ?? 0)
        default: session.completeStep()
        }
        session.advance()
      }
      // -SalahDebugLearnAnswer 1: durulan soruyu da doğru cevaplar (ipucu görünümü).
      if UserDefaults.standard.bool(forKey: "SalahDebugLearnAnswer"), case .choice(let c)? = session.current { session.answer(c.correct) }
      #endif
    }
    .onDisappear { stopAudio() }
    .onChange(of: session.isFinished) { _, finished in
      guard finished, !recorded else { return }
      recorded = true
      let result = session.result
      if lesson.recordsProgress { record(result) }
      Haptics.notify(.success)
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
      LearnProgressBar(session: session)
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
    case .info(let info) where info.arabicSize > 30 && info.title.isEmpty: wordCard(info.arabic ?? "", info).id(info.id)
    case .info(let info): infoCard(info)
    case .choice(let choice) where choice.grid: readingChoice(choice).id("\(choice.id)#\(session.index)")
    case .choice(let choice): choiceCard(choice).id("\(choice.id)#\(session.index)")
    case .tapInVerse(let tap): LearnTapInVerseCard(step: tap, session: session).id(tap.id + "#\(session.index)")
    case .listenRepeat(let repeatStep): LearnListenRepeatCard(step: repeatStep).id(repeatStep.id)
    case .tileBoard(let board): LearnTileBoardCard(step: board, section: lesson.section, lessonTitle: lesson.title).id(board.id)
    case .recite: EmptyView()
    case .verseWords(let verse): LearnVerseWordsCard(step: verse).id(verse.id)
    case .spell(let spell): LearnSpellCard(step: spell, onDone: { session.completeStep() }).id("\(spell.id)#\(session.index)")
    case .match(let match): LearnMatchCard(step: match, onDone: { session.completeStep() }).id("\(match.id)#\(session.index)")
    case .order(let order): LearnOrderCard(step: order, onDone: { session.completeStep() }).id("\(order.id)#\(session.index)")
    }
  }

  /// Sık kelime: kart yok, kelime mihrapta ortada, dinle altında.
  private func wordCard(_ arabic: String, _ info: LearnInfoStep) -> some View {
    VStack(spacing: 24) {
      Spacer(minLength: 0)
      LearnMihrabWord(arabic: arabic, reading: info.reading)
      if let audio = info.audio { LearnListenButton(audio: audio) }
      Spacer(minLength: 0)
    }.frame(maxWidth: .infinity)
  }

  private func infoCard(_ info: LearnInfoStep) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      infoTitle(info)
      if let arabic = info.arabic, !arabic.isEmpty { LearnArabic(text: arabic, size: info.arabicSize, color: tokens.textPrimary) }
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
      Text(learnDirectional(info.title)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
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

  /// Okuma sorusu: başlık üstte, kelime mihrapta (ya da büyük dinle düğmesi) ortada, dört seçenek altta.
  private func readingChoice(_ step: LearnChoiceStep) -> some View {
    VStack(spacing: 18) {
      LearnStepHeading(title: step.prompt)
      Spacer(minLength: 0)
      if let arabic = step.arabic, !arabic.isEmpty { LearnMihrabWord(arabic: arabic) }
      if let audio = step.audio { LearnRoundListen(audio: audio) }
      if step.revealAudio != nil || step.tip != nil {
        // Yer baştan ayrılır: cevaptan sonra seçenekler kaymaz.
        VStack(spacing: 7) {
          if let audio = step.revealAudio { LearnListenButton(audio: audio) }
          if let tip = step.tip {
            Text(learnDirectional(tip)).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.learn.accent).multilineTextAlignment(.center)
          }
        }
        .frame(maxWidth: .infinity).opacity(session.selected == nil ? 0 : 1)
        .allowsHitTesting(session.selected != nil).accessibilityHidden(session.selected == nil)
      }
      Spacer(minLength: 0)
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10.5), GridItem(.flexible())], spacing: 10.5) {
        ForEach(Array(step.options.enumerated()), id: \.offset) { i, option in optionButton(step, i, option) }
      }
    }
    .task(id: step.id) {
      guard step.autoplay, let audio = step.audio else { return }
      try? await Task.sleep(for: .milliseconds(350))
      if !Task.isCancelled { LearnAudioPlayer.shared.play(audio) }
    }
  }

  private func optionButton(_ step: LearnChoiceStep, _ i: Int, _ option: LearnChoiceOption) -> some View {
    let answered = session.selected != nil
    let isCorrect = i == step.correct, isPicked = session.selected == i
    let border: Color = !answered ? (step.grid ? tokens.learn.quranLine : tokens.learn.line) : isCorrect ? tokens.learn.accent : isPicked ? tokens.danger : tokens.learn.line
    return Button {
      guard !answered else { return }
      let right = session.answer(i)
      Haptics.notify(right ? .success : .error)
      if !right { LearnSounds.play(.error) }
      if lesson.recordsProgress, let id = step.reviewCardID { LearnReviewStore.shared.rateIfDue(id, right ? .remembered : .forgot) }
      if let audio = step.revealAudio { LearnAudioPlayer.shared.play(audio) }
    } label: {
      HStack(spacing: 10.5) {
        VStack(spacing: 3.5) {
          if let arabic = option.arabic { LearnArabic(text: arabic, size: step.grid ? 30 : 24, color: tokens.textPrimary) }
          if option.latin, let text = option.text {
            LearnReadingText(text: text, size: 17, color: tokens.textPrimary)
          } else if let text = option.text {
            Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: option.arabic == nil ? .leading : .center)
          }
        }.frame(maxWidth: .infinity)
        if answered, isCorrect || isPicked {
          Ionicon(isCorrect ? "checkmark-circle" : "close-circle", size: 22, color: isCorrect ? tokens.learn.accent : tokens.danger)
        }
      }
      .padding(.horizontal, step.grid ? 10.5 : 17.5).padding(.vertical, 14).frame(maxWidth: .infinity, minHeight: step.grid ? 76 : 56)
      .background(answered && isCorrect ? tokens.learn.accentSoft : tokens.learn.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(border, lineWidth: answered && (isCorrect || isPicked) ? 1.5 : 1))
    }
    .buttonStyle(PressableStyle())
    .disabled(answered && !isPicked && !isCorrect)
  }

  // MARK: - Sonuç

  private func record(_ result: LearnLessonResult) {
    let before = LearnPlanState.live().finishedIDs
    LearnProgressStore.shared.complete(lesson.section, lesson.id, result: result)
    LearnReviewStore.shared.add(lesson.reviewCardIDs)
    let after = LearnPlanState.live()
    let celebrated = LearnUnitCelebration.celebrated()
    let fresh = after.finishedIDs.subtracting(before).filter { !celebrated.contains(LearnUnitCelebration.stagePrefix + $0) }
    fresh.forEach { LearnUnitCelebration.mark(LearnUnitCelebration.stagePrefix + $0) }
    doneStage = after.plan.stages.last { fresh.contains($0.id) }
  }

  private var resultView: some View {
    LearnLessonResultView(
      result: session.result,
      title: lesson.title,
      nextTitle: lesson.recordsProgress ? LearnPlanState.live(surahName: LearnSurahNames.lookup(names)).nextLesson?.title : nil,
      onRetry: {
        recorded = false
        session = LearnLessonSession(lesson: lesson)
      },
      onContinue: {
        guard doneStage == nil else { showStageDone = true; return }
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
