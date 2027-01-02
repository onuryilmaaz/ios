import SwiftUI

/// Öğren ana ekranının hero kartı: geçerli aşama, sıradaki ders. Namaz sureleri aşamasında çalışılan surenin metni.
struct LearnStageHero: View {
  @Environment(\.tokens) private var tokens
  let state: LearnPlanState
  /// Dinletme açık (plan bitince düğme oraya gider).
  var reciteOn = true
  let action: () -> Void
  @State private var verse: [Word] = []

  private struct Word: Equatable {
    var text: String
    var state: LearnPlan.HeroWord
  }

  var body: some View {
    let look = tokens.learn
    VStack(spacing: 12) {
      if let stage = state.current {
        VStack(spacing: 4) {
          Text(t("learn.plan.stageN", ["n": stage.number])).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.goldLight)
          Text(t(stage.titleKey)).font(.system(size: 24, weight: .bold)).foregroundStyle(look.heroInk).multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
        }
        if stage.id == "surahs", !verse.isEmpty {
          verseText(look)
        } else {
          LearnStageGlyph(glyph: stage.glyph, size: 46, color: look.goldLight).padding(.vertical, 6)
        }
        if let next = state.nextLesson {
          VStack(spacing: 2) {
            Text(t("learn.plan.next")).font(.system(size: 13)).foregroundStyle(look.heroInk.opacity(0.7))
            Text(learnDirectional(LearnPlan.lessonTitle(next, in: state.nextUnit))).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.heroInk).multilineTextAlignment(.center)
          }
          .accessibilityElement(children: .combine)
          button(t(stage.lessons.contains { state.passed.contains($0.id) } ? "learn.continue" : "learn.read.start"), look)
        }
      } else {
        LearnStar().fill(look.goldLight).frame(width: 40, height: 40).accessibilityHidden(true)
        Text(t("learn.plan.allDoneTitle")).font(.system(size: 22, weight: .bold)).foregroundStyle(look.heroInk).multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
        Text(t("learn.plan.allDoneBody")).font(.system(size: 15)).foregroundStyle(look.heroInk.opacity(0.85)).multilineTextAlignment(.center)
        if reciteOn { button(t("learn.plan.readNow"), look) }
      }
    }
    .padding(20).frame(maxWidth: .infinity)
    .background(look.hero, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.goldLight, lineWidth: 1))
    .task(id: state.nextLesson?.id) { verse = await load() }
  }

  private func button(_ title: String, _ look: LearnLook) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(look.hero).multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 48).background(look.goldLight, in: .capsule)
    }.buttonStyle(PressableStyle(pressedOpacity: 0.8))
  }

  private func verseText(_ look: LearnLook) -> some View {
    var text = AttributedString()
    for (i, word) in verse.enumerated() {
      var part = AttributedString((i > 0 ? " " : "") + QuranFont.text(word.text))
      part.foregroundColor =
        switch word.state {
        case .read: look.heroInk
        case .next: look.goldLight
        case .rest: look.heroInk.opacity(0.35)
        }
      text += part
    }
    return Text(text).font(.custom(QuranFont.name, size: 23)).lineSpacing(7).lineLimit(5).multilineTextAlignment(.center)
      .frame(maxWidth: .infinity).environment(\.layoutDirection, .rightToLeft)
  }

  /// Sıradaki namaz dersinin suresi, kelime kelime; metin yoksa boş (aşama işareti görünür).
  private func load() async -> [Word] {
    guard state.current?.id == "surahs", let next = state.nextLesson, next.section == .words,
      let lesson = LearnWordsPlan.lessons.first(where: { $0.id == next.lessonID }), case .prayer(let group, _, _) = lesson.kind,
      let words = LearnCatalog.words?.prayer.first(where: { $0.id == group })?.words
    else { return [] }
    let passed = LearnWordsPlan.passedLemmas { state.passed.contains(LearnProgressStore.lessonKey(.words, $0)) ? .passed : .notStarted }
    let states = LearnPlan.heroStates(lemmas: words.map(\.lemma), passed: passed, next: Set(lesson.words.map(\.lemma)))
    var out: [Word] = []
    for i in LearnPlan.heroWindow(states) {
      let word = words[i]
      guard let info = await LearnWordSource.info(LearnWordKey(s: word.s, a: word.a, w: word.w)), !info.arabic.isEmpty else { return [] }
      out.append(Word(text: info.arabic, state: states[i]))
    }
    return out
  }
}
