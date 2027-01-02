import SwiftUI

@main
struct SalahApp: App {
  @UIApplicationDelegateAdaptor(SalahApplicationDelegate.self) private var appDelegate
  @Environment(\.scenePhase) private var scenePhase

  init() {
    // Her store'dan ÖNCE: RN sürümünün verisi (ilçe, tema, dil, cache, kuyruk)
    // ilk açılışta yerel depoya kopyalanır.
    LegacyMigration.runIfNeeded()
    // Vakit saatleri seçilen yerin saat diliminde yorumlanır; ilk vakit hesabından önce sabitlenir.
    // Kayıtlı zone hemen kullanılır, ilçe listesini okuyan tam çözüm ilk kareden sonra (.task).
    LocationTimeZone.applyStored()
    #if DEBUG
    if DebugLaunch.sample { StorePreview.install() }
    #endif
  }

  var body: some Scene {
    WindowGroup {
      AppRoot()
        .task {
          guard !DebugLaunch.isIsolated else { return }
          // Kayıtlı zone tabloyla düzeldiyse (eski sürümün yanlış kaydı) bildirim ve alarmlar yeniden planlanır.
          if LocationTimeZone.apply() { LocationChanges.shared.nonce += 1 }
          _ = NetworkMonitor.shared
          WatchBridge.shared.activate()
          OfflineQueue.shared.onFlushed = { count in
            Toast.success(t("offline.synced", ["count": count]))
            Task { await GamificationStore.shared.fetchStats(force: true) }
            Task { await TrackerStore.shared.fetchTodayLogs() }
            Task { await InsightsStore.shared.fetchAll() }
            Task { await KazaStore.shared.fetch() }
          }
          await AuthStore.shared.hydrate()
          await DebugSession.run()
          Task { await WidgetSync.activate() }
          LiveActivityStarter.shared.listen()
          TimeFormatStore.shared.refresh()
          Task { await SyncStatus.shared.syncNow() }
          Task { await FastStore.shared.refresh() }
          Task { await LearnSync.shared.sync(.foreground) }
          Task { await DhikrSync.shared.sync(.open) }
          Task { await UserDataSync.shared.sync(.open) }
          Task { await LearnCatalogStore.shared.refreshIfDue(minInterval: 6 * 3600) }
          await AdhanPlayer.shared.activate()
          Task { await LocationTimeZone.resolveIfNeeded() }
          await NotificationOptIn.shared.refresh()
          // Önce alarmlar: tam vaktinde alarm olan vakitte bildirim atlanır.
          await AlarmStore.shared.sync()
          await NotificationStore.shared.reschedule()
        }
        .task(id: scenePhase) {
          if scenePhase == .active { await AppControlStore.shared.run() }
        }
        .onChange(of: scenePhase) { _, phase in
          if phase == .active {
            AppColorStore.shared.refresh()
            TimeFormatStore.shared.refresh()
            UsageStore.shared.record("app.open")
            DhikrStore.shared.reload()
            GoalsWidgetSync.publish()
            #if PRAYER_LOCK
            PrayerLockStore.shared.foreground()
            #endif
            Task { await UsageStore.shared.flush() }
            Task { await PresenceStore.shared.sync() }
          }
          if phase == .active, !DebugLaunch.isIsolated {
            Task { await NotificationOptIn.shared.refresh() }
            Task { await PushStore.shared.sync() }
            Task { await SyncStatus.shared.syncNow() }
            Task { await FastStore.shared.refresh() }
            Task { await AdhanPlayer.shared.activate() }
            Task { await WidgetSync.activate() }
            Task { await LiveActivityStarter.shared.send() }
            Task { await LocationWatch.check() }
            Task { await LearnSync.shared.sync(.foreground) }
            Task { await DhikrSync.shared.sync(.foreground) }
            Task { await UserDataSync.shared.sync(.foreground) }
            Task { await LearnCatalogStore.shared.refreshIfDue(minInterval: 6 * 3600) }
            Task {
              await AlarmStore.shared.sync()
              await NotificationStore.shared.reschedule()
            }
          } else if phase != .active {
            AdhanPlayer.shared.deactivate()
            if phase == .background {
              BackgroundRefresh.schedule()
              DhikrStore.shared.syncWidget()
              #if DEBUG
              PrayerLiveActivity.debugAlertOnBackground()
              #endif
              Task { await LearnSync.shared.flushForBackground() }
              Task { await DhikrSync.shared.flushForBackground() }
              Task { await UserDataSync.shared.flushForBackground() }
            }
          }
        }
        .onChange(of: AuthStore.shared.isAuthenticated) { _, authenticated in
          guard !DebugLaunch.isIsolated else { return }
          if !authenticated { DhikrSync.shared.reset() }
          guard authenticated else { return }
          Task { await DhikrSync.shared.sync(.open) }
          // Misafirken cihazda biriken Öğren ilerlemesi girişte hesaba eklenir.
          Task { await LearnSync.shared.sync(.change) }
          Task { await UserDataSync.shared.sync(.change) }
          Task { await SyncStatus.shared.syncNow() }
          Task { await FastStore.shared.refresh() }
          Task { await WidgetSync.activate() }
        }
        // Sunucu özelliği açınca (uzak ayar okununca) beklemeden eşitlenir.
        .onChange(of: AppControlStore.shared.supports("userData")) { _, on in
          if on && !DebugLaunch.isIsolated { Task { await UserDataSync.shared.sync(.change) } }
        }
        .onChange(of: AuthStore.shared.user?.id) {
          Task { await PushStore.shared.sync() }
        }
        .onChange(of: RamadanMode.shared.scheduleKey) {
          guard !DebugLaunch.isIsolated else { return }
          WidgetSync.ramadanChanged()
          AppColorStore.shared.refresh()
          Task { await NotificationStore.shared.reschedule(force: true) }
        }
        .onChange(of: LocationChanges.shared.nonce) {
          guard !DebugLaunch.isIsolated else { return }
          Task { await NotificationStore.shared.reschedule(force: true) }
          Task { await AdhanPlayer.shared.activate() }
          Task { await AlarmStore.shared.sync(force: true) }
        }
        .onChange(of: Localizer.shared.language) {
          Task { await PushStore.shared.sync() }
          Task { await WidgetSync.languageChanged() }
          Task { await LiveActivityStarter.shared.send() }
          Task { await NotificationStore.shared.reschedule(force: true) }
          // Alarm başlıkları ve düğme metinleri yeni dilde kurulsun.
          Task { await AlarmStore.shared.sync(force: true) }
        }
        .onChange(of: NotificationStore.shared.preferences.muteUntil) {
          if NotificationStore.shared.preferences.isMuted() { AdhanPlayer.shared.stop() }
        }
    }
    .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
      await BackgroundRefresh.run()
    }
  }
}

/// Tema, dil ve yön tüm ağaca buradan verilir; değişince her şey yeniden çizilir.
private struct AppRoot: View {
  /// Animasyonlu açılış yalnız soğuk açılışta bir kez (testlerde ve izole önizlemede yok).
  @State private var splash = !DebugLaunch.isIsolated || DebugLaunch.splashPreview

  @State private var invite: OrgJoinRequest?

  var body: some View {
    let theme = ThemeStore.shared
    let l10n = Localizer.shared
    ZStack {
      Group {
        if OnboardingStore.shared.done {
          RootView().transition(.opacity)
        } else {
          OnboardingView(animateScene: !splash).transition(.opacity)
        }
      }
      .allowsHitTesting(!splash)
      .accessibilityHidden(splash)
      if splash {
        SplashView { splash = false }
          .zIndex(1)
      }
    }
      .overlay(alignment: .bottom) {
        if !splash && OnboardingStore.shared.done { OfflineBanner() }
      }
      .onOpenURL { url in
        if let link = OrgLogic.parse(url: url) {
          OrganizationStore.shared.pendingLink = link
        } else {
          AppLinks.shared.request = url
        }
      }
      .onChange(of: OrganizationStore.shared.pendingLink) { _, _ in presentInvite() }
      .onChange(of: splash, initial: true) { _, _ in presentInvite() }
      .sheet(item: $invite) { request in
        Group {
          if AppControlStore.shared.isOn("organizations") {
            OrgJoinSheet(request: request) { membership in
              OrganizationStore.shared.update(membership)
              if OnboardingStore.shared.done {
                AppLinks.shared.request = URL(string: "salah://organizations")
              }
              invite = nil
            }
          } else {
            ModuleClosedView()
          }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(theme.tokens.surface)
        .presentationCornerRadius(24)
        .fullScreenCover(isPresented: Bindable(AuthFlow.shared).isPresented) { AuthFlowView() }
      }
      .fullScreenCover(isPresented: Binding(
        get: { invite == nil && AuthFlow.shared.isPresented },
        set: { if !$0 && invite == nil { AuthFlow.shared.dismiss() } }
      )) { AuthFlowView() }
      .environment(\.tokens, theme.tokens)
      .environment(\.layoutDirection, l10n.layoutDirection)
      .environment(\.locale, l10n.locale)
      .preferredColorScheme(theme.isDark ? .dark : .light)
      .onAppear {
        StatusBarStyle.apply()
        AppColorStore.shared.start()
      }
      .onChange(of: theme.isDark) { StatusBarStyle.apply() }
      // Açılış animasyonu sürerken ana sayfa turu başlamaz (altta mount olan ekranın çapaları hazır olsa bile).
      .onChange(of: splash, initial: true) { _, shown in
        if shown { TourStore.shared.block("splash") } else { TourStore.shared.unblock("splash") }
      }
  }
  private func presentInvite() {
    guard !splash, let link = OrganizationStore.shared.pendingLink else { return }
    OrganizationStore.shared.pendingLink = nil
    TourStore.shared.cancel()
    invite = OrgJoinRequest(slug: link.slug, code: link.code, fromLink: true)
  }
}
