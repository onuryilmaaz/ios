import SwiftUI

/// Başlangıç akışı (ilk açılışta bir kez; menüden yeniden açılabilir): seviye sorusu, kısa kontrol, "Plan hazır",
/// günlük hedef ve hatırlatma. Ayarlar ve plan başlangıcı yalnız sonda yazılır.
struct LearnOnboardingView: View {
  private enum Step: Equatable { case level, tajweed, checkIntro, question(Int), weak, ready, goal, reminder }

  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var history: [Step] = [.level]
  @State private var level: LearnLevel? = LearnProgressStore.shared.settings.level
  @State private var tajweed: LearnLevel?
  @State private var answers: [Bool] = []
  @State private var start = "letters"
  /// Kontrol yapıldıysa doğru sayısı.
  @State private var score: Int?
  @State private var goal = LearnProgressStore.shared.settings.goalMinutes
  @State private var reminderOn = NotificationStore.shared.preferences.learn.enabled
  @State private var time = LearnReminderTime.date(NotificationStore.shared.preferences.learn)
  @State private var debugDone = false

  private let data = LearnPlanData.bundled
  private var placement: LearnPlanData.Placement { data.placement }
  private var step: Step { history.last ?? .level }
  private var look: LearnLook { tokens.learn }
  private var language: String { Localizer.shared.language.rawValue }
  private var target: String { LearnPlan.startStage(level: level ?? LearnLevel.none, tajweed: tajweed, placement: placement) }
  private var kind: LearnCheckKind? { LearnPlan.checkKind(target, placement: placement) }

  var body: some View {
    let plan = LearnPlanState.live().plan
    return VStack(spacing: 0) {
      header
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          switch step {
          case .level: levelStep
          case .tajweed: tajweedStep
          case .checkIntro: introStep
          case .question(let i): questionStep(i).id(i)
          case .weak: weakStep(plan)
          case .ready: readyStep(plan)
          case .goal: goalStep
          case .reminder: reminderStep
          }
        }.padding(16).padding(.top, 7)
      }.scrollIndicators(.hidden)
      footer(plan).padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 7)
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .onAppear(perform: applyDebug)
  }

  // MARK: - Üst çubuk

  private var inCheck: Bool {
    switch step {
    case .checkIntro, .question: true
    default: false
    }
  }

  /// İlerleme: sorular ve kontrol, plan, hedef, hatırlatma; kontrol sorularında beş soru.
  private var progress: (done: Int, total: Int) {
    switch step {
    case .level, .tajweed, .checkIntro, .weak: (1, 4)
    case .question(let i): (i + 1, 5)
    case .ready: (2, 4)
    case .goal: (3, 4)
    case .reminder: (4, 4)
    }
  }

  private var header: some View {
    let progress = progress
    return HStack(spacing: 10) {
      Button {
        Haptics.impact(.light)
        back()
      } label: {
        Ionicon(dirIcon("chevron-back"), size: 20, color: tokens.ink).frame(width: 35, height: 35)
          .background(look.card, in: .circle).overlay(Circle().stroke(look.line, lineWidth: 1))
          .frame(width: 44, height: 44)
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.back"))
      HStack(spacing: 5.25) {
        ForEach(0..<progress.total, id: \.self) { i in
          Capsule().fill(i < progress.done ? look.accent : look.fill).frame(height: 5)
        }
      }
      .frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore).accessibilityLabel(t("learn.onbStep", ["step": progress.done, "total": progress.total]))
      if inCheck {
        Button {
          Haptics.impact(.light)
          finishCheck(target, score: nil)
        } label: {
          Text(t("learn.plan.checkSkip")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.accent)
            .multilineTextAlignment(.trailing).frame(minWidth: 44, minHeight: 44)
        }.buttonStyle(PressableStyle())
      } else {
        Color.clear.frame(width: 44, height: 44)
      }
    }.padding(.horizontal, 12).frame(minHeight: 56)
  }

  // MARK: - Adımlar

  private func heading(_ title: String, _ sub: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary).accessibilityAddTraits(.isHeader)
      if let sub { Text(sub).font(.system(size: 15)).foregroundStyle(tokens.textSecondary) }
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 4)
  }

  private var levelStep: some View {
    VStack(alignment: .leading, spacing: 10.5) {
      heading(t("learn.onbLevelTitle"), t("learn.plan.levelSub"))
      ForEach(LearnLevel.allCases, id: \.self) { option in
        LearnChoiceRow(title: t("learn.onbLevel.\(option.rawValue)"), chosen: level == option) { level = option }
      }
    }
  }

  private var tajweedStep: some View {
    VStack(alignment: .leading, spacing: 10.5) {
      heading(t("learn.plan.tajweedTitle"), t("learn.plan.tajweedSub"))
      ForEach(LearnLevel.allCases, id: \.self) { option in
        LearnChoiceRow(title: t("learn.plan.tajweed\(option.rawValue.capitalized)"), chosen: tajweed == option) { tajweed = option }
      }
    }
  }

  private var introStep: some View {
    VStack(spacing: 24) {
      switch kind {
      case .words:
        heading(t("learn.plan.checkTitle"), t("learn.plan.checkWords"))
        if let first = placement.words.first { LearnMihrabWord(arabic: first.ar) }
      case .rules:
        heading(t("learn.plan.checkTitle"), t("learn.plan.checkRules"))
        if let first = placement.rules.first { LearnMihrabWord(arabic: first.ar.joined(), parts: first.ar) }
      default:
        heading(t("learn.plan.checkTitle"), t("learn.plan.checkLetters"))
        if let first = placement.letters.first { LearnMihrabWord(arabic: first.ar) }
      }
    }
  }

  private struct Question {
    var prompt: String
    var arabic: String
    var parts: [String]?
    var options: [String]
    var answer: Int
  }

  private var questions: [Question] {
    switch kind {
    case .letters, .words:
      let list = kind == .letters ? placement.letters : placement.words
      let prompt = t(kind == .letters ? "learn.plan.qLetter" : "learn.plan.qWord")
      return list.map { q in Question(prompt: prompt, arabic: q.ar, options: q.options.map { $0.text(language: language) }, answer: q.answer) }
    case .rules:
      let tajweedData = LearnCatalog.tajweed
      return placement.rules.map { q in
        Question(
          prompt: t("learn.plan.qRule"), arabic: q.ar.joined(), parts: q.ar,
          options: q.options.map { id in tajweedData.map { LearnTajweedBuilder.ruleName(id, $0, language: language) } ?? id }, answer: q.answer)
      }
    case nil:
      return []
    }
  }

  @ViewBuilder private func questionStep(_ index: Int) -> some View {
    let list = questions
    if list.indices.contains(index) {
      let question = list[index]
      VStack(spacing: 14) {
        Text(verbatim: "\(index + 1) / \(list.count)").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.gold).tabularNumbers()
        Text(question.prompt).font(.system(size: 20, weight: .bold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
        LearnMihrabWord(arabic: question.arabic, parts: question.parts)
        VStack(spacing: 10.5) {
          ForEach(Array(question.options.enumerated()), id: \.offset) { i, option in
            LearnChoiceRow(title: option, chosen: false) { answer(index, correct: i == question.answer, count: list.count) }
          }
        }
        Button {
          Haptics.impact(.light)
          answer(index, correct: false, count: list.count)
        } label: {
          Text(t("learn.plan.notSure")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accent).frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(PressableStyle())
      }.frame(maxWidth: .infinity)
    }
  }

  @ViewBuilder private func weakStep(_ plan: LearnPlan) -> some View {
    heading(t("learn.plan.weakTitle"), t("learn.plan.weakBody", ["correct": score ?? 0]))
    let previous = LearnPlan.previous(of: target, order: plan.order)
    if let stage = plan.stage(previous) { LearnStageStep(stage: stage, mark: .current, sub: t(stage.subKey)) }
    if let stage = plan.stage(target) { LearnStageStep(stage: stage, mark: .later, sub: t("learn.plan.weakLater")) }
  }

  @ViewBuilder private func readyStep(_ plan: LearnPlan) -> some View {
    let number = plan.number(of: start) ?? 1
    let body = [score.map { t("learn.plan.readyScore", ["correct": $0]) }, t(number > 1 ? "learn.plan.readyKnown" : "learn.plan.readyNew")]
      .compactMap { $0 }.joined(separator: " ")
    heading(t("learn.plan.readyTitle", ["n": number]), body)
    ForEach(plan.stages) { stage in
      LearnStageStep(
        stage: stage, mark: stage.number < number ? .past : stage.number == number ? .current : .later,
        sub: stage.number < number ? t("learn.plan.youKnow") : t(stage.subKey))
    }
  }

  private var goalStep: some View {
    VStack(alignment: .leading, spacing: 14) {
      heading(t("learn.onbGoalTitle"), t("learn.onbGoalSub"))
      LearnGoalPicker(minutes: $goal)
    }
  }

  private var reminderStep: some View {
    VStack(alignment: .leading, spacing: 14) {
      heading(t("learn.onbReminderTitle"), t("learn.onbReminderSub"))
      VStack(spacing: 0) {
        HStack {
          Text(t("learn.reminderToggle")).font(.system(size: 16)).foregroundStyle(tokens.textPrimary)
          Spacer()
          Toggle("", isOn: $reminderOn).labelsHidden().toggleStyle(AppToggleStyle(tint: look.accent))
        }.padding(.horizontal, 14).padding(.vertical, 10.5)
        if reminderOn { RowDivider(leading: 0); LearnReminderTimeRow(time: $time) }
      }
      .background(look.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.line, lineWidth: 1))
    }
  }

  // MARK: - Alt düğmeler

  @ViewBuilder private func footer(_ plan: LearnPlan) -> some View {
    switch step {
    case .level:
      primary(t("learn.continue"), disabled: level == nil) {
        if level == .fluent { history.append(.tajweed) } else { afterAnswers() }
      }
    case .tajweed: primary(t("learn.continue"), disabled: tajweed == nil) { afterAnswers() }
    case .checkIntro:
      primary(t("learn.onbFinish")) {
        answers = []
        history.append(.question(0))
      }
    case .question: EmptyView()
    case .weak:
      let previous = LearnPlan.previous(of: target, order: plan.order)
      VStack(spacing: 7) {
        primary(t("learn.plan.startAt", ["n": plan.number(of: previous) ?? 1])) { finishCheck(previous, score: score) }
        LearnButton(title: t("learn.plan.stillAt", ["n": plan.number(of: target) ?? 1]), variant: .secondary) {
          Haptics.impact(.medium)
          finishCheck(target, score: score)
        }
      }
    case .ready: primary(t("learn.continue")) { history.append(.goal) }
    case .goal: primary(t("learn.continue")) { history.append(.reminder) }
    case .reminder: primary(t("learn.onbFinish")) { finish() }
    }
  }

  private func primary(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
    LearnButton(title: title, disabled: disabled) {
      Haptics.impact(.medium)
      action()
    }
  }

  // MARK: - Akış

  private func back() {
    guard history.count > 1 else { dismiss(); return }
    history.removeLast()
    switch step {
    case .question(let i): answers = Array(answers.prefix(i))
    case .checkIntro: answers = []
    default: break
    }
  }

  private func afterAnswers() {
    if kind == nil { finishCheck(target, score: nil) } else { history.append(.checkIntro) }
  }

  private func answer(_ index: Int, correct: Bool, count: Int) {
    guard step == .question(index) else { return }
    answers = Array(answers.prefix(index)) + [correct]
    guard index + 1 >= count else { history.append(.question(index + 1)); return }
    let right = answers.filter { $0 }.count
    if LearnPlan.passesCheck(correct: right, placement: placement) {
      finishCheck(target, score: right)
    } else {
      score = right
      history.append(.weak)
    }
  }

  private func finishCheck(_ stage: String, score: Int?) {
    start = stage
    self.score = score
    history.append(.ready)
  }

  private func finish() {
    guard let level else { return }
    LearnPlanStore.shared.setStart(start)
    LearnProgressStore.shared.finishOnboarding(level: level, goalMinutes: goal)
    LearnReminderTime.apply(LearnReminderTime.reminder(enabled: reminderOn, time: time))
    Haptics.notify(.success)
    dismiss()
  }

  /// -SalahDebugRoute learn-plan-ready|learn-check [-SalahDebugLearnPlan <aşama>]: ekranı doğrudan açar (yalnız Debug).
  private func applyDebug() {
    #if DEBUG
    guard !debugDone, let route = DebugLaunch.learn, route == "learn-plan-ready" || route == "learn-check" else { return }
    debugDone = true
    let stage = DebugLaunch.learnPlan ?? "surahs"
    if route == "learn-plan-ready" {
      level = LearnLevel.some
      finishCheck(stage, score: nil)
    } else {
      // Seçilen aşamayı veren cevaplar (ilk aşamanın kontrolü yoktur: sureler).
      (level, tajweed) =
        switch stage {
        case "vowels": (LearnLevel.some, nil)
        case "tajweed": (LearnLevel.fluent, LearnLevel.some)
        case "fluent": (LearnLevel.fluent, LearnLevel.fluent)
        default: (LearnLevel.fluent, LearnLevel.none)
        }
      history = [.level, .checkIntro, .question(0)]
    }
    #endif
  }
}

/// Kaynaklar ve lisanslar (`learn-attributions.json`): ad, lisans, not, bağlantı (tarayıcıda açılır).
struct LearnCreditsView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("learn.credits"))
      ScrollView {
        VStack(alignment: .leading, spacing: 10.5) {
          Text(t("learn.creditsIntro")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.bottom, 3.5)
          ForEach(LearnCatalog.attributions) { item in
            Button {
              guard let url = URL(string: item.link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
              Haptics.impact(.light)
              openURL(url)
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                  Text(item.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                  Ionicon("open-outline", size: 16, color: tokens.inkSubtle)
                }
                Text(t("learn.creditsLicense", ["license": item.license])).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.learn.accent)
                if let note = item.note, !note.isEmpty {
                  Text(note).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.leading)
                }
                Text(item.link).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle).lineLimit(1)
              }
              .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
              .background(tokens.learn.card, in: .rect(cornerRadius: 21))
              .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
            }.buttonStyle(PressableStyle())
          }
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
  }
}
