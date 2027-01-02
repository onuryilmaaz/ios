import SwiftUI

/// Aşama ayrıntısı: alt yazı, üniteler, ilk aşamada kaynak metinler, altta "Buradan devam et".
struct LearnStageView: View {
  @Environment(\.tokens) private var tokens
  let stageID: String
  @State private var names: [Int: String] = [:]
  @State private var open: Set<String> = []
  @State private var opened = false
  @State private var lockedOpen = false

  var body: some View {
    let state = LearnPlanState.live(surahName: LearnSurahNames.lookup(names))
    return VStack(spacing: 0) {
      if let stage = state.plan.stage(stageID) {
        StandardHeader(title: t(stage.titleKey))
        content(stage, state)
        if state.current?.id != stage.id, !stage.isFinished(state.passed) {
          LearnButton(title: t("learn.plan.continueHere")) {
            Haptics.impact(.medium)
            LearnPlanStore.shared.setStart(stage.id)
            LearnNavigation.shared.path = []
          }
          .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
      } else {
        ModuleClosedView()
      }
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .sheet(isPresented: $lockedOpen) { LearnLockedSheet().environment(\.tokens, tokens) }
    .task { names = await LearnSurahNames.load() }
    .onAppear {
      guard !opened, let stage = state.plan.stage(stageID) else { return }
      opened = true
      let next = stage.units.first { unit in unit.lessons.contains { !state.passed.contains($0.id) } }
      if let next { open = [next.id] }
    }
  }

  private func content(_ stage: LearnPlanStage, _ state: LearnPlanState) -> some View {
    let look = tokens.learn
    let next = stage.lessons.first { !state.passed.contains($0.id) }
    return ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text(t("learn.plan.stageN", ["n": stage.number])).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.gold)
          Text(t(stage.subKey)).font(.system(size: 15)).foregroundStyle(look.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
        LearnStageUnitList(
          units: stage.units, passed: state.passed, nextLesson: next?.id,
          reciteOn: AppControlStore.shared.reciteOn, open: $open,
          onLesson: { LearnPlanOpen.lesson($0) { lockedOpen = true } })
        if stage.id == state.plan.order.first, !state.plan.about.isEmpty { about(state.plan.about, look) }
      }.padding(16)
    }.scrollIndicators(.hidden)
  }

  /// Kaynak metinler (sayılmaz).
  private func about(_ units: [LearnPlanUnit], _ look: LearnLook) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(t("learn.plan.about")).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink).accessibilityAddTraits(.isHeader)
      ForEach(units) { unit in
        ForEach(unit.lessons) { lesson in
          Button { LearnPlanOpen.lesson(lesson) { lockedOpen = true } } label: {
            HStack(spacing: 10) {
              Ionicon("document-text-outline", size: 17, color: look.gold)
              Text(learnDirectional(unit.title)).font(.system(size: 15)).foregroundStyle(look.ink)
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
              Ionicon(dirIcon("chevron-forward"), size: 14, color: look.lockInk)
            }
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(look.card, in: .rect(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.line, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
      }
    }.padding(.top, 6)
  }
}
