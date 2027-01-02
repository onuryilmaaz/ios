import SwiftUI

/// Öğren ana ekranındaki "Bugünün dersi" kartı: bütün kurslarda aynı kart (Android `LearnTodayCard` ile aynı ölçüler).
struct LearnTodayCard: View {
  struct Content {
    var section: LearnSection
    /// Sıradaki ders; yoksa nil.
    var title: String?
    /// Kursun bütün dersleri bitti.
    var done = false
    /// Okuma kursu: hatırlanacak ve yeni kelime sayısı.
    var words: (recall: Int, new: Int)?
    /// Diğer kurslar: ünitede biten ders oranı.
    var fraction: Double?
  }

  @Environment(\.tokens) private var tokens
  let today: Content
  let action: () -> Void

  private var subtitle: String {
    let course = t(today.section.titleKey)
    if today.done, today.section == .words { return t("learn.read.allDone") }
    return today.title.map { "\(course) · \($0)" } ?? course
  }

  private var button: String {
    if today.title != nil { return t("learn.read.start") }
    return t(today.done && today.section == .words ? "learn.reviewTitle" : "learn.continue")
  }

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 4) {
        Text(t("learn.read.title")).font(.system(size: 22, weight: .bold)).foregroundStyle(look.heroInk).accessibilityAddTraits(.isHeader)
        Text(learnDirectional(subtitle)).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.goldLight).multilineTextAlignment(.leading)
      }
      if let words = today.words {
        VStack(alignment: .leading, spacing: 10) {
          if words.recall > 0 { row(.recall, t("learn.read.words", ["count": words.recall]), look) }
          row(.learn, t("learn.read.newWords", ["count": words.new]), look)
          row(.read, t("learn.read.aloud"), look)
        }
      } else if let fraction = today.fraction {
        GeometryReader { geo in
          Capsule().fill(look.heroInk.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(look.goldLight).frame(width: geo.size.width * min(1, max(0, fraction))) }
        }.frame(height: 4).accessibilityHidden(true)
      }
      Button(action: action) {
        Text(button).font(.system(size: 16, weight: .bold)).foregroundStyle(look.hero).multilineTextAlignment(.center)
          .frame(maxWidth: .infinity, minHeight: 48).background(look.goldLight, in: .capsule)
      }.buttonStyle(PressableStyle(pressedOpacity: 0.8))
    }
    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.hero, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.goldLight, lineWidth: 1))
  }

  private func row(_ stage: LearnStage, _ detail: String, _ look: LearnLook) -> some View {
    HStack(spacing: 10) {
      LearnStar().stroke(look.goldLight, lineWidth: 1.5).frame(width: 18, height: 18).accessibilityHidden(true)
      Text(t(stage.titleKey)).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.heroInk)
      Spacer(minLength: 8)
      Text(detail).font(.system(size: 13)).foregroundStyle(look.heroInk.opacity(0.75)).tabularNumbers()
    }
    .accessibilityElement(children: .combine)
  }
}
