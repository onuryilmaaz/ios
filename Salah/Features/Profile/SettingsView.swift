import SwiftUI

/// Uygulama ayarları: ana menü ve alt sayfalar (konum, namaz bildirimleri, hatırlatmalar, görünüm).
/// RN: screens/user/SettingsScreen.tsx
struct SettingsView: View {
  enum Page { case home, location, prayer, reminders, appearance }

  var page: Page = .home

  @Environment(\.tokens) var tokens
  @Environment(\.openURL) private var openURL
  @State var requestingNotifications = false
  @State private var detecting = false
  @State private var exporting = false
  @State private var legal: LegalSheet.Doc?
  @State private var shareURL: URL?
  @State private var history = DebugLaunch.notifications == "history"
  @State private var downloads = false
  @State private var choosingLanguage = false

  private var title: String {
    switch page {
    case .home: t("settings.title")
    case .location: t("settings.location.section")
    case .prayer: t("settings.pages.prayer")
    case .reminders: t("settings.pages.reminders")
    case .appearance: t("settings.groups.appearance")
    }
  }

  var body: some View {
    let _ = LocationChanges.shared.nonce
    VStack(spacing: 0) {
      StandardHeader(title: title)
      ScrollViewReader { proxy in
       ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          switch page {
          case .home: homeSections
          case .location: locationSections
          case .prayer: prayerNotificationSections
          case .reminders: reminderSections
          case .appearance: appearanceSections
          }
        }
        .padding(16)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
      .tourScroll(proxy, top: nil)
       .task {
         if let target = DebugLaunch.notifications {
           try? await Task.sleep(for: .milliseconds(200))
           proxy.scrollTo(target, anchor: .top)
         }
       }
      }
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    // Ana menü ilk açıldığında bir kez (giriş isteyen ekran; alt sayfalar açıkken başlamaz).
    .task(id: TourStore.shared.replayNonce) {
      guard page == .home, AuthStore.shared.isAuthenticated else { return }
      await TourStore.shared.startIfNeeded(.settings) {
        TourStore.shared.anchors["settings.general"] != nil && HomeNavigation.shared.path.last == .settings
          && legal == nil && !history && !downloads && !choosingLanguage && shareURL == nil
      }
    }
    .task(id: AuthStore.shared.user) { if page == .home, DebugLaunch.ozelGun == nil { await OzelGunStore.shared.fetch() } }
    .sheet(item: $legal) { doc in
      LegalSheet(initial: doc).environment(\.tokens, tokens)
    }
    .sheet(isPresented: $history) { NoticeHistorySheet().presentationDetents([.large]).presentationDragIndicator(.visible) }
    .sheet(isPresented: $downloads) {
      QuranDownloadsView().environment(\.tokens, tokens).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $choosingLanguage) {
      LanguagePickerSheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .sheet(item: $shareURL) { url in
      ShareSheet(items: [url]).presentationDetents([.medium, .large])
    }
  }

  // MARK: - Ana menü

  @ViewBuilder
  private var homeSections: some View {
    let l10n = Localizer.shared
    let showOzelGun = OzelGunStore.shared.gender == "kadin" || OzelGunStore.shared.isActive
    let showOrgs = OrganizationStore.shared.enabled
    let alarmsOn = AlarmStore.shared.supported && AppControlStore.shared.isOn("alarms")

    SectionLabel(t("settings.groups.general"), decorated: false).padding(.leading, 10.5)
    group(anchor: "settings.general") {
      row(
        "location-outline", t("settings.location.section"),
        sub: locationText,
        chevron: true, last: false
      ) {
        HomeNavigation.shared.path.append(.settingsLocation)
      }
      let current = l10n.language.nativeName
      row(
        "language-outline", t("settings.language.title"),
        sub: l10n.preference == .system ? "\(t("settings.language.system")) (\(current))" : current,
        chevron: true, last: false
      ) { chooseLanguage() }
      row("time-outline", t("settings.timeFormat.title"), sub: t("settings.timeFormat.\(TimeFormatStore.shared.preference.rawValue)"), chevron: true,
          last: !showOzelGun && !showOrgs) { chooseTimeFormat() }
      if showOzelGun {
        row("heart-outline", t("settings.personal.ozelGun"), sub: t(OzelGunStore.shared.isActive ? "settings.personal.ozelGunActive" : "settings.personal.ozelGunSub"), chevron: true, last: !showOrgs) {
          HomeNavigation.shared.path.append(.ozelGun)
        }
      }
      if showOrgs {
        row(
          "business-outline", t("orgs.title"),
          sub: OrganizationStore.shared.current?.org.name ?? t("orgs.settingsSub"), chevron: true, last: true
        ) {
          HomeNavigation.shared.path.append(.organizations)
        }
      }
    }

    SectionLabel(t("settings.groups.notifications"), decorated: false).padding(.leading, 10.5)
    group(anchor: "settings.notifications") {
      row("notifications-outline", t("settings.pages.prayer"), sub: t("settings.pages.prayerSub"), chevron: true) {
        HomeNavigation.shared.path.append(.settingsPrayerNotifications)
      }
      row("calendar-outline", t("settings.pages.reminders"), sub: t("settings.pages.remindersSub"), chevron: true) {
        HomeNavigation.shared.path.append(.settingsReminders)
      }
      row("time-outline", t("noticeLog.title"), sub: t("noticeLog.hint"), chevron: true, last: !alarmsOn) { history = true }
      if alarmsOn {
        row("alarm-outline", t("settings.alarms.label"), sub: t("settings.alarms.sub"), chevron: true, last: true) {
          HomeNavigation.shared.path.append(.alarms)
        }
      }
    }

    SectionLabel(t("settings.groups.appearance"), decorated: false).padding(.leading, 10.5)
    group(anchor: "settings.appearance") {
      row("color-palette-outline", t("settings.groups.appearance"), sub: t("appColor.\(AppColorStore.shared.choice.rawValue)"), chevron: true, last: true) {
        HomeNavigation.shared.path.append(.settingsAppearance)
      }
    }

    SectionLabel(t("settings.groups.data"), decorated: false).padding(.leading, 10.5)
    group {
      if AppControlStore.shared.isOn("quran") || AppControlStore.shared.isOn("learn") {
        row("download-outline", t("quranOffline.title"), sub: t("downloadsHub.offline"), chevron: true) { downloads = true }
      }
      row("cloud-download-outline", t(exporting ? "settings.data.preparing" : "settings.data.export"), sub: t("settings.data.exportSub"), trailing: exporting ? "hourglass-outline" : "share-outline", last: true) {
        guard !exporting else { return }
        Task { await export() }
      }
    }

    let social = socialLinks
    if !social.isEmpty {
      SectionLabel(t("community.social"), decorated: false).padding(.leading, 10.5)
      group {
        ForEach(Array(social.enumerated()), id: \.element.url) { index, link in
          row(link.icon, link.label, trailing: "open-outline", last: index == social.count - 1) {
            openURL(link.url)
          }
        }
      }
    }

    SectionLabel(t("settings.groups.about"), decorated: false).padding(.leading, 10.5)
    group {
      row("map-outline", t("tour.replay"), sub: t("tour.replaySub"), chevron: true) {
        TourStore.shared.replayAll()
        HomeNavigation.shared.path.removeAll()
      }
      .tourAnchor("settings.about")
      row("shield-checkmark-outline", t("settings.app.privacy"), sub: t("settings.app.privacySub"), chevron: true) { legal = .privacy }
      row("document-text-outline", t("settings.app.terms"), sub: t("settings.app.termsSub"), chevron: true) { legal = .terms }
      row("information-circle-outline", t("settings.app.version"), sub: Self.versionText)
      if AuthStore.shared.user?.roles?.contains("admin") == true {
        row("flask-outline", t("liveTest.title"), sub: t("liveTest.sub"), chevron: true) {
          HomeNavigation.shared.path.append(.liveActivityTest)
        }
      }
      row("heart-outline", t("settings.app.developer"), sub: t("settings.app.developerSub"), last: true)
    }
  }

  /// "İl, İlçe". Vakitler GPS noktasından hesaplanıyorsa şehir "… yakını" diye gösterilir.
  private var locationText: String {
    if Locations.selectedDistrictId == Locations.gpsId {
      let high = abs(Locations.gpsPoint?.lat ?? 0) > 45
      return "GPS · " + TimeZone.current.identifier + (high ? "\n" + t("settings.location.polarNote") : "")
    }
    let stateName = Locations.selectedStateId.flatMap { Locations.state($0) }?.name
    var districtName = Locations.district(Locations.selectedDistrictId)?.name
    if PrayerTimesService.gpsCoordinates(Locations.selectedDistrictId) != nil, let name = districtName {
      districtName = t("settings.location.near", ["city": name])
    }
    return stateName.map { s in districtName.map { "\(s), \($0)" } ?? s } ?? districtName ?? t("settings.location.notSelected")
  }

  // MARK: - Alt sayfalar

  @ViewBuilder
  private var locationSections: some View {
    let showEgypt = PrayerTimesService.supportsEgyptian(Locations.selectedDistrictId)
    let usesGPS = PrayerTimesService.gpsCoordinates(Locations.selectedDistrictId) != nil
    group {
      row(
        "location-outline", t("settings.location.prayerLocation"),
        sub: locationText + (usesGPS ? "\n" + t("settings.location.gpsNote") : ""),
        chevron: true
      ) {
        HomeNavigation.shared.path.append(.location)
      }
      row("navigate-outline", t("settings.location.auto"), sub: t(detecting ? "settings.location.detecting" : "settings.location.autoSub"), trailing: detecting ? "sync-outline" : nil, chevron: !detecting, last: !showEgypt) {
        guard !detecting else { return }
        Task { await autoDetect() }
      }
      if showEgypt {
        row("time-outline", t("settings.location.egyptMethod"),
            sub: t("prayers.sabah") + " 19.5° · " + t("prayers.yatsi") + " 17.5°",
            last: true, toggle: Binding(get: { PrayerTimesService.egyptianEnabled }, set: { PrayerTimesService.egyptianEnabled = $0 }))
      }
    }
  }

  @ViewBuilder
  private var appearanceSections: some View {
    AppColorPicker().id("appColor")
    AppIconPicker().id("appIcon")
    group {
      row("color-palette-outline", t("settings.widgetTheme.title"), sub: t("settings.widgetTheme.\(WidgetThemeStore.shared.theme.rawValue)"), chevron: true, last: true) {
        chooseWidgetTheme()
      }
    }
  }

  private static var versionText: String {
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    let build = info?["CFBundleVersion"] as? String
    return "Salah v\(version)" + (build.map { " (\($0))" } ?? "")
  }

  // MARK: - Satırlar

  func group<Content: View>(anchor: String? = nil, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(spacing: 0) { content() }
      .appPanel(tokens)
      .clipShape(.rect(cornerRadius: 24))
      .tourAnchor(anchor)
      .padding(.bottom, 21)
  }

  /// Web sitesi satırında Ionicon yerine uygulamanın hilalli simgesi (tek renk) çizilir.
  private static let appIcon = "app-icon"

  /// Panelden gelen bağlantılar. Telegram'ın Ionicons'ta logosu yok, kâğıt uçak kullanılır.
  private var socialLinks: [(icon: String, label: String, url: URL)] {
    [("website", t("orgs.contactWebsite"), Self.appIcon), ("instagram", "Instagram", "logo-instagram"), ("x", "X", "logo-x"),
     ("facebook", "Facebook", "logo-facebook"), ("youtube", "YouTube", "logo-youtube"), ("tiktok", "TikTok", "logo-tiktok"),
     ("telegram", "Telegram", "paper-plane-outline")].compactMap { key, label, icon in
      guard let raw = AppControlStore.shared.snapshot.socialLinks?[key], let url = URL(string: raw),
        url.scheme == "https", url.host != nil else { return nil }
      return (icon, label, url)
    }
  }

  /// RN `Row`: ikon dairesi, etiket, alt etiket, sağda ikon. Dokunulabilir değilse düz satır.
  func row(
    _ icon: String, _ label: String, sub: String? = nil, trailing: String? = nil, chevron: Bool = false,
    last: Bool = false, toggle: Binding<Bool>? = nil, action: (() -> Void)? = nil
  ) -> some View {
    let teal = tokens.accent
    let subColor = tokens.inkFaint
    let content = HStack(spacing: 0) {
      Group {
        if icon == Self.appIcon {
          Image("AppIconMark").resizable().scaledToFit()
            .foregroundStyle(teal)
            .frame(width: 20, height: 20)
            .frame(width: 31.5, height: 31.5)
            .background(tokens.accentSoft, in: .circle)
            .accessibilityHidden(true)
        } else {
          PlainMenuIcon(icon: icon)
        }
      }
      .padding(.trailing, 10.5)
      VStack(alignment: .leading, spacing: 1.75) {
        Text(label).font(.system(size: 16, weight: .medium)).foregroundStyle(tokens.textPrimary)
        if let sub { Text(sub).font(.system(size: 13)).foregroundStyle(tokens.textSecondary) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let toggle {
        // AppToggleStyle etiketi `labelsHidden` olsa da çizer: etiket satırda zaten var.
        Toggle("", isOn: toggle).labelsHidden().toggleStyle(AppToggleStyle()).padding(.leading, 12)
          .accessibilityLabel(label)
      } else if let trailing {
        Ionicon(trailing, size: 16, color: trailing == "sync-outline" ? teal : subColor)
      } else if chevron {
        Ionicon(dirIcon("chevron-forward"), size: 16, color: subColor)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 12.25)
    .contentShape(.rect)
    .overlay(alignment: .bottom) { if !last { RowDivider(leading: 60) } }

    return Group {
      if let action {
        Button {
          Haptics.impact(.light)
          action()
        } label: { content }
        .buttonStyle(PressableStyle())
      } else {
        content
      }
    }
  }

  // MARK: - İşlemler

  private func autoDetect() async {
    detecting = true
    defer { detecting = false }
    do {
      let found = try await LocationService.shared.detectDistrict()
      // Kullanıcı "konumumu bul"a bastı: bilinçli seçim, 'manual'.
      Locations.select(stateId: found.state._id, districtId: found.district._id, source: "manual", gps: found.gps)
    } catch LocationService.Failure.denied {
      AppAlert.warning(t("settings.location.permission"), t("settings.location.denied"))
    } catch LocationService.Failure.notRecognized {
      AppAlert.warning(t("settings.location.notFound"), t("settings.location.notRecognized"))
    } catch {
      AppAlert.error(t("common.error"), t("settings.location.failed"))
    }
  }

  private func chooseLanguage() { choosingLanguage = true }

  private func chooseTimeFormat() {
    let options = TimeFormatStore.Preference.allCases.map { value in
      AppAlert.Button(text: t("settings.timeFormat.\(value.rawValue)")) { TimeFormatStore.shared.set(value) }
    }
    AppAlert.show(.confirm, t("settings.timeFormat.title"), nil, buttons: options + [.init(text: t("common.cancel"), style: .cancel)])
  }

  private func chooseWidgetTheme() {
    let options = WidgetTheme.allCases.map { theme in
      AppAlert.Button(text: t("settings.widgetTheme.\(theme.rawValue)")) { WidgetThemeStore.shared.set(theme) }
    }
    AppAlert.show(.confirm, t("settings.widgetTheme.title"), nil, buttons: options + [.init(text: t("common.cancel"), style: .cancel)])
  }

  private func export() async {
    Haptics.impact(.medium)
    exporting = true
    defer { exporting = false }
    do {
      let data = try await UserAPI.exportData()
      // Okunur biçimde (RN: JSON.stringify(data, null, 2)).
      let pretty = (try? JSONSerialization.jsonObject(with: data)).flatMap {
        try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys])
      } ?? data
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("salah-yedek-\(localDateString()).json")
      try pretty.write(to: url)
      shareURL = url
    } catch {
      Toast.error(t("common.error"), t("settings.data.failed"))
    }
  }
}

extension URL: @retroactive Identifiable {
  public var id: String { absoluteString }
}

/// Sistem paylaşım sayfası.
struct ShareSheet: UIViewControllerRepresentable {
  let items: [Any]
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: items, applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Gizlilik Politikası ve Kullanım Koşulları (TR/EN/AR). Metinler iOS'a özeldir:
/// Shared/mobile/src/constants/legal.ts'ten üretilir (ios/scripts/gen-legal.ts).
/// RN: components/layout/LegalModal.tsx
struct LegalSheet: View {
  enum Doc: String, Identifiable { case privacy, terms; var id: String { rawValue } }

  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var doc: Doc
  @State private var lang: String

  init(initial: Doc) {
    _doc = State(initialValue: initial)
    // Yasal metinler Türkçe, İngilizce ve Arapça; Almanca arayüzde İngilizcesi açılır.
    let current = Localizer.shared.language.rawValue
    _lang = State(initialValue: ["tr", "en", "ar"].contains(current) ? current : "en")
  }

  private struct Content: Decodable {
    struct Section: Decodable { let title: String; let body: String }
    let heading: String
    let updated: String
    let sections: [Section]
  }

  private static let all: [String: [String: Content]] = {
    guard let url = Bundle.main.url(forResource: "legal.generated", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [:] }
    return (try? JSONDecoder().decode([String: [String: Content]].self, from: data)) ?? [:]
  }()

  // Modal kendi etiketlerini taşır (RN'de de böyle; yasal metin dili arayüzden bağımsız).
  private static let labels: [String: (privacy: String, terms: String, close: String)] = [
    "tr": ("Gizlilik", "Koşullar", "Kapat"),
    "en": ("Privacy", "Terms", "Close"),
    "ar": ("الخصوصية", "الشروط", "إغلاق"),
  ]

  var body: some View {
    let content = Self.all[doc.rawValue]?[lang]
    let labels = Self.labels[lang]!
    VStack(spacing: 0) {
      HStack {
        Text(content?.heading ?? "")
          .font(.system(size: 17.5, weight: .bold))
          .foregroundStyle(tokens.inkStrong)
        Spacer()
        Button {
          Haptics.impact(.light)
          dismiss()
        } label: {
          Ionicon("close", size: 20, color: tokens.pick(Forest.s200, Forest.s700, styled: tokens.ink))
            .frame(width: 31.5, height: 31.5)
            .background(tokens.pick(Forest.s800, Forest.s200, styled: tokens.fill), in: .circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(labels.close)
      }
      .padding(.horizontal, 14)
      .padding(.top, 16)
      .padding(.bottom, 7)

      HStack(spacing: 0) {
        ForEach([Doc.privacy, .terms], id: \.self) { d in
          Button {
            Haptics.impact(.light)
            doc = d
          } label: {
            Text(d == .privacy ? labels.privacy : labels.terms)
              .font(.system(size: 12.25, weight: .bold))
              .foregroundStyle(doc == d ? .white : (tokens.inkSecondary))
              .frame(maxWidth: .infinity)
              .padding(.vertical, 7)
              .background(doc == d ? tokens.accentSolid : .clear, in: .rect(cornerRadius: 10.5))
          }
          .buttonStyle(PressableStyle(pressedOpacity: 0.8))
        }
      }
      .padding(3.5)
      .background(tokens.pick(Forest.s800, Forest.s200, styled: tokens.fill), in: .rect(cornerRadius: 14))
      .padding(.horizontal, 14)
      .padding(.top, 3.5)
      .padding(.bottom, 10.5)

      HStack {
        Text(content?.updated ?? "").font(.system(size: 10.5)).foregroundStyle(tokens.textSecondary)
        Spacer()
        HStack(spacing: 0) {
          ForEach(["tr", "en", "ar"], id: \.self) { l in
            Button {
              Haptics.impact(.light)
              lang = l
            } label: {
              Text(l.uppercased())
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(lang == l ? .white : tokens.textSecondary)
                .padding(.horizontal, 10.5)
                .padding(.vertical, 3.5)
                .background(lang == l ? tokens.accentSolid : .clear)
            }
            .buttonStyle(PressableStyle(pressedOpacity: 0.8))
          }
        }
        .clipShape(.rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(tokens.pick(Forest.s700, Forest.s300, styled: tokens.line), lineWidth: 1))
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 7)

      ScrollView {
        VStack(alignment: .leading, spacing: 17.5) {
          ForEach(content?.sections ?? [], id: \.title) { s in
            VStack(alignment: .leading, spacing: 5.25) {
              Text(s.title).font(.system(size: 14, weight: .bold)).foregroundStyle(tokens.inkStrong)
              Text(s.body).font(.system(size: 12.25)).lineSpacing(6).foregroundStyle(tokens.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 40)
        // Metin, arayüz dilinden bağımsız olarak seçilen dilin yönünde akar.
        .environment(\.layoutDirection, lang == "ar" ? .rightToLeft : .leftToRight)
      }
      .scrollIndicators(.hidden)
    }
    .learnBackground()
  }
}

/// Dil seçimi: dokuz dil alert'e sığmadığı için kaydırılabilir liste. Her dil kendi yazımıyla.
private struct LanguagePickerSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let l10n = Localizer.shared
    VStack(spacing: 0) {
      Text(t("settings.language.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        .padding(.top, 21).padding(.bottom, 14)
      ScrollView {
        VStack(spacing: 0) {
          option(nil, t("settings.language.system"), sub: AppLanguage.device.nativeName, selected: l10n.preference == .system) { l10n.setPreference(.system) }
          ForEach(AppLanguage.allCases, id: \.self) { lang in
            option(lang.flag, lang.nativeName, sub: nil, selected: l10n.preference == .fixed(lang)) { l10n.setPreference(.fixed(lang)) }
              .environment(\.layoutDirection, lang.isRTL ? .rightToLeft : .leftToRight)
          }
        }
        .appPanel(tokens)
        .padding(.horizontal, 16).padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
    }
    .learnBackground()
  }

  private func option(_ flag: String?, _ title: String, sub: String?, selected: Bool, action: @escaping () -> Void) -> some View {
    Button {
      Haptics.selection()
      action()
      dismiss()
    } label: {
      HStack(spacing: 12) {
        Group {
          if let flag { Text(flag).font(.system(size: 24)) } else { Ionicon("phone-portrait-outline", size: 20, color: tokens.textSecondary) }
        }
        .frame(width: 30).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 16, weight: selected ? .semibold : .regular)).foregroundStyle(tokens.textPrimary)
          if let sub { Text(sub).font(.system(size: 13)).foregroundStyle(tokens.textSecondary) }
        }
        Spacer(minLength: 0)
        if selected { Ionicon("checkmark", size: 20, color: tokens.accent) }
      }
      .padding(.horizontal, 17.5).frame(minHeight: 52).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
