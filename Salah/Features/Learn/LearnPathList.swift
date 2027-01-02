import SwiftUI

/// Aşamanın üniteleri satır satır: dokununca dersler yerinde açılır. Sıra kilidi yoktur.
struct LearnStageUnitList: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let units: [LearnPlanUnit]
  let passed: Set<String>
  var nextLesson: String?
  /// Dinletme açık: `recite` satırları görünür.
  var reciteOn = true
  @Binding var open: Set<String>
  let onLesson: (LearnPlanLesson) -> Void

  var body: some View {
    let look = tokens.learn
    return VStack(spacing: 0) {
      ForEach(units) { unit in
        if unit.id != units.first?.id { divider }
        card(unit)
      }
    }
    .background(look.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.line, lineWidth: 1))
  }

  private func card(_ unit: LearnPlanUnit) -> some View {
    let isOpen = open.contains(unit.id)
    let isNext = unit.lessons.contains { $0.id == nextLesson }
    return VStack(spacing: 0) {
      header(unit, isOpen: isOpen, isNext: isNext)
      if isOpen {
        ForEach(unit.lessons) { lesson in
          divider
          lessonRow(lesson)
        }
        if reciteOn, let ref = unit.recite {
          divider
          reciteRow(ref)
        }
      }
    }
  }

  private var divider: some View {
    Rectangle().fill(tokens.learn.gold.opacity(0.25)).frame(height: 1).padding(.horizontal, 14)
  }

  private func header(_ unit: LearnPlanUnit, isOpen: Bool, isNext: Bool) -> some View {
    let look = tokens.learn
    let done = unit.done(passed), total = unit.lessons.count
    return Button {
      Haptics.impact(.light)
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
        if isOpen { open.remove(unit.id) } else { open.insert(unit.id) }
      }
    } label: {
      HStack(spacing: 10) {
        Text(learnDirectional(unit.title)).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink)
          .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        if done == total {
          Ionicon("checkmark-circle", size: 20, color: look.done).accessibilityLabel(t("learn.plan.finished"))
        } else if isNext, done == 0 {
          Text(t("learn.plan.nextUp")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.gold)
        } else if done > 0 {
          Text(verbatim: "\(done) / \(total)").font(.system(size: 13)).foregroundStyle(look.muted).tabularNumbers()
        }
        Ionicon(isOpen ? "chevron-up" : "chevron-down", size: 16, color: look.lockInk)
      }
      .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 54).contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
  }

  private func lessonRow(_ lesson: LearnPlanLesson) -> some View {
    let look = tokens.learn
    let done = passed.contains(lesson.id), isNext = lesson.id == nextLesson
    return Button { onLesson(lesson) } label: {
      HStack(spacing: 10) {
        ZStack {
          if done {
            Ionicon("checkmark", size: 16, color: look.done)
          } else {
            LearnStar().fill(isNext ? look.gold : look.lock).frame(width: 10, height: 10)
          }
        }.frame(width: 22)
        Text(learnDirectional(lesson.title)).font(.system(size: 15, weight: isNext ? .semibold : .regular)).foregroundStyle(look.ink)
          .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        if lesson.isLocked {
          Ionicon("lock-closed", size: 15, color: look.lockInk).accessibilityLabel(t("learn.statusLocked"))
        } else {
          Ionicon(dirIcon("chevron-forward"), size: 14, color: look.lockInk)
        }
      }
      .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
    .accessibilityValue(done ? t("learn.plan.finished") : isNext ? t("learn.plan.nextUp") : "")
  }

  private func reciteRow(_ ref: TopicRef) -> some View {
    let look = tokens.learn
    return Button {
      Haptics.impact(.light)
      LearnNavigation.shared.path.append(.recite(ref))
    } label: {
      HStack(spacing: 10) {
        Ionicon("mic-outline", size: 17, color: look.accent).frame(width: 22)
        Text(t("learn.plan.readNow")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accent)
          .frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 14, color: look.lockInk)
      }
      .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
  }
}
