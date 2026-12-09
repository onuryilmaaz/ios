import SwiftUI

/// RN: navigation/HomeNavigator.tsx `HomeHeader` (56 pt, koyu zümrüt zemin).
struct HomeHeader: View {
  @Environment(\.tokens) private var tokens
  var color: Color?
  var onQibla: () -> Void = {}
  var onOrg: (String) -> Void = { _ in }
  var onProfile: () -> Void = {}

  /// SALAH yazısının yarım genişliği (26,25 pt Bungee + aralık, yaklaşık) ve yazıyla banner arasındaki en az boşluk.
  private static let titleHalf: CGFloat = 64
  private static let gap: CGFloat = 6

  var body: some View {
    GeometryReader { proxy in
      content(width: proxy.size.width)
    }
    .padding(.horizontal, 16)
    .frame(height: 56)
    .readableColumn()
    .background(color ?? tokens.hero)
  }

  /// Banner kapsülünün en çok genişliği: ortadaki SALAH yazısına ve profil düğmesine çarpmayacak kadar, en çok 96.
  static func bannerMaxWidth(headerWidth: CGFloat, cap: CGFloat = 96) -> CGFloat {
    let free = headerWidth / 2 - titleHalf - gap - 35 - 10
    return max(48, min(cap, free))
  }

  private func content(width: CGFloat) -> some View {
    ZStack {
      HStack {
        Button(action: onQibla) {
          Ionicon("compass-outline", size: 21, color: .white.opacity(0.9))
            .frame(width: 35, height: 35)
            .background(.white.opacity(0.1), in: .circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(t("common.qibla"))
        .tourAnchor("home.qibla")

        Spacer()

        HStack(spacing: 10) {
          orgLogo(headerWidth: width)
          Button(action: onProfile) {
            ProfileAvatar()
              .frame(width: 35, height: 35)
              .background(.white.opacity(0.1), in: .circle)
              .clipShape(.circle)
              .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 1))
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("common.profile"))
          .tourAnchor("home.profile")
        }
      }

      // Logo değişmez: Bungee, amber-500, hafif altın parıltı.
      Text(verbatim: "SALAH")
        // text-3xl tracking-widest: NativeWind rem 14 → 26,25 pt, 0,1 em.
        .font(.custom("Bungee-Regular", fixedSize: 26.25))
        .tracking(2.625)
        .foregroundStyle(Amber.s500)
        .shadow(color: Color(red: 246 / 255, green: 195 / 255, blue: 88 / 255, opacity: 0.4), radius: 4)
        .environment(\.layoutDirection, .leftToRight)
    }
    .frame(height: 56)
  }

  /// Aktif dernek üyeliğinde banner (varsa) ya da küçük yuvarlak logo; üyelik yoksa, bekliyorsa ya da modül kapalıysa hiçbir şey çizilmez.
  @ViewBuilder
  private func orgLogo(headerWidth: CGFloat) -> some View {
    if OrganizationStore.shared.logoVisible, let membership = OrganizationStore.shared.active {
      Button {
        Haptics.impact(.light)
        onOrg(membership.id)
      } label: {
        let look = OrgFormat.look(membership.org, dark: tokens.isDark)
        let height = look.size.headerHeight
        let width = Self.bannerMaxWidth(headerWidth: headerWidth, cap: look.size.headerMaxWidth)
        switch OrgFormat.headerVisual(membership.org, look: look) {
        case .banner:
          OrgBanner(url: OrgBannerShared.bannerURL(membership.org), height: height, maxWidth: width, tone: OrgFormat.plate(.banner, look: look))
        case .wideLogo:
          OrgBanner(url: membership.org.logoUrl.flatMap { URL(string: $0) }, height: height, maxWidth: width, tone: OrgFormat.plate(.wideLogo, look: look))
        case .logo:
          OrgLogo(org: membership.org, size: height, onDark: true, tone: OrgFormat.plate(.logo, look: look))
        case nil:
          EmptyView()
        }
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(t("orgs.open", ["name": membership.org.name]))
    }
  }
}

private struct ProfileAvatar: View {
  var body: some View { UserAvatar(iconColor: .white.opacity(0.9)) }
}
