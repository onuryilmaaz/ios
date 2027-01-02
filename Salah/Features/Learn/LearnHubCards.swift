import SwiftUI

// Plan ekranlarının ortak parçaları: aşama basamağı, Arapça aşama işareti, ders açma. Yalnız görünüm.

/// Türkçe'de yüzde işareti başta ("%24"), diğer dillerde sonda; rakamlar Latin kalır.
enum LearnPercent {
  @MainActor
  static func text(_ fraction: Double) -> String {
    let value = Int((min(max(fraction, 0), 1) * 100).rounded())
    return Localizer.shared.language == .tr ? "%\(value)" : "\(value)%"
  }
}

@MainActor
enum LearnPlanOpen {
  /// Dersi açar; premium/katalog kilidindeyse paywall, o da gösterilemiyorsa `locked`.
  static func lesson(_ lesson: LearnPlanLesson, locked: () -> Void) {
    Haptics.impact(.light)
    let push = { LearnNavigation.shared.path.append(.lesson(lesson.section, lesson.lessonID)) }
    guard lesson.isLocked else { push(); return }
    if !PlusFlow.shared.unlockLesson(then: push) { locked() }
  }
}

/// Aşamanın Arapça işareti (harfler, kelime).
struct LearnStageGlyph: View {
  let glyph: String
  var size: Double = 44
  let color: Color

  var body: some View {
    Text(QuranFont.text(glyph)).font(.custom(QuranFont.name, size: size)).foregroundStyle(color)
      .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.5)
      .environment(\.layoutDirection, .rightToLeft)
  }
}

/// Merdivenin bir basamağı: numaralı yıldız (bilinen aşamada onay), ad ve alt yazı.
struct LearnStageStep: View {
  enum Mark { case past, current, later }

  @Environment(\.tokens) private var tokens
  let stage: LearnPlanStage
  let mark: Mark
  let sub: String
  var action: (() -> Void)?

  var body: some View {
    if let action {
      Button { Haptics.impact(.light); action() } label: { content }.buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    } else {
      content.accessibilityElement(children: .combine).accessibilityAddTraits(mark == .current ? .isSelected : [])
    }
  }

  private var content: some View {
    let look = tokens.learn
    let current = mark == .current
    return HStack(spacing: 12) {
      ZStack {
        LearnStar().fill(mark == .past ? look.done : current ? look.goldLight : look.current)
        LearnStar().stroke(look.gold, lineWidth: 1.5)
        if mark == .past {
          Ionicon("checkmark", size: 18, color: look.doneInk)
        } else {
          Text("\(stage.number)").font(.system(size: 14, weight: .bold)).foregroundStyle(current ? look.hero : look.ink).tabularNumbers()
        }
      }.frame(width: 40, height: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(t(stage.titleKey)).font(.system(size: 16, weight: .semibold)).foregroundStyle(current ? look.heroInk : look.ink)
        Text(sub).font(.system(size: 13)).foregroundStyle(current ? look.goldLight : look.muted)
      }
      .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
      if action != nil { Ionicon(dirIcon("chevron-forward"), size: 16, color: look.lockInk) }
    }
    .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 60)
    .background(current ? look.hero : look.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(current ? look.gold : look.line, lineWidth: 1))
    .contentShape(Rectangle())
  }
}
