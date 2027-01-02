import SwiftUI

// Kartuş başlık (okuma sayfası). Yalnız görünüm.

// MARK: - Ünite başlığı

struct LearnPathUnitHeader: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let subtitle: String
  let done: Bool
  let featured: Bool
  /// Premium kilidi: kartuş soluk, sağda kilit.
  var locked = false

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    ZStack {
      LearnCartouche().fill(look.hero)
      LearnCartouche().stroke(look.gold, lineWidth: 2)
      LearnCartouche(inset: 5).stroke(look.goldLight.opacity(0.7), lineWidth: 0.8)
      VStack(spacing: 2) {
        Text(learnDirectional(title)).font(.system(size: 15, weight: .bold)).foregroundStyle(look.heroInk)
          .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
        if !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundStyle(look.goldLight).tabularNumbers() }
      }
      .padding(.horizontal, 42).padding(.trailing, done || locked ? 28 : 0)
      HStack {
        LearnStar().fill(look.goldLight).frame(width: 12, height: 12)
        Spacer()
        LearnStar().fill(look.goldLight).frame(width: 12, height: 12)
      }.padding(.horizontal, 14)
      if locked {
        HStack {
          Spacer()
          Ionicon("lock-closed", size: 17, color: look.goldLight).accessibilityLabel(t("learn.statusLocked"))
        }.padding(.trailing, 40)
      }
      if done {
        HStack {
          Spacer()
          ZStack {
            LearnRosette(points: 12).fill(look.goldLight)
            LearnStar().fill(look.hero).frame(width: 12, height: 12)
          }
          .frame(width: 26, height: 26)
          .transition(.scale(scale: 0.2).combined(with: .opacity))
          .accessibilityLabel(t("learn.path.unitDone"))
        }.padding(.trailing, 40)
      }
    }
    .frame(maxWidth: .infinity).frame(height: 60)
    .opacity(locked ? 0.55 : 1)
    .accessibilityElement(children: .combine)
  }
}
