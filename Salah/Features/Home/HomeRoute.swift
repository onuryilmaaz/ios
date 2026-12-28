import SwiftUI

/// Ana sayfa yığınının ekranları. RN: navigation/types.ts `HomeStackParamList`.
enum HomeRoute: Hashable {
  case layout
  case qibla
  case location
  case travel
  case dua
  case duaJournal
  case calendar
  case history
  case esma
  case dailyReading
  case greetings
  case alarms
  case hutbe
  case profile
  case settings
  case settingsLocation
  case settingsPrayerNotifications
  case settingsReminders
  case settingsAppearance
  case liveActivityTest
  case changePassword
  case changeEmail
  case account
  case ozelGun
  case admin
  case panelWeb(String?, community: Bool = false, archive: Bool = false)
  case adminUsers
  case adminUsersFiltered(org: String, title: String)
  case adminUser(String)
  case adminRoles
  case adminGroupReports
  case adminNotifications
  case imsakiye
  case hatimPlan
  case fastJournal
  case fasting
  case zakat
  case hatimGroups
  case hatimGroup(String)
  case kaza
  case dhikr
  /// Sabah ve akşam zikirleri; oturum derin bağlantıdan gelir.
  case ezkar(EzkarSession?)
  case topics
  case topic(String)
  case topicsSaved
  case wallpaper(TopicRef?)
  case stories
  case story(String)
  case circles
  case circle(String)
  case yearSummary
  case organizations
  case organization(String)
  case orgActivity(String, OrgLogic.ActivityTarget)
  case orgAppearance(String)
  case organizationInvites(OrgModels.Summary)
  case organizationPending(OrgModels.Summary)
  case organizationLearners(OrgModels.Summary)
  case memberArea(String)
  case memberItem(String, String)
  case memberNotices(String)
  case memberCard(String)
  case memberPrefs(String)
  case memberFeedback(String)
  #if PRAYER_LOCK
  case prayerLock
  #endif

  /// Panelden kapatılabilen ekranın modülü.
  var module: String? {
    switch self {
    case .qibla: "qibla"
    case .dua, .duaJournal: "dua"
    case .esma: "esma"
    case .calendar: "calendar"
    case .hutbe: "hutbe"
    case .alarms: "alarms"
    case .imsakiye, .fastJournal: "ramadan"
    case .fasting: "fasting"
    case .zakat: "zakat"
    case .hatimPlan: "hatim_plan"
    case .hatimGroups, .hatimGroup: "hatim_groups"
    case .kaza: "kaza"
    case .dhikr: "dhikr"
    case .ezkar: "ezkar"
    case .circles, .circle: "streak_circles"
    case .organizations, .organization, .orgActivity, .orgAppearance, .organizationInvites, .organizationPending, .organizationLearners,
      .memberArea, .memberItem, .memberNotices, .memberCard, .memberPrefs, .memberFeedback: "organizations"
    case .panelWeb(let organizationId, _, _): organizationId == nil ? nil : "organizations"
    case .dailyReading: "daily_reading"
    case .greetings: "greetings"
    case .topics, .topic, .topicsSaved: "topics"
    case .wallpaper: "wallpapers"
    case .stories, .story: "stories"
    #if PRAYER_LOCK
    case .prayerLock: "prayer_lock"
    #endif
    default: nil
    }
  }

  @ViewBuilder
  var destination: some View {
    if let module, !AppControlStore.shared.isOn(module) || (self == .kaza && !AppControlStore.shared.supports("kaza"))
      || (module == "streak_circles" && !AppControlStore.shared.supports("streakCircles"))
      || (module == "organizations" && !OrganizationAPI.available) {
      ModuleClosedView().readableScreen()
    } else if self == .yearSummary && !YearSummaryStore.available {
      ModuleClosedView().readableScreen()
    } else if fullBleed {
      screen
    } else {
      screen.readableScreen()
    }
  }

  /// Kenara kadar kendi renginde çizilen ekranlar geniş ekranda sütuna alınmaz.
  private var fullBleed: Bool {
    switch self {
    case .qibla, .yearSummary, .fastJournal, .panelWeb: true
    default: false
    }
  }

  @ViewBuilder
  private var screen: some View {
    switch self {
    case .layout: HomeLayoutView()
    case .dua: DuaView()
    case .duaJournal: DuaJournalView()
    case .esma: EsmaulHusnaView()
    case .dailyReading: DailyReadingView(embedded: true)
    case .greetings: GreetingsView()
    case .topics: TopicsView()
    case .topic(let id): TopicDetailView(topicID: id)
    case .topicsSaved: TopicDetailView(topicID: nil)
    case .wallpaper(let ref): WallpaperView(seed: ref)
    case .stories: StoriesView()
    case .story(let id): StoryDetailView(storyID: id)
    case .hutbe: HutbeView()
    case .alarms: AlarmsView()
    case .profile: ProfileView()
    case .settings: SettingsView()
    case .settingsLocation: SettingsView(page: .location)
    case .settingsPrayerNotifications: SettingsView(page: .prayer)
    case .settingsReminders: SettingsView(page: .reminders)
    case .settingsAppearance: SettingsView(page: .appearance)
    case .liveActivityTest: LiveActivityTestView()
    case .changePassword: ChangePasswordView()
    case .changeEmail: ChangeEmailView()
    case .account: AccountView()
    case .location: LocationSelectionView()
    case .travel: LocationSelectionView(travel: true)
    case .qibla: QiblaFinderView()
    case .calendar: HijriCalendarView()
    case .ozelGun: OzelGunView()
    case .history: PrayerHistoryView()
    case .admin: AdminDashboardView()
    case .panelWeb(let organizationId, let community, let archive): PanelWebScreen(organizationId: organizationId, community: community, archive: archive)
    case .adminUsers: AdminUsersView()
    case .adminUsersFiltered(let org, let title): AdminUsersView(org: org, title: title)
    case .adminUser(let id): AdminUserDetailView(userId: id)
    case .adminRoles: AdminRolesView()
    case .adminGroupReports: AdminGroupReportsView()
    case .adminNotifications: AdminNotificationsView()
    case .imsakiye: ImsakiyeView()
    case .hatimPlan: HatimPlanView()
    case .fastJournal: FastJournalView()
    case .fasting: FastingView()
    case .zakat: ZakatView()
    case .hatimGroups: HatimGroupsView()
    case .hatimGroup(let id): HatimGroupView(id: id)
    case .kaza: KazaView()
    case .dhikr: DhikrView()
    case .ezkar(let session): EzkarView(initial: session)
    case .circles: StreakCirclesView()
    case .circle(let id): StreakCircleView(id: id)
    case .yearSummary: YearSummaryView()
    case .organizations: OrganizationsView()
    case .organization(let id): OrganizationView(id: id)
    case .orgActivity(let id, let activity): OrganizationView(id: id, activity: activity)
    case .orgAppearance(let id): OrgAppearanceView(id: id)
    case .organizationInvites(let org): OrgInvitesView(org: org)
    case .organizationPending(let org): OrgPendingView(org: org)
    case .organizationLearners(let org): OrgLearnersView(org: org)
    case .memberArea(let org): MemberAreaListView(orgId: org)
    case .memberItem(let org, let item): MemberItemDetailView(orgId: org, itemId: item)
    case .memberNotices(let org): MemberNoticesView(orgId: org)
    case .memberCard(let org): MemberCardView(orgId: org)
    case .memberPrefs(let org): MemberPrefsView(orgId: org)
    case .memberFeedback(let org): MemberFeedbackView(orgId: org)
    #if PRAYER_LOCK
    case .prayerLock: PrayerLockView()
    #endif
    }
  }
}
