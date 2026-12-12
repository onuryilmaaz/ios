import SwiftUI

/// Dernek sayfası: başlık, istatistik, duyurular, etkinlikler, hatimler, yönetim ve ayarlar.
struct OrganizationView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let id: String
  /// Derneğim ekranına gömülü: ayrılınca ekran kapanmaz, katılma seçenekleri görünür.
  var embedded = false
  @State private var page: OrgModels.Page?
  @State private var failed = false
  @State private var attempt = 0
  @State private var appeared = false
  @State private var joiningHatim: String?
  @State private var startingHatim = false

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: page?.membership.org.name ?? t("orgs.title"))
      if let page {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            cover(page)
            OrgContactCard(contact: page.membership.org.contact)
            announcements(page.announcements)
            events(page.events)
            // Dernek hatimleri şimdilik gizli (karar 2026-12-12); geri açmak için bu satırı etkinleştir.
            // hatims(page.hatims, role: page.membership.role)
            management(page)
            settings(page)
          }
          .padding(14).padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      } else if failed {
        Spacer()
        VStack(spacing: 16) {
          Text(t("orgs.error.failed")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
          AppButton(title: t("common.retry")) { attempt += 1 }.frame(width: 180)
        }
        Spacer()
      } else {
        ProgressView().tint(tokens.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
    .task(id: attempt) { await load() }
    .onAppear {
      if appeared { attempt += 1 }
      appeared = true
    }
  }

  // MARK: Bölümler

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
    let band = tokens.isDark ? Accent.s900 : Accent.s800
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
    }
    .frame(maxWidth: .infinity)
    .background(tokens.surface)
    .clipShape(.rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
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
        VStack(alignment: .leading, spacing: 3) {
          Text(t("orgs.eventKind.\(item.kind)")).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.accent)
          Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          if let description = item.description, !description.isEmpty {
            Text(description).font(.system(size: 14)).lineSpacing(2).foregroundStyle(tokens.textPrimary)
          }
          Text([OrgFormat.date(item.startsAt, time: true), item.place ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "))
            .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
      }
    }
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
              Text(t("orgs.hatim")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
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
                ProgressView().tint(tokens.onAccent)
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
    Card {
      section("color-palette-outline", "orgs.settingsLook")
      Toggle(isOn: Binding(get: { OrganizationStore.shared.orgView }, set: { Haptics.impact(.medium); OrganizationStore.shared.setOrgView($0) })) {
        VStack(alignment: .leading, spacing: 3) {
          Text(t("orgs.view.title")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          Text(t("orgs.view.sub")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        }
      }
      .tint(tokens.accent)
      Divider().overlay(tokens.line).padding(.vertical, 6)
      Toggle(isOn: Binding(get: { OrganizationStore.shared.logoVisible }, set: { Haptics.impact(.medium); OrganizationStore.shared.setLogoVisible($0) })) {
        VStack(alignment: .leading, spacing: 3) {
          Text(t("orgs.showLogo")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          Text(t("orgs.showLogoHint")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        }
      }
      .tint(tokens.accent)
      watermarkToggle("orgs.watermarkWidgets", isOn: OrganizationStore.shared.watermarkWidgets) { OrganizationStore.shared.setWatermarkWidgets($0) }
      watermarkToggle("orgs.watermarkWatch", isOn: OrganizationStore.shared.watermarkWatch) { OrganizationStore.shared.setWatermarkWatch($0) }
      Text(t("orgs.watermarkHint")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
    Card {
      section("shield-checkmark-outline", "orgs.settingsPrivacy")
      Toggle(isOn: Binding(get: { membership.shareLearn }, set: { on in Haptics.impact(.medium); Task { await setShareLearn(on) } })) {
        VStack(alignment: .leading, spacing: 3) {
          Text(t("orgs.shareLearn")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          Text(t("orgs.shareLearnSub")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        }
      }
      .tint(tokens.accent)
      if !(org.city ?? "").isEmpty {
        Divider().overlay(tokens.line).padding(.vertical, 6)
        quiet("orgs.setLocation", color: tokens.accent) { setLocation(org) }
      }
      Text(t("orgs.privacy")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 10)
    }
    if OrgLogic.canLeave(membership.role) {
      quiet("orgs.leave", color: tokens.danger) {
        AppAlert.confirm(t("orgs.leave"), t("orgs.leaveConfirm", ["name": org.name]), destructive: true) { await leave() }
      }
      .padding(.horizontal, 4)
    }
  }

  /// Filigran anahtarı: "logoyu göster" kapalıyken pasif.
  private func watermarkToggle(_ key: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
    Toggle(isOn: Binding(get: { isOn }, set: { Haptics.impact(.medium); set($0) })) {
      Text(t(key)).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
    }
    .tint(tokens.accent)
    .disabled(!OrganizationStore.shared.logoVisible)
    .padding(.top, 10)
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

  private func load() async {
    failed = false
    do {
      let result = try await OrganizationAPI.page(id)
      if Task.isCancelled { return }
      page = result
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      if page == nil { failed = true }
    }
  }

  private func setShareLearn(_ on: Bool) async {
    do {
      let membership = try await OrganizationAPI.setShareLearn(id, on)
      page?.membership = membership
      OrganizationStore.shared.update(membership)
    } catch {
      Haptics.notify(.error)
      Toast.error(t("common.error"), OrganizationAPI.errorText(error))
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

  private func setLocation(_ org: OrgModels.Summary) {
    guard let place = OrgLogic.location(city: org.city, district: org.district) else {
      Toast.warning(t("orgs.locationNotFound"))
      return
    }
    let name = Locations.displayName(Locations.district(place.districtId)?.name ?? org.city ?? "")
    AppAlert.confirm(t("orgs.setLocation"), t("orgs.setLocationConfirm", ["place": name])) {
      Locations.select(stateId: place.stateId, districtId: place.districtId, source: "manual")
      Haptics.notify(.success)
      Toast.success(t("orgs.locationSet"))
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
