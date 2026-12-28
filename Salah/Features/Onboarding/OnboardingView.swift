import SwiftUI

/// İlk açılış tanıtımı. RN anahtarı `@salah_onboarding_done` ("true"); RN'den gelen
/// kullanıcıda LegacyMigration ile taşındığı için tekrar gösterilmez.
@Observable
final class OnboardingStore {
  static let shared = OnboardingStore()
  private static let key = "@salah_onboarding_done"

  private(set) var done: Bool

  private init() {
    #if DEBUG
      if UserDefaults.standard.bool(forKey: "SalahDebugOnboarding") {
        done = false
        return
      }
    #endif
    done = LocalStore.string(Self.key) == "true"
  }

  func complete() {
    LocalStore.set("true", for: Self.key)
    done = true
  }
}

/// RN: screens/onboarding/OnboardingScreen.tsx
struct OnboardingView: View {
  var animateScene = true
  @Environment(\.tokens) private var tokens

  private struct Slide: Identifiable {
    enum Kind { case info, location, notifications, account }
    let id: String
    let title: String
    let description: String
    /// Lottie sahnesi: `Shared/mobile/assets/lottie/onboarding_<scene>.json`.
    let scene: String
    var kind = Kind.info
  }

  private static let slides: [Slide] = [
    .init(id: "welcome", title: "onboarding.s1.title", description: "onboarding.s1.desc", scene: "firstLight"),
    .init(id: "location", title: "onboarding.location.title", description: "onboarding.location.desc", scene: "firstCity", kind: .location),
    .init(id: "notifications", title: "onboarding.notifications.title", description: "onboarding.notifications.desc", scene: "firstCall", kind: .notifications),
    .init(id: "account", title: "onboarding.account.title", description: "onboarding.account.desc", scene: "firstSync", kind: .account)
  ]

  @State private var index: Int? = {
    #if DEBUG
      return min(max(0, UserDefaults.standard.integer(forKey: "SalahDebugOnboardingPage")), Self.slides.count - 1)
    #else
      return 0
    #endif
  }()
  @Environment(\.scenePhase) private var phase
  @State private var locationAllowed = false
  @State private var notificationsAllowed = false
  @State private var showingInvite = false
  @State private var pastedInvite: OrgLogic.Link?
  @State private var busy = false
  @State private var signingIn = false
  @State private var didRecordStart = false
  @State private var granted: Set<Slide.Kind> = []
  /// Konum sayfasında izin verildi, reddedildi ya da "Şimdilik değil" seçildi.
  @State private var locationAnswered = false
  @State private var notificationsAnswered = false
  private var lastReachable: Int {
    if !locationAnswered { return 1 }
    return notificationsAnswered ? 3 : 2
  }

  private var current: Int { index ?? 0 }
  private var slide: Slide { Self.slides[current] }
  private var isPermission: Bool { slide.kind == .location || slide.kind == .notifications }
  private var offersSignIn: Bool { slide.kind == .account && !AuthStore.shared.isAuthenticated }
  private var alreadyGranted: Bool { isPermission && granted.contains(slide.kind) }

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      ZStack {
        LinearGradient(
          colors: tokens.isDark ? [Color(hex: 0x102c26), Color(hex: 0x091b19)] : [Color(hex: 0xf6efdf), Color(hex: 0xfffdf7)],
          startPoint: .top, endPoint: .bottom
        ).ignoresSafeArea()

        VStack(spacing: 0) {
          progressHeader
          pager(width: width)
          controls
        }

      }
      .animation(.easeOut(duration: 0.35), value: current)
    }
    .statusBar(.auto)
    .sheet(isPresented: $showingInvite, onDismiss: {
      // Önizleme kökte ayrı bir sayfa açar. Önce yapıştırma sayfası kapansın.
      if let link = pastedInvite {
        pastedInvite = nil
        OrganizationStore.shared.pendingLink = link
      }
    }) {
      InvitePasteSheet { link in
        pastedInvite = link
        showingInvite = false
      }
      .presentationDetents([.height(340), .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(tokens.surface)
      .presentationCornerRadius(28)
    }
    .task(id: phase) {
      guard phase == .active else { return }
      locationAllowed = LocationService.shared.hasPermission
      notificationsAllowed = await SystemNotificationDelivery().permission() == .allowed
      if !locationAllowed { granted.remove(.location) }
      if !notificationsAllowed { granted.remove(.notifications) }
    }
    .onAppear {
      guard !didRecordStart else { return }
      #if DEBUG
      locationAnswered = current > 1
      notificationsAnswered = current > 2
      #endif
      didRecordStart = true
      UsageStore.shared.record("onboarding.start")
    }
    .onChange(of: AuthStore.shared.isAuthenticated) { _, authenticated in
      if authenticated && signingIn {
        finish(accountEvent: "onboarding.account.done")
      }
    }
  }

  private var progressHeader: some View {
    HStack(spacing: 5) {
      ForEach(Array(Self.slides.enumerated()), id: \.offset) { i, _ in
        Button {
          withAnimation { index = min(i, lastReachable) }
        } label: {
          Capsule()
            .fill(i <= current ? tokens.accent : tokens.line)
            .frame(width: 34, height: 3)
            .padding(.vertical, 20)
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .disabled(busy)
        .accessibilityLabel(t("onboarding.slideA11y", ["n": i + 1, "total": Self.slides.count]))
        .accessibilityAddTraits(i == current ? .isSelected : [])
      }
    }
    .frame(maxWidth: .infinity)
    .overlay(alignment: .leading) {
      if current > 0 {
        Button {
          withAnimation { index = current - 1 }
        } label: {
          Image(systemName: "chevron.backward")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tokens.textPrimary)
            .frame(width: 42, height: 42)
            .background(tokens.surface.opacity(0.8), in: .circle)
            .overlay(Circle().stroke(tokens.line, lineWidth: 1))
        }
        .disabled(busy)
        .accessibilityLabel(t("common.back"))
        .padding(.leading, 22)
      }
    }
  }

  private func pager(width: CGFloat) -> some View {
    ScrollViewReader { proxy in
    ScrollView(.horizontal) {
      LazyHStack(spacing: 0) {
        ForEach(Array(Self.slides.enumerated()), id: \.offset) { i, s in
          GeometryReader { bounds in
            ScrollView(.vertical) {
              page(s, active: i == current, art: max(0, min(width - 36, bounds.size.height * (s.kind == .info ? 0.61 : 0.54), 380)))
                .frame(width: width)
                .frame(minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
          }
          .frame(width: width)
          .id(i)
        }
      }
      .scrollTargetLayout()
    }
    .scrollTargetBehavior(.paging)
    .scrollPosition(id: $index)
    .scrollIndicators(.hidden)
    .scrollDisabled(busy)
    .scrollBounceBehavior(.basedOnSize)
    .onChange(of: index) {
      // Konum sayfası kaydırarak ya da noktaya dokunarak geçilemez: bir seçim yapılana kadar geri döner.
      if let i = index, i > lastReachable {
        withAnimation { index = lastReachable }
        return
      }
      Haptics.selection()
    }
    // scrollPosition ilk yerleşimde başlangıç sayfasına gitmiyor (yalnız Debug'da 0'dan farklı).
    .onAppear { if current > 0 { proxy.scrollTo(current) } }
    }
  }

  private func page(_ s: Slide, active: Bool, art: CGFloat) -> some View {
    VStack(spacing: 0) {
      Group {
        if animateScene || active {
          SceneAnimation(scene: s.scene, active: active && animateScene, startAtRest: s.id == "welcome")
        }
        else { Color.clear }
      }
        .frame(width: 240, height: 240)
        .scaleEffect(art / 240)
        .frame(width: art, height: art)
        .scrollTransition(axis: .horizontal) { content, phase in
          content
            .opacity(1 - abs(phase.value))
            .scaleEffect(1 - 0.25 * abs(phase.value))
            .offset(x: phase.value * 60)
        }
        .padding(.bottom, 8)
      Text(t(s.title))
        .font(.system(size: 35, weight: .semibold, design: .serif))
        .tracking(-0.7)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(tokens.textPrimary)
        .multilineTextAlignment(.center)
        .padding(.bottom, 12)
        .scrollTransition(axis: .horizontal) { content, phase in
          content.opacity(1 - abs(phase.value)).offset(y: 30 * abs(phase.value))
        }
      Text(t(s.description))
        .font(.system(size: 16))
        .lineSpacing(5)
        .foregroundStyle(tokens.isDark ? tokens.textSecondary : Color(hex: 0x58665E))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 306)
        .scrollTransition(axis: .horizontal) { content, phase in
          content.opacity(1 - abs(phase.value)).offset(y: 48 * abs(phase.value))
        }
      if (s.kind == .location && locationAllowed) || (s.kind == .notifications && notificationsAllowed) {
        Label(t("onboarding.granted"), systemImage: "checkmark.circle.fill")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(tokens.accent)
          .padding(.top, 12)
      }
    }
    .padding(.horizontal, 18)
  }

  private var controls: some View {
    let ctaLabel = if alreadyGranted {
      t("onboarding.continue")
    } else {
      switch slide.kind {
      case .info: t("onboarding.next")
      case .location: t("onboarding.allowLocation")
      case .notifications: t("onboarding.allowNotifications")
      case .account: offersSignIn ? t("auth.signIn") : t("onboarding.start")
      }
    }
    let ctaIcon = switch slide.kind {
    case .location: alreadyGranted ? "checkmark-circle" : "location-outline"
    case .notifications: alreadyGranted ? "checkmark-circle" : "notifications-outline"
    case .account where offersSignIn: "log-in-outline"
    default: dirIcon("arrow-forward")
    }

    return VStack(spacing: 0) {
      Button(action: next) {
        HStack(spacing: 8) {
          Text(ctaLabel)
            .font(.system(size: 16, weight: .semibold))
          Ionicon(ctaIcon, size: 19, color: tokens.onAccent)
        }
        .foregroundStyle(tokens.onAccent)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(tokens.accent.gradient, in: .capsule)
        .shadow(color: tokens.accent.opacity(0.2), radius: 10, y: 5)
        .opacity(busy ? 0.7 : 1)
      }
      .buttonStyle(PressableStyle(pressedOpacity: 0.9))
      .disabled(busy)
      .accessibilityLabel(ctaLabel)

      if offersSignIn {
        Button {
          Haptics.impact(.light)
          finish(accountEvent: "onboarding.account.guest")
        } label: {
          secondaryLabel(t("onboarding.account.guest"))
            .frame(maxWidth: .infinity)
            .overlay(Capsule().stroke(tokens.accent.opacity(0.36)))
        }
        .buttonStyle(PressableStyle(pressedOpacity: 0.6))
        .padding(.top, 10)
      } else if isPermission && !alreadyGranted {
        Button {
          Haptics.impact(.light)
          UsageStore.shared.record("onboarding.\(slide.kind == .location ? "location" : "notifications").later")
          if slide.kind == .location { locationAnswered = true } else { notificationsAnswered = true }
          goNext()
        } label: {
          secondaryLabel(t("onboarding.skipForNow"))
        }
        .buttonStyle(PressableStyle(pressedOpacity: 0.6))
        .disabled(busy)
        .padding(.top, 10)
      } else {
        if current == 0 && AppControlStore.shared.isOn("organizations") {
          Button {
            showingInvite = true
          } label: {
            Label(t("onboarding.invite.title"), systemImage: "link")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(tokens.accent)
              .frame(minHeight: 48)
              .contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
          .padding(.top, 10)
        } else {
          Color.clear.frame(height: 58)
        }
      }
    }
    .padding(.horizontal, 28)
    .frame(maxWidth: 500)
    .padding(.top, 4)
    .padding(.bottom, 12)
  }

  private func secondaryLabel(_ label: String) -> some View {
    Text(label)
      .font(.system(size: 15, weight: .semibold))
      .foregroundStyle(tokens.textPrimary)
      .multilineTextAlignment(.center)
      .padding(.horizontal, 16)
      .frame(minHeight: 48)
      .contentShape(.rect)
  }

  // MARK: - Akış

  private func next() {
    guard !busy else { return }
    Haptics.impact(.medium)
    if slide.kind == .location && !granted.contains(.location) {
      busy = true
      Task { await requestLocation() }
    } else if slide.kind == .notifications && !granted.contains(.notifications) {
      busy = true
      Task { await requestNotifications() }
    } else if offersSignIn {
      signingIn = true
      UsageStore.shared.record("onboarding.account.start")
      AuthFlow.shared.present()
    } else {
      goNext()
    }
  }

  private func goNext() {
    if current < Self.slides.count - 1 {
      withAnimation { index = current + 1 }
    } else {
      finish()
    }
  }

  private func finish(accountEvent: String? = nil) {
    guard !OnboardingStore.shared.done else { return }
    if let accountEvent { UsageStore.shared.record(accountEvent) }
    UsageStore.shared.record("onboarding.done")
    withAnimation(.easeOut(duration: 0.3)) { OnboardingStore.shared.complete() }
  }

  /// İzin verilirse konumdan il ve varsayılan ilçesi seçilir; bulunamazsa sonradan elle seçilir.
  private func requestLocation() async {
    defer {
      busy = false
      locationAnswered = true
      goNext()
    }
    do {
      let found = try await LocationService.shared.detectDistrict()
      Locations.select(stateId: found.state._id, districtId: found.district._id, source: "auto", gps: found.gps)
      Haptics.notify(.success)
      locationAllowed = true
      granted.insert(.location)
      UsageStore.shared.record("onboarding.location.granted")
    } catch LocationService.Failure.denied {
      Haptics.notify(.warning)
      UsageStore.shared.record("onboarding.location.denied")
    } catch {
      // İzin verildi ama il bulunamadı: RN'deki gibi izin verilmiş sayılır.
      Haptics.notify(.success)
      locationAllowed = true
      granted.insert(.location)
      UsageStore.shared.record("onboarding.location.granted")
    }
  }

  private func requestNotifications() async {
    defer {
      notificationsAnswered = true
      busy = false
      goNext()
    }
    if await NotificationStore.shared.setEnabled(true) {
      Haptics.notify(.success)
      notificationsAllowed = true
      granted.insert(.notifications)
      UsageStore.shared.record("onboarding.notifications.granted")
      NotificationOptIn.shared.askAdhan()
    } else {
      Haptics.notify(.warning)
      UsageStore.shared.record("onboarding.notifications.denied")
    }
  }
}

private struct InvitePasteSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var invalid = false
  let onInvite: (OrgLogic.Link) -> Void

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        Image(systemName: "link")
          .font(.system(size: 25, weight: .medium))
          .foregroundStyle(tokens.accent)
          .frame(width: 56, height: 56)
          .background(tokens.accentSoft, in: .circle)
        Text(t("onboarding.invite.title"))
          .font(.system(size: 25, weight: .semibold, design: .serif))
          .foregroundStyle(tokens.textPrimary)
        Text(t(invalid ? "onboarding.invite.error" : "onboarding.invite.hint"))
          .foregroundStyle(invalid ? tokens.danger : tokens.textSecondary)
          .font(.system(size: 16))
          .lineSpacing(4)
        PasteButton(payloadType: String.self) { values in
          for value in values {
            if let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
               let link = OrgLogic.parse(url: url) {
              onInvite(link)
              return
            }
          }
          invalid = true
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .tint(tokens.accent)
        .padding(.top, 6)
      }
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 28)
      .padding(.vertical, 34)
    }
    .overlay(alignment: .topTrailing) {
      Button { dismiss() } label: {
        Image(systemName: "xmark.circle.fill")
          .font(.title2)
          .foregroundStyle(tokens.textSecondary)
          .frame(width: 44, height: 44)
      }
      .accessibilityLabel(t("common.close"))
      .padding(12)
    }
  }
}
