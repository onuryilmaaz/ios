import SwiftUI

struct Card<Content: View>: View {
  @Environment(\.tokens) private var tokens
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .padding(17.5)
      .frame(maxWidth: .infinity, alignment: .leading)
      .appPanel(tokens)
  }
}

extension View {
  func appPanel(_ tokens: Tokens) -> some View {
    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    return background(tokens.surface, in: shape)
      .overlay(shape.strokeBorder(tokens.panelLine, lineWidth: 1).allowsHitTesting(false))
  }


  /// `fontVariant: ['tabular-nums']`
  func tabularNumbers() -> some View { monospacedDigit() }
}

/// `TouchableOpacity activeOpacity` davranışı: basılıyken saydamlaşır.
struct PressableStyle: ButtonStyle {
  var pressedOpacity: Double = 0.7

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? pressedOpacity : 1)
  }
}

/// Illustrated shortcut. Navigation and access checks stay with the caller.
struct FeatureTile: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let detail: String
  let illustration: String
  var featured = false

  var body: some View {
    let look = tokens.learn
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.system(size: 18, weight: .bold))
          .foregroundStyle(featured ? look.heroInk : tokens.ink)
        Text(detail).font(.system(size: 14)).lineSpacing(2)
          .foregroundStyle(featured ? look.heroInk.opacity(0.86) : tokens.textSecondary)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      LearnLottie(name: "learn_entry_" + illustration, onDark: featured)
        .frame(width: 70, height: 70).accessibilityHidden(true)
      Ionicon(dirIcon("arrow-forward"), size: 17, color: featured ? look.goldLight : tokens.accent)
    }
    .padding(.vertical, 12).padding(.horizontal, 18)
    .background(featured ? look.hero : tokens.surface, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(featured ? .clear : tokens.panelLine, lineWidth: 1))
    .contentShape(.rect)
  }
}
