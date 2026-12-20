import SwiftUI

/// Dernek sayfası: başlık, istatistik, duyurular, etkinlikler, hatimler, yönetim ve ayarlar.
struct OrganizationView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let id: String
  /// Derneğim ekranına gömülü: ayrılınca ekran kapanmaz, katılma seçenekleri görünür.
  var embedded = false
  var activity: OrgLogic.ActivityTarget? = nil
  @State private var page: OrgModels.Page?
  @State private var showingAbout = false
  @State private var failed = false
  @State private var attempt = 0
  @State private var appeared = false
  @State private var joiningHatim: String?
  @State private var startingHatim = false

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: activity == nil ? t("orgs.title") : (page?.membership.org.name ?? t("orgs.title")))
      if let page, let activity {
        ScrollView {
          focused(page, activity: activity)
            .padding(14).padding(.bottom, 84)
        }
        .refreshable { await load() }
      } else if let page {
        ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            cover(page)
            if MemberAreaLogic.nativeEnabled(page.communityNative) {
              MemberAreaBlock(orgId: id)
            } else if page.communityEnabled == true {
              AppButton(title: t("orgs.memberArea")) {
                HomeNavigation.shared.path.append(.panelWeb(id, community: true))
              }
            }
            ForEach(page.feedSections) { item in
              pageSection(item, page: page)
            }
            appearanceLink.tourAnchor("org.appearance")
            management(page)
            settings(page)
          }
          .padding(14).padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
        .tourScroll(proxy, top: nil)
        }
      } else if failed {
        Spacer()
        VStack(spacing: 16) {
          Text(t("orgs.error.failed")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
          AppButton(title: t("common.retry")) { attempt += 1 }.frame(width: 180)
        }
        Spacer()
      } else {
        AppSpinner(color: tokens.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    .task(id: attempt) { await load() }
    // Dernek sayfası ilk açıldığında bir kez (tek üyelikte Derneğim rotası da doğrudan bu sayfadır).
    .task(id: TourStore.shared.replayNonce) {
      guard activity == nil else { return }
      await TourStore.shared.startIfNeeded(.org) {
        let last = HomeNavigation.shared.path.last
        return TourStore.shared.anchors["org.appearance"] != nil && (last == .organization(id) || (embedded && last == .organizations))
      }
    }
    .onAppear {
      if appeared { attempt += 1 }
      appeared = true
    }
  }

  // MARK: Bölümler

  @ViewBuilder
  private func pageSection(_ item: OrgModels.PageSection, page: OrgModels.Page) -> some View {
    switch item.type {
    case "text":
      if let heading = item.heading {
        Card {
          Text(heading).font(.headline).foregroundStyle(tokens.textPrimary)
          if let body = item.body, !body.isEmpty {
            Text(body).font(.subheadline).foregroundStyle(tokens.textPrimary)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          if let link = item.link, let url = URL(string: link.url),
             url.scheme?.lowercased() == "https", url.host != nil {
            Link(link.label, destination: url)
              .font(.subheadline.weight(.semibold))
              .frame(minHeight: 44, alignment: .leading)
              .foregroundStyle(tokens.accentText)
          }
        }
      }
    case "week":
      thisWeek(page)
    case "contact":
      OrgContactCard(contact: page.membership.org.contact).tourAnchor("org.contact")
    case "announcements":
      announcements(page.communityEnabled == true || MemberAreaLogic.nativeEnabled(page.communityNative) ? Array(page.announcements.prefix(3)) : page.announcements).tourAnchor("org.announcements")
      if MemberAreaLogic.nativeEnabled(page.communityNative) {
        if page.announcements.count > 3 || !(MemberAreaStore.shared(id).area?.notices.isEmpty ?? true) {
          AppButton(title: t("orgs.archive"), variant: .outline) {
            HomeNavigation.shared.path.append(.memberNotices(id))
          }
        }
      } else if page.communityEnabled == true && page.announcements.count > 3 {
        AppButton(title: t("orgs.archive"), variant: .outline) {
          HomeNavigation.shared.path.append(.panelWeb(id, community: true, archive: true))
        }
      }
    case "events":
      events(page.events)
    case "hatims":
      if AppControlStore.shared.isOn("hatim_groups") {
        hatims(page.hatims, role: page.membership.role)
      }
    case "chains":
      if let chains = page.chains, !chains.isEmpty {
        Card {
          section("heart-outline", "community.chains")
          ForEach(chains) { chain in
            if chain.id != chains.first?.id { Divider().overlay(tokens.line).padding(.vertical, 8) }
            OrgChainRow(orgId: id, chain: chain, onRefresh: { await load() }, onSaved: saveChain)
          }
        }
      }
    default:
      EmptyView()
    }
  }

  private func cover(_ page: OrgModels.Page) -> some View {
    let org = page.membership.org
    let role = page.membership.role
    // Başlık boyuttan etkilenmez; yalnız visual (none: logo yerine baş harf) ve plate.
    let look = OrgFormat.look(org, dark: tokens.isDark)
    let shown = OrgFormat.headerVisual(org, look: look)
    let visual = shown ?? OrgFormat.headerVisual(org)
    let tone = OrgFormat.plate(visual, look: look)
    var plain = org
    plain.logoUrl = nil
    let band = tokens.heroBand
    return VStack(alignment: .leading, spacing: 0) {
      if shown != nil, visual == .banner, let url = OrgBannerShared.bannerURL(org) {
        // Android ile aynı: banner kırpılmadan sığdırılır, kenarda boşluk, arkasında plaka rengi.
        RemoteImage(url: url, fit: true) { Color.clear }
          .padding(.horizontal, 16).padding(.vertical, 10)
          .frame(maxWidth: .infinity).aspectRatio(3, contentMode: .fit)
          .background(tone?.color ?? tokens.accentSoft)
          .clipped()
          .accessibilityLabel(t("orgs.logo"))
      } else {
        ZStack {
          band
          if shown != nil, visual == .wideLogo, let url = org.logoUrl.flatMap({ URL(string: $0) }) {
            RemoteImage(url: url, fit: true) { Color.clear }
              .padding(8)
              .frame(maxWidth: 220).frame(height: 64)
              .background(tone?.color ?? .clear, in: .rect(cornerRadius: 16))
              .accessibilityLabel(t("orgs.logo"))
          } else if shown == nil {
            OrgLogo(org: plain, size: 64, onDark: true, tone: .light)
          } else {
            OrgLogo(org: org, size: 64, onDark: true, tone: tone)
          }
        }
        .frame(maxWidth: .infinity).frame(height: 104)
      }
      VStack(alignment: .center, spacing: 4) {
        Text(org.name).font(.system(size: 22, weight: .bold)).foregroundStyle(tokens.textPrimary).lineLimit(3).multilineTextAlignment(.center)
        if !OrgFormat.place(org).isEmpty {
          Text(OrgFormat.place(org)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
        }
        Text("\(t("orgs.stats.members")): \(page.stats.members)").font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        if role != "member" {
          Text(t("orgs.role.\(role)")).font(.system(size: 12, weight: .semibold)).foregroundStyle(tokens.isDark ? Gold.s300 : Gold.s700)
            .padding(.horizontal, 10).frame(height: 24)
            .background(tokens.isDark ? Gold.s500.opacity(0.2) : Gold.s100, in: .capsule)
            .padding(.top, 4)
        }
      }
      .frame(maxWidth: .infinity, alignment: .center)
      .padding(.horizontal, 17.5).padding(.top, 14).padding(.bottom, 14)
      if page.hasAbout {
        Divider().overlay(tokens.line)
        Button { showingAbout = true } label: {
          HStack(spacing: 10) {
            Ionicon("information-circle-outline", size: 19, color: tokens.accent)
            Text(t("orgs.about")).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.accentText)
            Spacer()
            Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
          }
          .padding(.horizontal, 18).frame(minHeight: 48).contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .sheet(isPresented: $showingAbout) { aboutSheet(page) }
      }
    }
    .frame(maxWidth: .infinity)
    .background(tokens.surface)
    .clipShape(.rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }

  private func aboutSheet(_ page: OrgModels.Page) -> some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("orgs.about"), showBackButton: false) {
        CircleIconButton(icon: "close", color: tokens.ink, accessibilityLabel: t("common.close")) { Haptics.impact(.light); showingAbout = false }
      }.padding(.top, 8)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text(page.membership.org.name).font(.title2.bold()).foregroundStyle(tokens.textPrimary)
          if let description = page.aboutText, !description.isEmpty {
            Text(description).font(.body).lineSpacing(4).foregroundStyle(tokens.textPrimary).textSelection(.enabled)
          }
          let leaders = page.displayedLeaders
          if !leaders.isEmpty {
            Divider().overlay(tokens.line)
            section("people-outline", "orgs.leadership").accessibilityAddTraits(.isHeader)
            ForEach(leaders) { leader in
              VStack(alignment: .leading, spacing: 4) {
                Text(leader.name ?? t("orgs.role.member")).font(.body.weight(.semibold)).foregroundStyle(tokens.textPrimary)
                Text(leader.titleLabel ?? t("orgs.titles.\(leader.title)")).font(.subheadline).foregroundStyle(tokens.accentText)
              }
              .accessibilityElement(children: .combine)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
      }
    }
    .background(tokens.surface)
    .presentationDragIndicator(.visible)
  }

  /// Görünüm ayarları ayrı ekranda: tek satırlık kart-düğme.
  private var appearanceLink: some View {
    Button { Haptics.impact(.light); HomeNavigation.shared.path.append(.orgAppearance(id)) } label: {
      HStack(spacing: 10) {
        Ionicon("color-palette-outline", size: 18, color: tokens.accent).frame(width: 34, height: 34).background(tokens.accentSoft, in: .circle)
        Text(t("orgs.settingsLook")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 17.5).frame(maxWidth: .infinity, minHeight: 64)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.7))
  }

  private func section(_ icon: String, _ key: String) -> some View {
    HStack(spacing: 8) {
      Ionicon(icon, size: 18, color: tokens.accent)
      Text(t(key)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
    }
    .padding(.bottom, 8)
  }

  @ViewBuilder
  private func announcements(_ list: [OrgModels.Announcement]) -> some View {
    if !list.isEmpty {
    Card {
      section("megaphone-outline", "orgs.announcements")
      ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
        if index > 0 { Divider().overlay(tokens.line).padding(.vertical, 8) }
        VStack(alignment: .leading, spacing: 3) {
          Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(item.body).font(.system(size: 14)).lineSpacing(2).foregroundStyle(tokens.textPrimary)
          Text(OrgFormat.date(item.startsAt)).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
      }
    }
    }
  }

  @ViewBuilder
  private func events(_ list: [OrgModels.Event]) -> some View {
    if !list.isEmpty {
    Card {
      section("calendar-outline", "orgs.events")
      ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
        if index > 0 { Divider().overlay(tokens.line).padding(.vertical, 8) }
        eventDetails(item)
      }
    }
    }
  }

  private func eventDetails(_ event: OrgModels.Event) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(t("orgs.eventKind.\(event.kind)")).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.accent)
      Text(event.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
      if let description = event.description, !description.isEmpty {
        Text(description).font(.system(size: 14)).lineSpacing(2).foregroundStyle(tokens.textPrimary)
      }
      Text([OrgFormat.date(event.startsAt, time: true), event.place ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "))
        .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder
  private func focused(_ page: OrgModels.Page, activity: OrgLogic.ActivityTarget) -> some View {
    switch activity.kind {
    case .announcement:
      if let announcement = page.announcements.first(where: { $0.id == activity.key }) {
        announcements([announcement])
      } else { memberOrUnavailable(page, activity) }
    case .event:
      if let event = page.events.first(where: { $0.id == activity.key }) {
        Card { eventDetails(event) }
      } else { memberOrUnavailable(page, activity) }
    case .hatim:
      if AppControlStore.shared.isOn("hatim_groups"), let hatim = page.hatims.first(where: { $0.id == activity.key }) {
        Card {
          VStack(alignment: .leading, spacing: 12) {
            section("book-outline", "orgs.hatims")
            Text(hatim.name ?? t("orgs.hatim")).font(.headline)
            Text(t("orgs.hatimProgress", ["taken": hatim.takenJuz, "done": hatim.completedJuz]))
              .foregroundStyle(tokens.textSecondary)
            AppButton(title: t((hatim.myPendingJuz ?? []).isEmpty ? "orgs.hatimJoin" : "orgs.weekOpenHatim"),
                      loading: joiningHatim == hatim.id) { joinHatim(hatim) }
          }
        }
      } else { activityUnavailable }
    case .chain:
      if let chain = page.chains?.first(where: { $0.id == activity.key }) {
        Card { OrgChainRow(orgId: id, chain: chain, onRefresh: { await load() }, onSaved: saveChain) }
      } else { activityUnavailable }
    }
  }

  /// Eski sunucunun `event/<id>` ve `announcement/<id>` bağlantıları: native üye alanında o kimlikli öğe varsa onu göster.
  @ViewBuilder
  private func memberOrUnavailable(_ page: OrgModels.Page, _ activity: OrgLogic.ActivityTarget) -> some View {
    if MemberAreaLogic.nativeEnabled(page.communityNative) {
      MemberItemInlineView(orgId: id, itemId: activity.key) { activityUnavailable }
    } else {
      activityUnavailable
    }
  }

  private var activityUnavailable: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(t("orgs.activityUnavailable")).foregroundStyle(tokens.textSecondary)
      AppButton(title: t("orgs.title"), variant: .outline) { HomeNavigation.shared.path.append(.organization(id)) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func thisWeek(_ page: OrgModels.Page) -> some View {
    let visibleSections = Set(page.displayedSections.map(\.type))
    let now = Date()
    let end = now.addingTimeInterval(7 * 24 * 60 * 60)
    let event = visibleSections.contains("events") ? page.events.first { item in
      guard let starts = OrgLogic.date(item.startsAt) else { return false }
      return starts >= now && starts < end
    } : nil
    let hatims = visibleSections.contains("hatims") && AppControlStore.shared.isOn("hatim_groups") ? page.hatims : []
    let assigned = hatims.filter { !($0.myPendingJuz ?? []).isEmpty }
    let weeklyHatims = assigned.isEmpty ? Array(hatims.prefix(1)) : assigned
    let chain = visibleSections.contains("chains") ? page.chains?.first { !$0.closed && $0.total < $0.goal } : nil
    return Card {
      VStack(alignment: .leading, spacing: 6) {
        section("calendar-outline", "orgs.thisWeek")
        if event == nil && weeklyHatims.isEmpty && chain == nil {
          Text(t("orgs.weekEmpty")).font(.subheadline).foregroundStyle(tokens.textSecondary)
        }
        if let event {
          weekLink(.event, itemId: event.id, title: event.title, subtitle: OrgFormat.date(event.startsAt, time: true), icon: "calendar-outline")
        }
        ForEach(weeklyHatims) { hatim in
          let parts = (hatim.myPendingJuz ?? []).map(String.init).joined(separator: ", ")
          let subtitle = parts.isEmpty ? t("orgs.hatims") : t("orgs.weekMyJuz", ["parts": parts])
          weekLink(.hatim, itemId: hatim.id, title: hatim.name ?? t("orgs.hatim"), subtitle: subtitle, icon: "book-outline")
        }
        if let chain {
          weekLink(.chain, itemId: chain.id, title: chain.title,
                   subtitle: t("community.progress", ["total": chain.total, "goal": chain.goal]), icon: "heart-outline")
        }
      }
    }
  }

  private func weekLink(_ kind: OrgLogic.ActivityTarget.Kind, itemId: String, title: String, subtitle: String, icon: String) -> some View {
    Button {
      guard let item = UUID(uuidString: itemId) else { return }
      HomeNavigation.shared.path.append(.orgActivity(id, .init(kind: kind, id: item)))
    } label: {
      HStack(spacing: 10) {
        Ionicon(icon, size: 18, color: tokens.accent)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.textPrimary)
          Text(subtitle).font(.footnote).foregroundStyle(tokens.textSecondary)
        }
        Spacer(minLength: 6)
        Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.textSecondary)
      }
      .frame(minHeight: 48)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  private func saveChain(_ saved: OrgModels.Chain) {
    if let index = page?.chains?.firstIndex(where: { $0.id == saved.id }) {
      page?.chains?[index] = saved
    }
  }

  @ViewBuilder
  private func hatims(_ list: [OrgModels.Hatim], role: String) -> some View {
    let canStart = OrgLogic.canCreateHatim(role) && AppControlStore.shared.isOn("hatim_groups")
    if !list.isEmpty || canStart {
      Card {
        section("book-outline", "orgs.hatims")
        ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Divider().overlay(tokens.line).padding(.vertical, 8) }
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
              Text(item.name ?? t("orgs.hatim")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
              Text(t("orgs.hatimProgress", ["taken": item.takenJuz, "done": item.completedJuz]))
                .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if AppControlStore.shared.isOn("hatim_groups") {
              Button { joinHatim(item) } label: {
                Text(t("orgs.hatimJoin")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.onAccent)
                  .padding(.horizontal, 16).frame(height: 44)
                  .background(tokens.accent, in: .capsule)
              }
              .buttonStyle(PressableStyle())
              .disabled(joiningHatim == item.id)
            }
          }
        }
        if canStart {
          Button { startHatim() } label: {
            HStack(spacing: 6) {
              if startingHatim {
                AppSpinner(color: tokens.onAccent)
              } else {
                Ionicon("add", size: 18, color: tokens.onAccent)
              }
              Text(t("orgs.hatimStart")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.onAccent).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(tokens.accent, in: .capsule)
          }
          .buttonStyle(PressableStyle(pressedOpacity: 0.8))
          .disabled(startingHatim)
          .padding(.top, list.isEmpty ? 0 : 12)
        }
      }
    }
  }

  @ViewBuilder
  private func management(_ page: OrgModels.Page) -> some View {
    let org = page.membership.org
    let role = page.membership.role
    if OrgLogic.canSeeLearners(role) {
      Card {
        section("key-outline", "orgs.manage")
        if OrgLogic.canManage(role) {
          navRow("person-add-outline", t("orgs.invites")) { HomeNavigation.shared.path.append(.organizationInvites(org)) }
          navRow("people-outline", t("orgs.pending"), badge: page.pendingCount ?? 0) { HomeNavigation.shared.path.append(.organizationPending(org)) }
        }
        if role == "owner", page.membership.isActive {
          navRow("globe-outline", t("orgs.webPanel")) {
            let organizationId = AuthStore.shared.user?.roles?.contains("admin") == true ? nil : org.id
            HomeNavigation.shared.path.append(.panelWeb(organizationId))
          }
        }
        navRow("school-outline", t("orgs.learners")) { HomeNavigation.shared.path.append(.organizationLearners(org)) }
      }
    }
  }

  private func navRow(_ icon: String, _ title: String, badge: Int = 0, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      HStack(spacing: 10) {
        Ionicon(icon, size: 18, color: tokens.accent).frame(width: 34, height: 34).background(tokens.accentSoft, in: .circle)
        Text(title).font(.system(size: 15)).foregroundStyle(tokens.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
        if badge > 0 {
          Text("\(badge)").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).tabularNumbers()
            .padding(.horizontal, 8).frame(minWidth: 22, minHeight: 22).background(tokens.accent, in: .capsule)
        }
        Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
      }
      .frame(minHeight: 44)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.7))
  }

  @ViewBuilder
  private func settings(_ page: OrgModels.Page) -> some View {
    let membership = page.membership
    let org = membership.org
    if OrgLogic.canLeave(membership.role) {
      quiet("orgs.leave", color: tokens.danger) {
        AppAlert.confirm(t("orgs.leave"), t("orgs.leaveConfirm", ["name": org.name]), destructive: true) { await leave() }
      }
      .padding(.horizontal, 4)
    }
  }

  private func quiet(_ key: String, color: Color, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Text(t(key)).font(.system(size: 15, weight: .medium)).foregroundStyle(color)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  // MARK: İşlemler

  @discardableResult
  private func load() async -> Bool {
    failed = false
    do {
      let result = try await OrganizationAPI.page(id, eventId: activity?.eventId, announcementId: activity?.announcementId)
      if Task.isCancelled { return false }
      page = result
      if MemberAreaLogic.nativeEnabled(result.communityNative) && activity == nil { Task { await MemberAreaStore.shared(id).load() } }
      return true
    } catch {
      if !Task.isCancelled && !(error is CancellationError) && page == nil { failed = true }
      return false
    }
  }

  private func leave() async {
    do {
      try await OrganizationAPI.leave(id)
      OrganizationStore.shared.remove(id)
      Haptics.notify(.success)
      if !embedded { dismiss() }
    } catch {
      Haptics.notify(.error)
      Toast.error(t("common.error"), OrganizationAPI.errorText(error))
    }
  }

  private func startHatim() {
    guard !startingHatim else { return }
    Haptics.impact(.medium)
    startingHatim = true
    Task {
      defer { startingHatim = false }
      do {
        _ = try await OrganizationAPI.createHatim(id)
        Haptics.notify(.success)
        await load()
      } catch {
        Haptics.notify(.error)
        AppAlert.error(t("common.error"), OrganizationAPI.errorText(error))
      }
    }
  }

  private func joinHatim(_ item: OrgModels.Hatim) {
    guard joiningHatim == nil else { return }
    Haptics.impact(.medium)
    joiningHatim = item.id
    Task {
      defer { joiningHatim = nil }
      do {
        let detail = try await HatimGroupAPI.join(code: item.inviteCode)
        HomeNavigation.shared.path.append(.hatimGroup(detail.id))
      } catch {
        Haptics.notify(.error)
        Toast.error(t("common.error"), HatimGroupAPI.errorText(error))
      }
    }
  }
}


private struct OrgChainRow: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  let chain: OrgModels.Chain
  let onRefresh: () async -> Bool
  let onSaved: (OrgModels.Chain) -> Void
  @State private var amount = ""
  @State private var operation: UUID?
  @State private var saving = false
  @State private var failure: String?

  private var count: Int {
    Int(amount.compactMap { $0.wholeNumberValue }.map(String.init).joined()) ?? 0
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(chain.kindLabel ?? (chain.kind == "custom" ? chain.title : t("community.kind.\(chain.kind)"))).font(.caption).foregroundStyle(tokens.accent)
      Text(chain.title).font(.headline).foregroundStyle(tokens.textPrimary)
      if let description = chain.description { Text(description).font(.subheadline).foregroundStyle(tokens.textSecondary) }
      AppProgressBar(value: Double(min(chain.total, chain.goal)), total: Double(chain.goal), color: tokens.accent)
        .accessibilityLabel(t("community.progress", ["total": chain.total, "goal": chain.goal]))
      Text(t("community.progress", ["total": chain.total, "goal": chain.goal])).font(.subheadline).tabularNumbers()
      Text(t("community.contributors", ["mine": chain.myTotal, "people": chain.participants])).font(.footnote).foregroundStyle(tokens.textSecondary)
      if let failure { Text(failure).font(.footnote).foregroundStyle(.red) }
      if chain.closed {
        Text(t("community.closed")).font(.footnote).foregroundStyle(tokens.textSecondary)
      } else if chain.total >= chain.goal {
        Text(t("community.done")).font(.footnote.weight(.semibold)).foregroundStyle(tokens.accent)
      } else {
        InputField(label: t("community.amount"), text: $amount, keyboard: .numberPad, maxLength: 7)
          .disabled(saving || operation != nil)
        AppButton(title: t(operation == nil ? "community.contribute" : "common.retry"), variant: .outline,
                  loading: saving, disabled: !(1...1_000_000).contains(count)) {
          let value = count
          let current = operation ?? UUID()
          operation = current
          saving = true
          failure = nil
          Task {
            defer { saving = false }
            do {
              let updated = try await OrganizationAPI.contribute(orgId, to: chain.id, amount: value, operation: current)
              operation = nil
              amount = ""
              onSaved(updated)
            } catch let api as APIError where api.status == 409 {
              operation = nil
              if await onRefresh() == false { failure = t("community.refresh") }
            } catch {
              failure = OrganizationAPI.errorText(error)
            }
          }
        }
      }
    }
    .foregroundStyle(tokens.textPrimary)
  }
}
