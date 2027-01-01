import SwiftUI

/// Öğren ana ekranındaki "Bugünün dersi" kartı (Devam kartının yerine).
struct LearnTodayCard: View {
  enum Content: Equatable {
    case lesson(id: String, title: String, recall: Int, new: Int)
    /// Bütün okuma dersleri bitti: tekrar oturumuna götürür.
    case done
  }

  @Environment(\.tokens) private var tokens
  let today: Content
  let action: () -> Void

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3.5) {
        Text(t("learn.read.title")).font(.system(size: 28, weight: .bold)).foregroundStyle(look.heroInk)
        if case .lesson(_, let title, _, _) = today {
          Text(learnDirectional(title)).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.goldLight)
        } else {
          Text(learnDirectional(t("learn.read.allDone"))).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.goldLight)
        }
      }
      if case .lesson(_, _, let recall, let new) = today {
        VStack(alignment: .leading, spacing: 10.5) {
          if recall > 0 { row(.recall, t("learn.read.words", ["count": recall]), look) }
          row(.learn, t("learn.read.newWords", ["count": new]), look)
          row(.read, t("learn.read.aloud"), look)
        }
      }
      Button(action: action) {
        Text(t(today == .done ? "learn.reviewTitle" : "learn.read.start")).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.hero)
          .frame(maxWidth: .infinity, minHeight: 52).background(look.goldLight, in: .capsule)
      }.buttonStyle(PressableStyle(pressedOpacity: 0.8))
    }
    .padding(21).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.hero, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.goldLight, lineWidth: 1.5))
  }

  private func row(_ stage: LearnStage, _ detail: String, _ look: LearnLook) -> some View {
    HStack(spacing: 10.5) {
      LearnStar().stroke(look.goldLight, lineWidth: 1.5).frame(width: 18, height: 18).accessibilityHidden(true)
      Text(t(stage.titleKey)).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.heroInk)
      Spacer(minLength: 8)
      Text(detail).font(.system(size: 13)).foregroundStyle(look.heroInk.opacity(0.75)).tabularNumbers()
    }
    .accessibilityElement(children: .combine)
  }
}
