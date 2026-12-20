import SafariServices
import SwiftUI

/// Giriş seçenekleri. RN: screens/auth/WelcomeScreen.tsx
struct WelcomeView: View {
  @Environment(\.tokens) private var tokens
  @State private var social = SocialAuthModel()
  @State private var error: String?

  var body: some View {
    let dark = tokens.isDark
    GeometryReader { geo in
    ScrollView {
    VStack(alignment: .leading, spacing: 0) {
      CrescentMoon(size: 64)

      (Text(t("auth.welcome.line1") + "\n" + t("auth.welcome.line2") + "\n")
        .foregroundStyle(tokens.inkStrong)
        + Text(t("auth.welcome.accent")).foregroundStyle(tokens.accentText))
        .font(.system(size: 40, weight: .semibold))
        .tracking(-0.5)
        .lineSpacing(4)
        .padding(.top, 28)

      Text(t("auth.welcome.subtitle"))
        .font(.system(size: 17))
        .lineSpacing(6)
        .foregroundStyle(tokens.textSecondary)
        .frame(maxWidth: 300, alignment: .leading)
        .padding(.top, 17.5)

      if let error, !error.isEmpty {
        ErrorBanner(message: error).padding(.top, 17.5)
      }

      Spacer(minLength: 24)

      VStack(spacing: 10.5) {
        socialButton(.apple) {
          HStack(spacing: 10.5) {
            Ionicon("logo-apple", size: 20, color: appleInk)
            Text(t("auth.welcome.apple")).font(.system(size: 17, weight: .bold)).foregroundStyle(appleInk)
          }
          .frame(maxWidth: .infinity, minHeight: 49)
          .background(tokens.pick(.white, Accent.s900, styled: tokens.hero), in: .rect(cornerRadius: 14))
        }

        socialButton(.google) {
          HStack(spacing: 10.5) {
            GoogleIcon(size: 19)
            Text(t("auth.welcome.google")).font(.system(size: 17, weight: .bold)).foregroundStyle(tokens.inkStrong)
          }
          .frame(maxWidth: .infinity, minHeight: 49)
          .background(dark ? Color.white.opacity(0.06) : .white, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.pick(Color.white.opacity(0.1), Forest.s200, styled: tokens.line), lineWidth: 1))
        }

        Button {
          Haptics.impact(.light)
          AuthFlow.shared.path.append(.login)
        } label: {
          HStack(spacing: 10.5) {
            Ionicon("mail-outline", size: 20, color: tokens.inkMuted)
            Text(t("auth.welcome.email")).font(.system(size: 17, weight: .bold)).foregroundStyle(tokens.inkSecondary)
          }
          .frame(maxWidth: .infinity, minHeight: 49)
          .background(dark ? Color.clear : Color.white.opacity(0.6), in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.pick(Color.white.opacity(0.1), Forest.s200, styled: tokens.line), lineWidth: 1))
        }
        .buttonStyle(PressableStyle(pressedOpacity: 0.85))
        .disabled(social.loading != nil)
      }

      AuthTermsView()
        .padding(.top, 21)
        .padding(.horizontal, 14)
    }
    .padding(.horizontal, 21)
    .padding(.top, 40)
    .padding(.bottom, 16)
    .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
    }
    .scrollBounceBehavior(.basedOnSize)
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
    .statusBar(.auto)
  }

  /// Apple düğmesi yazısı: zeminle (`pick(.white, Accent.s900, styled: hero)`) eşleşir.
  private var appleInk: Color { tokens.pick(Forest.s950, .white, styled: tokens.onHero) }

  private func socialButton<Label: View>(_ provider: SocialAuthModel.Provider, @ViewBuilder label: () -> Label) -> some View {
    Button {
      Haptics.impact(.light)
      Task { await social.signIn(provider) { error = $0 } }
    } label: {
      label()
        .overlay {
          if social.loading == provider {
            ProgressView().tint(provider == .apple ? appleInk : tokens.accentSolid)
          }
        }
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.85))
    .disabled(social.loading != nil)
  }

}

struct AuthTermsView: View {
  @Environment(\.tokens) private var tokens

  private static let termsURL = URL(string: "https://salah-app.com/legal/#terms")!
  private static let privacyURL = URL(string: "https://salah-app.com/legal/#privacy")!

  var body: some View {
    let muted = tokens.inkFaint
    let link = tokens.textSecondary
    var text = AttributedString(t("auth.welcome.termsPrefix") + " ")
    var termsLink = AttributedString(t("auth.welcome.terms"))
    termsLink.link = Self.termsURL
    termsLink.underlineStyle = .single
    termsLink.foregroundColor = link
    var privacyLink = AttributedString(t("auth.welcome.privacy"))
    privacyLink.link = Self.privacyURL
    privacyLink.underlineStyle = .single
    privacyLink.foregroundColor = link
    text += termsLink + AttributedString(" " + t("auth.welcome.and") + " ") + privacyLink + AttributedString(t("auth.welcome.termsSuffix"))
    return Text(text)
      .font(.system(size: 13))
      .lineSpacing(4)
      .foregroundStyle(muted)
      .tint(link)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .environment(\.openURL, OpenURLAction { url in
        InAppBrowser.open(url)
        return .handled
      })
  }
}

/// Bağlantıyı uygulama içi Safari'de açar (RN'deki expo-web-browser).
enum InAppBrowser {
  static func open(_ url: URL) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
    while let presented = top.presentedViewController { top = presented }
    top.present(SFSafariViewController(url: url), animated: true)
  }
}
