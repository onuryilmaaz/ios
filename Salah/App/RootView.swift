import SwiftUI

/// Alt sekmeler. RN: navigation/UserNavigator.tsx (iOS'ta native UITabBar, SF Symbols).
/// Misafirler Ana Sayfa, Kur'an ve İbadet sekmelerini kullanabilir.
struct RootView: View {
  @Environment(\.tokens) private var tokens

  enum Tab: Hashable {
    case home, quran, learn, tracker, assistant

    var requiresAuthentication: Bool { self == .learn || self == .assistant }
  }

  @State private var tab: Tab = DebugLaunch.tab ?? .home
  @State private var debugShare = DebugLaunch.share
  @Environment(\.scenePhase) private var scenePhase
  /// Yılbaşından sonra (1 Ocak 10.00) girişli kullanıcıya bir kez kendiliğinden açılan yıl özeti.
  @State private var yearStory: Int?

  private func showsTab(_ item: Tab) -> Bool {
    guard !item.requiresAuthentication || AuthStore.shared.isAuthenticated || DebugLaunch.tab == item else { return false }
    switch item {
    case .learn: return AppControlStore.shared.isOn("learn")
    case .assistant: return AppControlStore.shared.isOn("assistant")
    default: return true
    }
  }

  private var canRequestReview: Bool {
    scenePhase == .active && tab == .home && HomeNavigation.shared.path.isEmpty &&
      yearStory == nil && TourStore.shared.tour == nil && !TourStore.shared.isBlocked() &&
      AlertCenter.shared.current == nil
  }

  var body: some View {
    tabs
    .overlay {
      if AppControlStore.shared.showsMaintenance, let m = AppControlStore.shared.maintenance { MaintenanceView(maintenance: m).ignoresSafeArea() }
    }
    .overlay {
      if let url = UpdateGate.shared.requiredStoreURL { UpdateRequiredView(storeURL: url).ignoresSafeArea() }
    }
    // Tur, sekme çubuğu dahil her şeyin üstünde: saydam tam ekran katman (kayarak değil, solarak açılır).
    .fullScreenCover(isPresented: Binding(get: { TourStore.shared.tour.map { !$0.inline } ?? false }, set: { _ in })) {
      TourOverlay()
        .presentationBackground(.clear)
        .environment(\.tokens, tokens)
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
        .environment(\.locale, Localizer.shared.locale)
    }
    .transaction(value: TourStore.shared.tour.map { !$0.inline } ?? false) { $0.disablesAnimations = true }
    .fullScreenCover(isPresented: Binding(get: { yearStory != nil }, set: { if !$0 { yearStory = nil } })) {
      YearSummaryView(year: yearStory)
        .environment(\.tokens, tokens)
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
        .environment(\.locale, Localizer.shared.locale)
    }
    .modifier(TourGate(yearStoryShown: yearStory != nil))
    .task(id: YearStoryTrigger(active: scenePhase == .active, signedIn: AuthStore.shared.isAuthenticated)) {
      if scenePhase == .active, AuthStore.shared.isAuthenticated { await SyncStatus.shared.syncNow() }
    }
    .task(id: canRequestReview) {
      guard canRequestReview else { return }
      try? await Task.sleep(for: .seconds(5))
      guard !Task.isCancelled, canRequestReview else { return }
      await StoreReview.homeVisited()
    }
    // Bildirim soruları ana sayfa boşken gelir (eski kullanıcıya "açalım mı?", yeni izinde ezan sesi).
    .task(id: NoticePromptTrigger(ready: canRequestReview, prompt: NotificationOptIn.shared.prompt)) {
      guard canRequestReview, NotificationOptIn.shared.prompt != nil else { return }
      try? await Task.sleep(for: .milliseconds(1500))
      guard !Task.isCancelled, canRequestReview else { return }
      NotificationOptIn.shared.present()
    }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("salah.find.tab"))) { note in
      if let next = note.object as? Tab { select(next) }
    }
    .task(id: scenePhase) {
      if scenePhase == .active { await NoticeHistory.shared.refresh() }
    }
    // Plus erişimi: öne gelişte tazelenir, süre dolunca kilitlenir.
    .task(id: PlusTrigger(active: scenePhase == .active, user: AuthStore.shared.user?.id)) {
      if scenePhase == .active { await AppControlStore.shared.watchPlus() }
    }
    .task(id: YearStoryTrigger(active: scenePhase == .active, signedIn: AuthStore.shared.isAuthenticated)) {
      guard scenePhase == .active, yearStory == nil, !PlusFeature.insights.locked, let year = await YearSummaryStore.shared.pendingStory() else { return }
      // Başka bir pencere (tur, giriş, uyarı, ezber oturumu gibi tam ekranlar) kapanınca açılır; en fazla ~20 sn beklenir.
      // Açılış animasyonu, bakım, güncelleme ve ezan katmanı da beklenir (TourStore.isBlocked).
      @MainActor func free() -> Bool { TourStore.shared.tour == nil && !TourStore.shared.isBlocked(ignoring: ["yearStory"]) && AlertCenter.shared.current == nil }
      for _ in 0..<80 {
        if Task.isCancelled { return }
        if free() { break }
        try? await Task.sleep(for: .milliseconds(500))
      }
      guard !Task.isCancelled, free() else { return }
      YearSummaryStore.shared.markStoryShown(year)
      yearStory = year
    }
    #if DEBUG
    .fullScreenCover(isPresented: Binding(get: { debugShare != nil }, set: { if !$0 { debugShare = nil } })) {
      DebugSharePreview(kind: debugShare ?? "").environment(\.tokens, tokens)
    }
    #endif
    .onAppear {
      if let route = DebugLaunch.auth { AuthFlow.shared.present(route) }
      #if DEBUG
      if let route = DebugLaunch.plusRoute { PlusFlow.shared.debugShow(route) }
      #endif
      if let path = DebugLaunch.homePath { HomeNavigation.shared.path = path }
      #if DEBUG
      switch UserDefaults.standard.string(forKey: "SalahDebugUpdate") {
      case "required": UpdateGate.shared.apply(.required(storeURL: UpdatePolicy.defaultStoreURL))
      case "optional":
        UpdateGate.shared.apply(.optional(version: "99.0.0", storeURL: UpdatePolicy.defaultStoreURL))
        UpdateGate.shared.presentPending()
      default: break
      }
      #endif
      #if DEBUG
      if let link = UserDefaults.standard.string(forKey: "SalahDebugURL"), let url = URL(string: link) {
        Task { try? await Task.sleep(for: .seconds(1)); open(url) }
      }
      #endif
      #if DEBUG
      if let section = DebugLaunch.notifications {
        NotificationStore.shared.preview(section)
        if section == "adhanModal" { AdhanPlayer.shared.preview() }
      }
      #endif
      if NotificationNavigation.shared.inspiration != nil { tab = .home }
      // Siri uygulamayı açarken bırakılan bağlantı (RootView henüz yokken `onChange` tetiklenmez).
      if let url = AppLinks.shared.request {
        AppLinks.shared.request = nil
        open(url)
      }
    }
    .onChange(of: AppLinks.shared.request) { _, url in
      guard let url else { return }
      AppLinks.shared.request = nil
      open(url)
    }
    // Ana sayfaya dönüş: ayarlardan ilçe değiştiyse gerçek konumla karşılaştırılır (30 dk sınırı seçimle sıfırlanır).
    .onChange(of: HomeNavigation.shared.path) { TourStore.shared.cancel() }
    .onChange(of: HomeNavigation.shared.path.isEmpty) { _, atRoot in
      if atRoot, tab == .home { Task { await LocationWatch.check() } }
    }
    .onChange(of: tab) { _, next in
      if let entry = Directory.tabs.first(where: { $0.1 == next }), !next.requiresAuthentication || AuthStore.shared.isAuthenticated {
        Directory.record("tabs." + entry.0)
      }
      TourStore.shared.cancel()
      if next == .home, HomeNavigation.shared.path.isEmpty { Task { await LocationWatch.check() } }
      if next == .learn { Task { await LearnSync.shared.sync(.open) } }
    }
    .onChange(of: showsTab(tab), initial: true) { _, visible in
      if !visible { tab = .home }
    }
    .onChange(of: NotificationNavigation.shared.homeRequest) {
      TourStore.shared.cancel()
      tab = .home
    }
    .onChange(of: AuthStore.shared.user) { OzelGunStore.shared.syncAccount() }
    .onChange(of: AuthStore.shared.user?.id) { PlusFlow.shared.accountChanged() }
    .onChange(of: AuthStore.shared.isAuthenticated) { _, authed in
      TourStore.shared.cancel()
      // Oturum kapanınca giriş isteyen sekmede kalınmaz.
      if !authed, tab.requiresAuthentication { tab = .home }
      if !authed { QuranAudioPlayer.shared.stop() }
      if !authed { HomeNavigation.shared.path.removeAll() }
    }
  }

  private var tabs: some View {
    TabView(selection: Binding(get: { tab }, set: { select($0) })) {
      HomeView()
        .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .home { listeningBar } }
        .tabItem { Label(t("tabs.home"), systemImage: "house.fill") }
        .tag(Tab.home)
      ModuleGated("quran") { SurahBrowserView() }.readableScreen()
        .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .quran { listeningBar } }
        .tabItem { Label(t("tabs.quran"), systemImage: "book.fill") }
        .tag(Tab.quran)
      if showsTab(.learn) {
        PlusGate(.academy) { LearnTabView() }.readableScreen()
        .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .learn { listeningBar } }
          .tabItem { Label(t("tabs.learn"), systemImage: "graduationcap.fill") }
          .tag(Tab.learn)
      }
      ModuleGated("tracker") { TrackerView() }.readableScreen()
        .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .tracker { listeningBar } }
        .tabItem { Label(t("tabs.tracker"), systemImage: "chart.bar.fill") }
        .tag(Tab.tracker)
      if showsTab(.assistant) {
        PlusGate(.assistant) { AssistantView() }.readableScreen()
          .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .assistant { listeningBar } }
          .tabItem { Label(t("tabs.assistant"), systemImage: "sparkles") }
          .tag(Tab.assistant)
      }
    }
    // RN: aktif #1f7356 / koyu #2e8a6a
    .tint(tabTint)
    .toolbarBackground(tokens.surface, for: .tabBar)
    .toolbarBackground(.visible, for: .tabBar)
  }

  @ViewBuilder private var listeningBar: some View {
    let audio = QuranAudioPlayer.shared
    let nav = QuranNavigation.shared
    if !audio.title.isEmpty, audio.onFinish == nil, audio.verses.indices.contains(audio.activeIndex),
       AppControlStore.shared.isOn("quran"), audio.state != .idle {
      let verse = audio.verses[audio.activeIndex]
      let here = tab == .quran && nav.path.last.map { if case .surah = $0 { return true }; return false } == true
      if !here {
        HStack(spacing: 4) {
          Button {
            if audio.playlistID != nil {
              if nav.path.last != .library(.playlists) { nav.path.append(.library(.playlists)) }
              select(.quran)
            } else if case .surah(let id, _) = nav.path.last, id == verse.surah_id { select(.quran) }
            else { nav.path.append(.surah(verse.surah_id, verse.verse_number)); select(.quran) }
          } label: {
            HStack(spacing: 10) {
              Ionicon("book-outline", size: 20, color: tokens.accent)
              VStack(alignment: .leading, spacing: 2) {
                Text(audio.playlistID == nil ? audio.title : audio.title + " · " + String(verse.surah_id)).font(.subheadline.bold()).foregroundStyle(tokens.textPrimary).lineLimit(1)
                Text(t("surah.nthVerse", ["n": verse.verse_number])).font(.caption).foregroundStyle(tokens.textSecondary)
              }
              Spacer()
            }.frame(minHeight: 44).contentShape(.rect)
          }
          let playing = audio.state == .playing
          Button { audio.toggle() } label: {
            Ionicon(playing ? "pause" : "play", size: 18, color: tokens.onAccent)
              .frame(width: 36, height: 36).background(tokens.accent, in: .circle).frame(width: 44, height: 44)
          }.disabled(audio.state == .loading).accessibilityLabel(t(playing ? "surah.pause" : "surah.play"))
          Button { audio.repeatMode = .off; audio.stop() } label: {
            Ionicon("close", size: 20, color: tokens.textSecondary).frame(width: 44, height: 44).contentShape(.rect)
          }.accessibilityLabel(t("listen.stop"))
        }.buttonStyle(PressableStyle()).padding(.leading, 16).padding(4).appPanel(tokens)
          .padding(.horizontal, 12).padding(.vertical, 4)
      }
    }
  }

  private var tabTint: Color { tokens.style != nil ? tokens.accent : (tokens.isDark ? Accent.s500 : Accent.s600) }

  /// Kilitli sekmede seçim değişmeden paywall açılır; üyelik gelince sekmeye geçilir ve `then` çalışır.
  private func select(_ next: Tab, then: (() -> Void)? = nil) {
    guard next != tab else { then?(); return }
    Haptics.impact(.light)
    if next.requiresAuthentication, !AuthStore.shared.isAuthenticated {
      UsageStore.shared.record("auth.wall.\(next)")
      AuthFlow.shared.present()
      return
    }
    guard showsTab(next) else { return }
    let feature: PlusFeature? = next == .learn ? .academy : next == .assistant ? .assistant : nil
    if let feature, feature.locked {
      PlusFlow.shared.require(feature) { select(next, then: then) }
      return
    }
    tab = next
    UsageStore.shared.record("tab.\(next)")
    then?()
  }

  private func open(_ url: URL) {
    guard let target = AppLinks.target(for: url) else { return }
    // Derin bağlantı ekranı değiştirir: sürmekte olan tur çapasını kaybeder.
    TourStore.shared.cancel()
    switch target {
    case .home(let route):
      tab = .home
      HomeNavigation.shared.path = route.map { [$0] } ?? []
    case .tracker(let form, let insights):
      AppLinks.shared.pendingForm = form
      AppLinks.shared.pendingInsights = insights && AuthStore.shared.isAuthenticated
      if tab != .tracker { select(.tracker) }
    case .mushaf:
      if tab != .quran { select(.quran) }
      let store = QuranReadingStore.shared
      QuranNavigation.shared.openMushaf(store.mushafMark?.page ?? store.mushafPage ?? 1)
    case .hifz:
      if tab != .quran { select(.quran) }
      QuranNavigation.shared.path = [.hifz]
    case .surah(let id, let verse):
      if tab != .quran { select(.quran) }
      QuranNavigation.shared.path = [.surah(id, verse)]
    case .learn(let section):
      guard AppControlStore.shared.isOn("learn") else { return }
      select(.learn) { LearnNavigation.shared.path = section.map { [LearnRoute.section($0)] } ?? [] }
    case .plus:
      PlusFlow.shared.openMembership()
    }
  }

}

/// Yalnız Debug: ekran görüntüsü/doğrulama için açılış argümanları.
///   -SalahDebugTab tracker      → giriş duvarını atlayıp sekmeyi açar
///   -SalahDebugForm quran       → İbadet kayıt formunu açar
///   -SalahDebugDay 2026-11-10   → İbadet Defteri'nde o günün sayfasını açar
///   -SalahDebugLearnAudioStrip ask|downloading|failed|ready → Öğren ders ekranındaki ses şeridini zorlar (indirme yapılmaz)
///   -SalahDebugLearnPlan letters|vowels|joining|surahs|tajweed|fluent [-SalahDebugLearnPlanDone N] → Öğren planını bellekte ayarlar
///   -SalahDebugRoute learn-course|learn-onboarding|learn-plan-ready|learn-check → aşama ayrıntısı / başlangıç akışı
enum DebugLaunch {
  /// Görsel kontroller ve test host'u canlı backend'e istek göndermez.
  static var isIsolated: Bool {
    #if DEBUG
      let env = ProcessInfo.processInfo.environment
      return env["SALAH_TEST_ISOLATED"] == "1" || UserDefaults.standard.bool(forKey: "SalahDebugOffline") || splashPreview || adminPreview || notifications != nil || (quran != nil && quran != "mushafLive") || qibla != nil || calendar != nil || ozelGun != nil || sample
        || plusState != nil || plusRoute != nil
        || env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
        || NSClassFromString("XCTestCase") != nil
    #else
      return false
    #endif
  }

  /// -SalahDebugPlus locked|member|trial: örnek Plus ayarı ve erişimi (izole).
  static var plusState: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugPlus")
    #else
      return nil
    #endif
  }

  /// -SalahDebugRoute plus-paywall[:özellik]|plus-won|plus-member|plus-trial.
  static var plusRoute: String? {
    #if DEBUG
      guard let value = UserDefaults.standard.string(forKey: "SalahDebugRoute"), value.hasPrefix("plus-") else { return nil }
      return value
    #else
      return nil
    #endif
  }

  /// Mağaza görseli örnek oturumu (StorePreview); izole çalışır.
  static var sample: Bool {
    #if DEBUG
      return UserDefaults.standard.bool(forKey: "SalahDebugSample")
    #else
      return false
    #endif
  }

  static var splashPreview: Bool {
    #if DEBUG
    UserDefaults.standard.bool(forKey: "SalahDebugSplash") || splashFrame != nil || splashReduceMotion
    #else
    false
    #endif
  }

  static var splashFrame: String? {
    #if DEBUG
    let frame = UserDefaults.standard.string(forKey: "SalahDebugSplashFrame")
    return frame == "start" || frame == "brand" ? frame : nil
    #else
    nil
    #endif
  }

  static var splashReduceMotion: Bool {
    #if DEBUG
    UserDefaults.standard.bool(forKey: "SalahDebugReduceMotion")
    #else
    false
    #endif
  }

  static var adminPreview: Bool {
    #if DEBUG
    UserDefaults.standard.bool(forKey: "SalahDebugAdmin")
    #else
    false
    #endif
  }

  /// -SalahDebugShare streak|recap|cuma|yil|bayram|kandil → paylaşım görselini örnek veriyle açar.
  static var share: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugShare")
    #else
      return nil
    #endif
  }

  /// -SalahDebugRamadan upcoming|day|last → kurgusal Ramazan penceresiyle kart ve imsakiye (ağsız).
  static var ramadan: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugRamadan")
    #else
      return nil
    #endif
  }

  static var notifications: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugNotifications")
    #else
      return nil
    #endif
  }

  /// -SalahDebugTopics grid|detail|saved [-SalahDebugTopic sabir]: Konular ekranı (canlı ayet servisi, izole değil).
  static var topics: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugTopics")
    #else
    return nil
    #endif
  }
  /// -SalahDebugWallpaper verse|dua|esma [-SalahDebugDesign orman|gece|kagit|sade]: Duvar kağıdı ekranı (ana sayfa).
  static var wallpaper: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugWallpaper")
    #else
    return nil
    #endif
  }
  /// -SalahDebugGreetings list|edit [-SalahDebugGreetingKind kandil] [-SalahDebugDesign ...]: Tebrik kartları (ana sayfa).
  static var greetings: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugGreetings")
    #else
    return nil
    #endif
  }
  static var greetingKind: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugGreetingKind")
    #else
    return nil
    #endif
  }
  static var design: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugDesign")
    #else
    return nil
    #endif
  }
  /// Ağsız izole oturumda ekran görüntüsü için açık quran.com yedeğinin kullanılacağı debug açılışları.
  static var openQuranFallback: Bool {
    topics != nil || wallpaper != nil || stories != nil || daily || learn == "learn-demo" || learn?.hasPrefix("learn-tajweed") == true || learn?.hasPrefix("learn-words") == true || learn?.hasPrefix("learn-recite") == true || UserDefaults.standard.string(forKey: "SalahDebugRoute")?.hasPrefix("zikirler") == true
  }
  /// -SalahDebugStories list|detail [-SalahDebugStory yusuf] [-SalahDebugStorySection 2]: Kıssalar (ana sayfa).
  static var stories: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugStories")
    #else
    return nil
    #endif
  }
  static var storyID: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugStory")
    #else
    return nil
    #endif
  }
  static var storySection: Int? {
    #if DEBUG
    return UserDefaults.standard.object(forKey: "SalahDebugStorySection").map { _ in UserDefaults.standard.integer(forKey: "SalahDebugStorySection") }
    #else
    return nil
    #endif
  }
  /// -SalahDebugDaily YES: Günün okuması (ana sayfa).
  static var daily: Bool {
    #if DEBUG
    return UserDefaults.standard.bool(forKey: "SalahDebugDaily")
    #else
    return false
    #endif
  }
  static var topicID: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugTopic")
    #else
    return nil
    #endif
  }

  static var quran: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugQuran")
    #else
    return nil
    #endif
  }
  /// Mağaza çekimi: açılışta bu tur çapasına kaydırır (`-SalahDebugScroll tracker.insights`).
  static var scroll: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugScroll")
    #else
    return nil
    #endif
  }
  /// Mağaza çekimi: ana sayfa kart sırası, virgülle (`-SalahDebugHomeLayout dayRing,prayerTracker`); kalanlar gizlenir.
  static var homeLayout: [String]? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugHomeLayout")?.split(separator: ",").map(String.init)
    #else
    return nil
    #endif
  }
  static var qiblaCamera: Bool {
    #if DEBUG
    return UserDefaults.standard.bool(forKey: "SalahDebugQiblaCamera")
    #else
    return false
    #endif
  }
  static var qibla: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugQibla")
    #else
    return nil
    #endif
  }
  static var calendar: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugCalendar")
    #else
    return nil
    #endif
  }
  static var ozelGun: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugOzelGun")
    #else
    return nil
    #endif
  }
  /// Grup hatmi ve zekât ekranlarında alt sayfa/sekme: -SalahDebugSheet join|create|free|mine|fitre|fidye|filled
  static var sheet: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugSheet")
    #else
    return nil
    #endif
  }

  /// Mushaf açıldıktan 3 sn sonra bir sayfa ileri çevirir (ekran kaydıyla yön denetimi): `-SalahDebugMushafAutoTurn YES`.
  static var mushafAutoTurn: Bool {
    #if DEBUG
      UserDefaults.standard.bool(forKey: "SalahDebugMushafAutoTurn")
    #else
      false
    #endif
  }
  static var mushafPage: Int? {
    #if DEBUG
    return UserDefaults.standard.object(forKey: "SalahDebugMushafPage").map { _ in UserDefaults.standard.integer(forKey: "SalahDebugMushafPage") }
    #else
    return nil
    #endif
  }

  /// -SalahDebugRoute learn|learn-onboarding|learn-demo|learn-credits: Öğren sekmesinde Kur'an Öğren ekranları.
  static var learn: String? {
    #if DEBUG
      guard let value = UserDefaults.standard.string(forKey: "SalahDebugRoute"), value == "learn" || value.hasPrefix("learn-") else { return nil }
      return value
    #else
      return nil
    #endif
  }

  static var tab: RootView.Tab? {
    #if DEBUG
      if learn != nil { return .learn }
      switch UserDefaults.standard.string(forKey: "SalahDebugTab") {
      case "quran": return .quran
      case "learn": return .learn
      case "tracker": return .tracker
      case "assistant": return .assistant
      default: return nil
      }
    #else
      return nil
    #endif
  }

  ///   -SalahDebugAuth welcome|login|register|otp|forgot|reset → giriş akışını açar
  static var auth: AuthFlow.Route?? {
    #if DEBUG
      switch UserDefaults.standard.string(forKey: "SalahDebugAuth") {
      case "welcome": return .some(nil)
      case "login": return .login
      case "register": return .register
      case "otp": return .otp(email: "ornek@email.com", password: nil)
      case "forgot": return .forgot
      case "reset": return .reset(email: "ornek@email.com")
      default: return nil
      }
    #else
      return nil
    #endif
  }

  /// Ana sayfa yığınında debug ile açılan ekranlar: Konular, Kıssalar, Duvar kağıdı, Tebrik, Günün okuması ve `route`.
  static var homePath: [HomeRoute]? {
    #if DEBUG
    if let mode = topics {
      switch mode {
      case "detail": return [.topics, .topic(topicID ?? "sabir")]
      case "saved": return [.topics, .topicsSaved]
      default: return [.topics]
      }
    }
    if let mode = stories { return mode == "detail" ? [.stories, .story(storyID ?? "yusuf")] : [.stories] }
    if daily { return [.dailyReading] }
    if wallpaper != nil { return [.wallpaper(wallpaper == "verse" ? TopicCatalog.all.first?.verses.first : nil)] }
    if greetings != nil { return [.greetings] }
    #endif
    return route.map { [$0] }
  }

  ///   -SalahDebugRoute settings|settings-location|settings-prayer|settings-reminders|settings-look|profile|account|location|orgs|org:<id>|orglook → Ana sayfa yığınında ekranı açar
  static var route: HomeRoute? {
    #if DEBUG
      switch UserDefaults.standard.string(forKey: "SalahDebugRoute") {
      case "settings": return .settings
      case "settings-location": return .settingsLocation
      case "settings-prayer": return .settingsPrayerNotifications
      case "settings-reminders": return .settingsReminders
      case "settings-look": return .settingsAppearance
      case "orgs": return .organizations
      case "orglook": return .orgAppearance(OrganizationStore.shared.active?.org.id ?? "")
      case let r? where r.hasPrefix("org:"): return .organization(String(r.dropFirst(4)))
      case "imsakiye": return .imsakiye
      case "hatim": return .hatimPlan
      case "oruc": return .fastJournal
      case "fasting": return .fasting
      case "zekat": return .zakat
      case "gruplar": return .hatimGroups
      case "grup": return .hatimGroup("sample")
      case "profile": return .profile
      case "account": return .account
      case "location": return .location
      case "password": return .changePassword
      case "qibla": return .qibla
      case "yil": return .yearSummary
      case "layout": return .layout
      case "calendar": return .calendar
      case "ozelGun": return .ozelGun
      case "dua": return .dua
      case "greetings": return .greetings
      case "defter": return .duaJournal
      case "esma": return .esma
      case "daily": return .dailyReading
      case "hutbe": return .hutbe
      case "history": return .history
      case "kaza": return .kaza
      case "dhikr": return .dhikr
      case "zikirler": return .ezkar(.morning)
      case "zikirler-aksam": return .ezkar(.evening)
      case "circles": return .circles
      case "admin": return .admin
      case "adminUsers": return .adminUsers
      case "adminDetail": return .adminUser("preview-user")
      case "adminRoles": return .adminRoles
      case "adminGroupReports": return .adminGroupReports
      case "adminNotifications": return .adminNotifications
      case "adminSelf": return .adminUser(AuthStore.shared.user?.id ?? "")
      case "alarms": return .alarms
      #if PRAYER_LOCK
      case "prayerLock": return .prayerLock
      #endif
      default: return nil
      }
    #else
      return nil
    #endif
  }

  ///   -SalahDebugDua category|detail|share → Dua ekranında sayfayı açar (rota `dua`)
  static var dua: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugDua")
    #else
      return nil
    #endif
  }

  ///   -SalahDebugEsma detail|share → Esmaül Hüsna penceresini açar (rota `esma`)
  static var esma: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugEsma")
    #else
      return nil
    #endif
  }

  static var form: ActivityType? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugForm").flatMap(ActivityType.init(rawValue:))
    #else
      return nil
    #endif
  }
  ///   -SalahDebugDay 2026-11-10 → İbadet Defteri'nde o günün sayfasını açar
  static var day: Date? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugDay").flatMap(parseLocalDate)
    #else
      return nil
    #endif
  }
}

#if DEBUG
  /// Paylaşım görsellerinin örnek veriyle önizlemesi (yalnız Debug).
  private struct DebugSharePreview: View {
    let kind: String

    var body: some View {
      let names = Localizer.shared.list("common.weekdaysShort")
      switch kind {
      case "streak":
        StreakShareSheet(
          streak: 42, longest: 57,
          week: [5, 5, 3, 5, 5, 0, 2].enumerated().map { i, n in WeekDay(label: names.indices.contains(i) ? names[i] : "", isToday: i == 6, count: n) })
      case "recap":
        RecapShareSheet(
          recap: .init(
            period: "week", from: "2026-10-12", to: "2026-10-18", days: 7, prayers: 31, possiblePrayers: 35, kaza: 2, perfectDays: 5,
            byPrayerTime: ["fajr": 5, "dhuhr": 7, "asr": 7, "maghrib": 7, "isha": 5], quranPages: 24, activities: [:], currentStreak: 12, highestStreak: 30),
          range: "12 - 18")
      case "cuma":
        GreetingShareSheet(kind: .cuma, dateText: GreetingKind.dateText(Date()))
      case "yil":
        YearSummaryShareSheet(year: 2026)
      default:
        let k = GreetingKind(rawValue: kind) ?? .bayram
        GreetingShareSheet(kind: k, dayName: t(k == .kandil ? "religiousDays.berat" : "religiousDays.ramazan_bayram_1"), dateText: GreetingKind.dateText(Date()))
      }
    }
  }
#endif

private struct PlusTrigger: Equatable {
  let active: Bool
  let user: String?
}

private struct YearStoryTrigger: Equatable {
  let active: Bool
  let signedIn: Bool
}

private struct NoticePromptTrigger: Equatable { let ready: Bool; let prompt: NotificationOptIn.Prompt? }

/// Turu engelleyen yüzeyleri TourStore'a bildirir (yıl özeti) ve dış yüzeyler (bakım, güncelleme, ezan) açılınca sürmekte olan turu iptal eder.
private struct TourGate: ViewModifier {
  let yearStoryShown: Bool

  func body(content: Content) -> some View {
    content
      .onChange(of: yearStoryShown, initial: true) { _, shown in
        if shown { TourStore.shared.block("yearStory") } else { TourStore.shared.unblock("yearStory") }
      }
      .onChange(of: TourStore.externalBlocked) { _, blocked in
        if blocked { TourStore.shared.cancel() }
      }
  }
}
