import SwiftUI

enum PlusFeature: String, CaseIterable {
  /// `learn`: yalnız `learnPremium` açıkken kilitli ders, ünite ve kurslar.
  case academy, assistant, insights, studio, program, learn

  var title: String {
    switch self {
    case .academy: t("plus.featureAcademy")
    case .assistant: t("plus.featureAi")
    case .insights: t("plus.featureInsights")
    case .studio: "Salah Studio"
    case .program: t("plus.planTitle")
    case .learn: t("plus.featureLearn")
    }
  }

  var detail: String {
    switch self {
    case .academy: t("plus.featureAcademyBody")
    case .assistant: t("plus.featureAiBody")
    case .insights: t("plus.featureInsightsBody")
    case .studio: t("plus.featureStudioBody")
    case .program: t("plus.planBody")
    case .learn: t("plus.featureLearnBody")
    }
  }

  /// Plus hedef kitlesi bu kullanıcıyı kapsıyor mu.
  static func visible(_ config: PlusSettings?, admin: Bool) -> Bool {
    guard let config else { return false }
    return config.audience == "pilot" || (config.audience == "admin" && admin)
  }

  func required(_ config: PlusSettings?, admin: Bool) -> Bool {
    guard let config, Self.visible(config, admin: admin) else { return false }
    switch self {
    case .academy: return config.academyPlus != false
    case .assistant: return config.assistantPlus != false
    case .insights: return config.insightsPlus != false
    case .studio: return config.studio?.enabled != false && config.studioPlusOnly != false
    case .program: return config.program != false
    case .learn: return config.learnPremium == true
    }
  }

  private static var admin: Bool { AuthStore.shared.user?.roles?.contains("admin") == true }
  static var visibleNow: Bool { visible(AppControlStore.shared.snapshot.plus, admin: admin) }
  var required: Bool { required(AppControlStore.shared.snapshot.plus, admin: Self.admin) }
  var locked: Bool { required && !LearnPremiumState.isPremium }
}

enum PlusRoute: Equatable {
  case nothing, run, signIn, paywall, membership

  /// Kilitli girişe dokunma.
  static func require(locked: Bool, signedIn: Bool) -> PlusRoute {
    if !locked { return .run }
    return signedIn ? .paywall : .signIn
  }
  /// Üyeliğim / `salah://plus`: etkin ücretli üyeye ve denemedekine paywall gösterilmez.
  static func membership(visible: Bool, signedIn: Bool, active: Bool) -> PlusRoute {
    if !visible { return .nothing }
    if !signedIn { return .signIn }
    return active ? .membership : .paywall
  }
}

/// Paywall kapanınca çalışacak iş: en fazla bir kez, hesap değiştiyse hiç.
struct PlusPending {
  let owner: String
  private var action: (() -> Void)?

  init(owner: String, _ action: @escaping () -> Void) {
    self.owner = owner
    self.action = action
  }

  mutating func take(user: String?) -> (() -> Void)? {
    defer { action = nil }
    return user == owner ? action : nil
  }
}

/// Açık paywall'un durumu.
@MainActor
final class PlusPaywallSession {
  let id: String
  let feature: PlusFeature?
  /// Denemeden ya da Studio editöründen yükseltme: etkin erişim paywall'u kapatmaz.
  let upgrade: Bool
  var preview: String?
  var pending: PlusPending
  var cancel: (() -> Void)?
  var savedPlan: (() -> Void)?

  init(id: String, feature: PlusFeature?, upgrade: Bool = false, then: @escaping () -> Void = {}) {
    self.id = id
    self.feature = feature
    self.upgrade = upgrade
    pending = PlusPending(owner: id, then)
  }
}

/// Uygulamada paywall'u ve Plus ekranlarını açan TEK yer. Her şeyin (sayfa, tam ekran) üstünde sunar.
@MainActor
@Observable
final class PlusFlow {
  static let shared = PlusFlow()

  /// Plus ekranı kapandıkça artar: altta kalan kartlar (plan satırı) yenilenir.
  private(set) var revision = 0
  @ObservationIgnored private var hosts: [PlusHost] = []
  /// En üstteki Plus ekranı Studio: uyarılar da gece görünümünde çıkar.
  var studioOnTop: Bool { hosts.last?.tag == "studio" }
  @ObservationIgnored private var session: PlusPaywallSession?
  @ObservationIgnored private weak var paywallHost: PlusHost?

  private var userID: String? { AuthStore.shared.user?.id }
  private var active: Bool { LearnPremiumState.isPremium }

  /// Kilitli değilse `then` hemen çalışır; oturum yoksa giriş açılır; kilitliyse paywall.
  func require(_ feature: PlusFeature?, savedPlan: (() -> Void)? = nil, cancel: (() -> Void)? = nil, then: @escaping () -> Void) {
    let locked = feature?.locked ?? (PlusFeature.visibleNow && !active)
    switch PlusRoute.require(locked: locked, signedIn: userID != nil) {
    case .run: then()
    case .signIn: AuthFlow.shared.present()
    default:
      guard let id = userID else { return }
      let next = PlusPaywallSession(id: id, feature: feature, then: then)
      next.cancel = cancel
      next.savedPlan = savedPlan
      present(next)
    }
  }

  /// `when` yanlışsa kilit sorulmaz, iş hemen çalışır.
  func require(_ feature: PlusFeature?, when needed: Bool, then: @escaping () -> Void) {
    if needed { require(feature, then: then) } else { then() }
  }

  /// Kilitli ders, ünite ya da kurs. `false`: paywall konusu değil, çağıran eski sayfayı gösterir
  /// (üye olduğu hâlde sunucu `locked` diyorsa).
  func unlockLesson(cancel: (() -> Void)? = nil, then: @escaping () -> Void) -> Bool {
    guard PlusFeature.learn.locked else { return false }
    require(.learn, cancel: cancel) {
      // Sunucunun `locked` işaretli kataloğu üyelikle yenilenir.
      Task {
        await LearnCatalogStore.shared.refresh()
        LearnCatalogStore.shared.applyPending()
        then()
      }
    }
    // Misafirde giriş açılır; bekleyen ders ekranı geri döner.
    if userID == nil { cancel?() }
    return true
  }

  /// `salah://paywall`, `salah://plus`, profil kartı.
  func openMembership() {
    switch PlusRoute.membership(visible: PlusFeature.visibleNow, signedIn: userID != nil, active: active) {
    case .signIn: AuthFlow.shared.present()
    case .membership: presentMembership()
    case .paywall:
      guard let id = userID else { return }
      present(PlusPaywallSession(id: id, feature: nil))
    default: break
    }
  }

  /// Ücretli üye olmayana doğrudan paywall (denemedeki "Plus'a geç", Studio editörü).
  func upgrade(_ feature: PlusFeature?) {
    guard PlusFeature.visibleNow, let id = userID else { return }
    let access = AppControlStore.shared.plusAccess
    guard !(access?.active() == true && access?.paid == true) else { return }
    present(PlusPaywallSession(id: id, feature: feature, upgrade: access?.active() == true))
  }

  /// Sunucu 402 döndü: erişim tazelenir, gerekiyorsa paywall açılır. Yalnız kullanıcının başlattığı isteklerde çağrılır.
  func denied(_ feature: PlusFeature) {
    Task {
      _ = try? await AppControlStore.shared.fetchPlusAccess()
      require(feature) {}
    }
  }

  func openStudio() {
    require(.studio) { [weak self] in
      guard let self, let id = self.userID else { return }
      self.show(tag: "studio", dark: true) { host in PlusStudioScreen(id: id) { self.close(host) } }
    }
  }

  func openProgram() {
    require(.program) { [weak self] in self?.presentProgram() }
  }

  /// Kayıtlı plan üye olmayana salt okunur açılır.
  func presentProgram() {
    guard let id = userID else { return }
    show(tag: "program", dark: false) { host in PlusProgramScreen(id: id) { [weak self] then in self?.close(host, then: then) } }
  }

  private func presentMembership() {
    guard let id = userID else { return }
    show(tag: "member", dark: true) { host in PlusMembership(id: id) { [weak self] then in self?.close(host, then: then) } }
  }

  // MARK: Paywall

  private func present(_ next: PlusPaywallSession) {
    prune()
    guard session == nil else { return }
    #if DEBUG
    // `-SalahDebugPlus`: örnek planlarla uçtan uca denenir (ağsız).
    if DebugLaunch.plusState != nil && next.preview == nil { next.preview = "plus-paywall" }
    #endif
    session = next
    paywallHost = show(tag: "paywall", dark: true) { _ in PlusPaywall(session: next) }
  }

  /// Kapat düğmesi: bekleyen iş unutulur.
  func paywallClose() {
    let cancel = session?.cancel
    close(paywallHost, then: cancel)
  }

  /// Kutlamadaki "Başla" ya da açılışta üyeliğin etkin çıkması.
  func paywallDone() {
    let action = session?.pending.take(user: userID)
    close(paywallHost, then: action)
  }

  func paywallSavedPlan() {
    let action = session?.savedPlan
    close(paywallHost, then: action)
  }

  // MARK: Sunum

  @discardableResult
  private func show<V: View>(tag: String, dark: Bool, @ViewBuilder _ view: (PlusHost) -> V) -> PlusHost? {
    prune()
    guard !hosts.contains(where: { $0.tag == tag }) else { return nil }
    let host = PlusHost(tag: tag)
    host.rootView = AnyView(PlusRoot(content: AnyView(view(host))))
    host.modalPresentationStyle = .overFullScreen
    host.modalTransitionStyle = tag == "paywall" ? .crossDissolve : .coverVertical
    host.view.backgroundColor = dark ? UIColor(Color(hex: 0x04211f)) : UIColor(ThemeStore.shared.tokens.canvas)
    if dark { host.overrideUserInterfaceStyle = .dark }
    host.gone = { [weak self] host in self?.forget(host) }
    hosts.append(host)
    TourStore.shared.block("plus")
    attach(host)
    return host
  }

  /// Üstteki ekran geçişteyse kısa süre beklenir.
  private func attach(_ host: PlusHost, tries: Int = 0) {
    guard hosts.contains(host) else { return }
    if let top = Self.topController(), !top.isBeingPresented, !top.isBeingDismissed, top.view.window != nil {
      top.present(host, animated: true)
    } else if tries < 30 {
      Task {
        try? await Task.sleep(for: .milliseconds(150))
        attach(host, tries: tries + 1)
      }
    } else {
      forget(host)
    }
  }

  private static func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    guard var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController else { return nil }
    while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }

  func close(_ host: PlusHost?, then: (() -> Void)? = nil) {
    guard let host, hosts.contains(host) else { return }
    forget(host)
    dismiss(host, then: then)
  }

  private func dismiss(_ host: PlusHost, then: (() -> Void)?) {
    if host.isBeingPresented {
      Task {
        try? await Task.sleep(for: .milliseconds(100))
        dismiss(host, then: then)
      }
    } else if let presenter = host.presentingViewController {
      presenter.dismiss(animated: true) { then?() }
    } else {
      then?()
    }
  }

  private func forget(_ host: PlusHost) {
    guard let index = hosts.firstIndex(of: host) else { return }
    hosts.remove(at: index)
    if host.tag == "paywall" { session = nil }
    if hosts.isEmpty { TourStore.shared.unblock("plus") }
    revision += 1
  }

  /// Sistem tarafından kaldırılmış (bizim kapatmadığımız) ekranlar unutulur.
  private func prune() {
    for host in hosts where host.shown && host.presentingViewController == nil { forget(host) }
  }

  /// Hesap değişti ya da çıkış yapıldı: açık ekranlar iş çalıştırmadan kapanır.
  func accountChanged() {
    for host in hosts.reversed() { close(host) }
  }

  #if DEBUG
  /// `-SalahDebugRoute plus-paywall[:özellik] | plus-won | plus-member | plus-trial | plus-studio[:ekran]` (ağsız, örnek fiyatlar).
  func debugShow(_ route: String) {
    let parts = route.split(separator: ":").map(String.init)
    switch parts.first {
    case "plus-paywall", "plus-won":
      let next = PlusPaywallSession(id: userID ?? "preview-user", feature: parts.count > 1 ? PlusFeature(rawValue: parts[1]) : nil)
      next.preview = parts[0]
      present(next)
    case "plus-member", "plus-trial":
      let trial = parts[0] == "plus-trial"
      AppControlStore.shared.previewPlus(PlusAccess.sample(trial: trial))
      show(tag: "member", dark: true) { host in
        PlusMembership(id: "preview-user", preview: PlusAccess.sample(trial: trial)) { [weak self] then in self?.close(host, then: then) }
      }
    case "plus-studio":
      // İzole denemede App Group diline yazılmaz; tuval metinleri de seçilen dilde çizilsin.
      WL.languageOverride = Localizer.shared.language.rawValue
      show(tag: "studio", dark: true) { host in
        StudioDebugScreen(mode: parts.count > 1 ? parts[1] : "list") { [weak self] in self?.close(host) }
      }
    default: break
    }
  }
  #endif
}

#if DEBUG
private struct StudioDebugScreen: View {
  let mode: String
  let close: () -> Void
  /// Ağsız örnek yanıt; `ailoading` yanıtı bekletir.
  private var send: StudioAI.Send {
    { [mode] _, _ in
      if mode == "ailoading" { try await Task.sleep(for: .seconds(25)) }
      let water = t("studio.water")
      func design(_ palette: String, _ pattern: String, _ ring: String) -> String {
        """
        {"bg":{"palette":"\(palette)","pattern":"\(pattern)"},"layouts":{"large":[
        {"id":"w","data":"counter","view":"\(ring)","x":0.24,"y":0.06,"w":0.52,"h":0.4,"text":"\(water)","goal":8},
        {"id":"p","data":"tracker","view":"boxes","x":0.05,"y":0.52,"w":0.9,"h":0.18},
        {"id":"h","data":"hijri","view":"text","x":0.05,"y":0.78,"w":0.9,"h":0.08}]}}
        """
      }
      return Data(#"{"success":true,"data":{"designs":[\#(design("night", "star", "ring")),\#(design("cream", "rosette", "button"))],"missing":["weather"]}}"#.utf8)
    }
  }
  var body: some View {
    StudioEditor(id: "preview-user", policy: StudioPolicy(ai: true), access: true, until: .distantFuture, exit: close, upgrade: {}, preview: mode, send: send)
      .studioNight()
  }
}
#endif

/// Plus ekranlarını taşıyan denetleyici.
final class PlusHost: UIHostingController<AnyView> {
  let tag: String
  var gone: ((PlusHost) -> Void)?
  private(set) var shown = false

  init(tag: String) {
    self.tag = tag
    super.init(rootView: AnyView(EmptyView()))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    shown = true
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed || presentingViewController == nil { gone?(self) }
  }
}

/// Sunulan ekranlar uygulamanın tema, dil, yön ve sahne durumunu kendiliğinden devralmaz.
private struct PlusRoot: View {
  let content: AnyView
  @State private var phase = UIApplication.shared.applicationState == .background ? ScenePhase.background : .active

  var body: some View {
    content
      .environment(\.tokens, ThemeStore.shared.tokens)
      .environment(\.layoutDirection, Localizer.shared.layoutDirection)
      .environment(\.locale, Localizer.shared.locale)
      // UIKit'ten sunulan denetleyiciye sahne durumu gelmez: çizim arka planda bununla durur.
      .environment(\.scenePhase, phase)
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in phase = .active }
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in phase = .inactive }
      .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in phase = .background }
  }
}

// MARK: - Erişim

extension AppControlStore {
  /// `/premium/plus-access` okuyan tek fonksiyon; `start` ücretsiz denemeyi başlatır.
  /// Ağ hatasında var olan erişime dokunulmaz.
  @discardableResult
  func fetchPlusAccess(start: Bool = false) async throws -> PlusAccess {
    guard !DebugLaunch.isIsolated, let id = AuthStore.shared.user?.id else { throw CancellationError() }
    struct Envelope: Decodable { let data: PlusAccess.Response }
    let raw = try await APIClient.shared.send(start ? "POST" : "GET", "/premium/plus-access", body: start ? .object([:]) : nil)
    let data = try JSONDecoder().decode(Envelope.self, from: raw).data
    guard AuthStore.shared.user?.id == id else { throw CancellationError() }
    return applyPlus(data, for: id)
  }

  /// Uygulama öndeyken: erişim tazelenir, süre dolunca kilitlenir.
  func watchPlus() async {
    while !Task.isCancelled {
      await StudioSync.refreshAccess()
      expirePlus()
      let left = plusAccess?.until.timeIntervalSinceNow ?? 0
      try? await Task.sleep(for: .seconds(left > 0 ? min(300, max(1, left)) : 300))
    }
  }
}

// MARK: - Kilit görünümü

/// Açık ekranda üyelik biterse yerine tek kilit kartı gelir; alttaki içerik (yazılan metin) korunur.
struct PlusGate<Content: View>: View {
  let feature: PlusFeature
  let content: () -> Content
  @State private var opened = false

  init(_ feature: PlusFeature, @ViewBuilder content: @escaping () -> Content) {
    self.feature = feature
    self.content = content
  }

  var body: some View {
    let locked = feature.locked
    ZStack {
      if !locked || opened {
        content().opacity(locked ? 0 : 1).allowsHitTesting(!locked).accessibilityHidden(locked)
      }
      if locked { PlusLockedCard(feature: feature) }
    }
    .onChange(of: locked, initial: true) { if !locked { opened = true } }
  }
}

struct PlusLockedCard: View {
  @Environment(\.tokens) private var tokens
  let feature: PlusFeature

  var body: some View {
    VStack(spacing: 12) {
      ZStack {
        LearnStar().fill(tokens.accentSoft)
        LearnStar().stroke(tokens.gold, lineWidth: 1.5)
        Ionicon("lock-closed-outline", size: 24, color: tokens.accent)
      }.frame(width: 68, height: 68)
      Text(feature.title).font(.system(size: 20, weight: .bold)).foregroundStyle(tokens.textPrimary)
      Text(t("plus.lockedBody")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary)
      AppButton(title: t("plusStore.unlock")) {
        Haptics.impact(.light)
        PlusFlow.shared.require(feature) {}
      }.padding(.top, 8)
    }
    .multilineTextAlignment(.center)
    .padding(24).frame(maxWidth: 420)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(tokens.canvas)
  }
}
