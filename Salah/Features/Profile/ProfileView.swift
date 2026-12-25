import PhotosUI
import SwiftUI

/// Profil. RN: screens/user/ProfileScreen.tsx
struct ProfileView: View {
  @Environment(\.tokens) private var tokens
  @State private var editing = false
  @State private var firstName = ""
  @State private var lastName = ""
  @State private var username = ""
  @State private var phone = ""
  @State private var gender: String?
  @State private var saving = false
  @State private var usernameError: String?
  @State private var editError: String?
  @State private var uploading = false
  @State private var photoItem: PhotosPickerItem?
  @State private var photoPickerShown = false
  @State private var localAvatar: UIImage?

  var body: some View {
    let user = AuthStore.shared.user
    VStack(spacing: 0) {
      StandardHeader(title: t("profile.title")) {
        if !editing {
          Button {
            Haptics.impact(.light)
            fillForm(AuthStore.shared.user)
            usernameError = nil
            editError = nil
            editing = true
          } label: {
            Ionicon("pencil", size: 20, color: tokens.accent)
              .frame(width: 44, height: 44)
              .contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("profile.editInfo"))
        }
      }
      ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 0) {
          hero(user)
            .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14)

          if let user { PlusEntry(id:user.id,account:PlusFeature.academy.required || AppControlStore.shared.snapshot.plus?.program == false).id(user.id) }
          BadgeShowcase().tourAnchor("profile.badges").padding(.horizontal, 14).padding(.bottom, 0)

          sectionTitle(t("profile.personalInfo"))
          personalInfo(user).padding(.horizontal, 14)

          if user != nil {
            sectionTitle(t("offline.statusTitle"))
            syncStatus.padding(.horizontal, 14)
          }

          sectionTitle(t("profile.appearance"))
          themeRow.tourAnchor("profile.theme").padding(.horizontal, 14)

          sectionTitle(t("profile.settings"))
          settingsMenu(isAdmin: user?.roles?.contains("admin") == true)
            .tourAnchor("profile.menu").padding(.horizontal, 14).padding(.bottom, 56)
        }
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await load() }
      .tourScroll(proxy, top: nil)
      }
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    .fullScreenCover(isPresented: $editing) {
      editScreen
        .environment(\.tokens, tokens)
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
    }
    .overlay { if uploading { UploadOverlay(message: t("profile.uploading")) } }
    .task { await load() }
    // İlk açılışta bir kez (giriş isteyen ekran).
    .task(id: TourStore.shared.replayNonce) {
      guard AuthStore.shared.isAuthenticated else { return }
      await TourStore.shared.startIfNeeded(.profile) {
        TourStore.shared.anchors["profile.badges"] != nil && HomeNavigation.shared.path.last == .profile && !editing && !photoPickerShown && !uploading
      }
    }
    .onChange(of: photoItem) { _, item in
      guard let item else { return }
      Task { await upload(item) }
    }
  }

  // MARK: - Sections

  private func sectionTitle(_ text: String) -> some View {
    SectionLabel(text, decorated: false).padding(.horizontal, 18).padding(.top, 20)
  }

  private func initials(_ user: AuthUser?) -> String {
    let a = user?.firstName?.trimmingCharacters(in: .whitespaces).first.map(String.init) ?? ""
    let b = user?.lastName?.trimmingCharacters(in: .whitespaces).first.map(String.init) ?? ""
    return (a + b).uppercased()
  }

  private func hero(_ user: AuthUser?) -> some View {
    let heroColor = tokens.heroBand
    let stats = GamificationStore.shared.stats
    let earned = BadgeShowcase.earnedBadges(GamificationStore.shared)
    let total = BadgeShowcase.totalCount(GamificationStore.shared)
    let ini = initials(user)
    let fullName = "\(user?.firstName ?? "") \(user?.lastName ?? "")"
    return VStack(spacing: 0) {
      HStack(spacing: 16) {
        ZStack(alignment: .bottomTrailing) {
          Group {
            if let localAvatar {
              Image(uiImage: localAvatar).resizable().scaledToFill()
            } else if let raw = user?.avatarUrl, let url = URL(string: raw) {
              RemoteImage(url: url) { avatarPlaceholder(ini) }
            } else {
              avatarPlaceholder(ini)
            }
          }
          .frame(width: 68, height: 68)
          .background(.white.opacity(0.14))
          .clipShape(.circle)
          .padding(3)
          .overlay(Circle().stroke(Gold.s300, lineWidth: 3))
          .frame(width: 80, height: 80)

          // PhotosPicker'ın etiket kapanışı ana aktör dışında çalışır (Xcode 27 uyarısı); düğme + düzenleyici aynı seçiciyi açar.
          Button {
            Haptics.impact(.light)
            photoPickerShown = true
          } label: {
            Ionicon("camera", size: 16, color: heroColor)
              .frame(width: 32, height: 32)
              .background(Gold.s300, in: .circle)
              .overlay(Circle().stroke(heroColor, lineWidth: 3))
          }
          .buttonStyle(PressableStyle())
          .photosPicker(isPresented: $photoPickerShown, selection: $photoItem, matching: .images)
          .disabled(uploading)
          .accessibilityLabel(t("profile.changePhoto"))
          .offset(x: 4, y: 4)
        }

        VStack(alignment: .leading, spacing: 4) {
          Text(fullName)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(2)
          if let name = user?.username, !name.isEmpty {
            Text(verbatim: "@\(name)")
              .font(.system(size: 15, weight: .medium))
              .foregroundStyle(tokens.heroMuted)
              .lineLimit(1)
          }
          if let last = earned.last {
            HStack(spacing: 5) {
              Ionicon("ribbon", size: 13, color: Gold.s300)
              Text(last.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Gold.s300)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(0.10), in: .capsule)
            .padding(.top, 4)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }

      Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
        .padding(.top, 18)

      HStack(spacing: 0) {
        heroStat("\(stats?.current_streak ?? 0)", t("profile.currentStreak"), Gold.s300)
        Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 36)
        heroStat("\(stats?.highest_streak ?? 0)", t("profile.longestStreak"), .white)
        Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 36)
        heroStat("\(earned.count)/\(total)", t("profile.badgeCount"), .white)
      }
      .padding(.top, 14)
    }
    .padding(.top, 22)
    .padding(.horizontal, 20)
    .padding(.bottom, 18)
    .frame(maxWidth: .infinity)
    .background(heroColor)
    .overlay(alignment: .topTrailing) {
      ZStack {
        Circle().stroke(.white.opacity(0.08), lineWidth: 1).frame(width: 200, height: 200)
        Circle().stroke(.white.opacity(0.08), lineWidth: 1).frame(width: 120, height: 120)
      }
      .frame(width: 200, height: 200)
      .offset(x: 70, y: -70)
      .allowsHitTesting(false)
    }
    .clipShape(.rect(cornerRadius: 24))
  }

  private func heroStat(_ value: String, _ label: String, _ color: Color) -> some View {
    VStack(spacing: 2) {
      Text(verbatim: value)
        .font(.system(size: 22, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(color)
      Text(label)
        .font(.system(size: 12))
        .foregroundStyle(tokens.heroMuted)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity)
  }

  private func avatarPlaceholder(_ initials: String) -> some View {
    Group {
      if initials.isEmpty {
        Ionicon("person", size: 34, color: .white)
      } else {
        Text(initials).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func personalInfo(_ user: AuthUser?) -> some View {
    let rows: [(String, String, String)] = [
      ("person-outline", t("profile.fullName"), "\(user?.firstName ?? "-") \(user?.lastName ?? "")"),
      ("at-circle-outline", t("profile.username"), user?.username.flatMap { $0.isEmpty ? nil : "@\($0)" } ?? "-"),
      ("call-outline", t("profile.phone"), user?.phone.flatMap { $0.isEmpty ? nil : $0 } ?? "-"),
      ("mail-outline", t("profile.email"), user?.email ?? "-"),
      ("person-outline", t("profile.gender"), user?.gender == "erkek" ? t("profile.male") : user?.gender == "kadin" ? t("profile.female") : "-"),
    ]
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        if index > 0 { RowDivider(leading: 66) }
        infoRow(row.0, row.1, row.2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .appPanel(tokens)
  }

  private func infoRow(_ icon: String, _ label: String, _ value: String) -> some View {
    HStack(spacing: 12) {
      PlainMenuIcon(icon: icon, size: 32)
      VStack(alignment: .leading, spacing: 3) {
        Text(label).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
        Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .fixedSize(horizontal: false, vertical: true)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 16).padding(.vertical, 11)
    .accessibilityElement(children: .combine)
  }

  private var syncStatus: some View {
    let status = SyncStatus.shared
    let online = NetworkMonitor.shared.isOnline
    let pending = status.pending
    let last = status.lastSyncedAt.map {
      t("offline.lastSync", ["time": $0.formatted(.dateTime.day().month().hour().minute().locale(Localizer.shared.locale))])
    }
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 12) {
        PlainMenuIcon(icon: !online ? "cloud-offline-outline" : pending > 0 ? "cloud-upload-outline" : "cloud-done-outline", size: 32)
        VStack(alignment: .leading, spacing: 3) {
          Text(pending > 0 ? t("offline.waiting", ["count": pending]) : t("offline.allSynced"))
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          // Bekleyen yokken "Henüz eşitlenmedi" üst satırla çelişirdi.
          if let line = last ?? (pending > 0 ? t("offline.neverSynced") : nil) {
            Text(line).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityElement(children: .combine)
      if pending > 0 && online {
        AppButton(title: t(status.isSyncing ? "offline.syncing" : "offline.syncNow"), variant: .secondary) {
          Task { await status.syncNow() }
        }
        .disabled(status.isSyncing)
        .padding(.top, 10.5)
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 11)
    .appPanel(tokens)
  }

  private var editScreen: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("profile.editInfo"), onBack: { if !saving { editing = false } })
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Card {
            InputField(label: t("profile.firstName"), placeholder: t("profile.firstNamePlaceholder"), text: $firstName, contentType: .givenName)
            InputField(label: t("profile.lastName"), placeholder: t("profile.lastNamePlaceholder"), text: $lastName, contentType: .familyName)
            genderPicker
          }
          Card {
            InputField(label: t("profile.username"), placeholder: t("profile.usernamePlaceholder"), text: $username,
                       keyboard: .asciiCapable, error: usernameError, contentType: .username)
              .onChange(of: username) { _, _ in usernameError = nil }
            InputField(label: t("profile.phone"), placeholder: "+90 555 123 45 67", text: $phone, keyboard: .phonePad, contentType: .telephoneNumber)
            if let editError { Text(editError).font(.footnote).foregroundStyle(.red) }
          }
        }
        .disabled(saving)
        .padding(16)
      }
      .scrollDismissesKeyboard(.interactively)
      .scrollIndicators(.hidden)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        AppButton(title: t("common.save"), loading: saving) { Task { await save() } }
          .padding(.horizontal, 16).padding(.vertical, 12)
          .background(tokens.surface)
      }
    }
    .learnBackground()
  }

  private var genderPicker: some View {
    VStack(alignment: .leading, spacing: 7) {
      FieldLabel(t("profile.gender"))
      HStack(spacing: 8) {
        ForEach([("erkek", "profile.male"), ("kadin", "profile.female")], id: \.0) { value, key in
          let selected = gender == value
          Button {
            Haptics.impact(.light)
            gender = selected ? nil : value
          } label: {
            HStack(spacing: 6) {
              Ionicon(selected ? "checkmark-circle" : "ellipse-outline", size: 17,
                      color: selected ? tokens.accent : tokens.textSecondary)
              Text(t(key)).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected ? tokens.accentSoft : tokens.surface, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? tokens.accent : tokens.line, lineWidth: 1))
            .contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      if gender == "kadin" {
        Text(t("profile.ozelGunHint")).font(.footnote).foregroundStyle(tokens.textSecondary)
      }
    }
  }

  private var themeRow: some View {
    let dark = tokens.isDark
    return HStack(spacing: 0) {
      ForEach([false, true], id: \.self) { isDarkSegment in
        let selected = dark == isDarkSegment
        Button {
          guard !selected else { return }
          Haptics.impact(.medium)
          ThemeStore.shared.toggle()
        } label: {
          HStack(spacing: 7) {
            Ionicon(isDarkSegment ? "moon" : "sunny", size: 18, color: selected ? (dark ? Gold.s300 : Gold.s600) : tokens.textSecondary)
            Text(t(isDarkSegment ? "profile.themeDarkShort" : "profile.themeLightShort"))
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(selected ? (dark ? Gold.s300 : Gold.s600) : tokens.textSecondary)
          }
          .frame(maxWidth: .infinity)
          .frame(height: 44)
          .background(selected ? (tokens.pick(Forest.s800, Color.white, styled: tokens.fill)) : Color.clear, in: .rect(cornerRadius: 14))
          .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .padding(4)
    .background(tokens.canvas, in: .rect(cornerRadius: 17))
    .padding(6)
    .frame(maxWidth: .infinity)
    .appPanel(tokens)
  }

  private func settingsMenu(isAdmin: Bool) -> some View {
    let items: [(icon: String, key: String, route: HomeRoute)] = [
      ("settings-outline", "appSettings", .settings),
      ("lock-closed-outline", "changePassword", .changePassword),
      ("mail-outline", "changeEmail", .changeEmail),
      ("person-circle-outline", "account", .account),
    ]
    return VStack(spacing: 0) {
      ForEach(Array(items.enumerated()), id: \.element.key) { index, item in
        if index > 0 { RowDivider(leading: 66) }
        menuRow(icon: item.icon, title: t("profile.menu.\(item.key)"), sub: t("profile.menu.\(item.key)Sub"), route: item.route, gold: false)
      }
      if isAdmin {
        RowDivider(leading: 66)
        menuRow(icon: "shield-checkmark", title: t("profile.adminPanel"), sub: t("profile.adminSub"), route: .admin, gold: true)
      }
    }
    .frame(maxWidth: .infinity)
    .appPanel(tokens)
    .clipShape(.rect(cornerRadius: 22))
  }

  private func menuRow(icon: String, title: String, sub: String, route: HomeRoute, gold: Bool) -> some View {
    return Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(route)
    } label: {
      HStack(spacing: 12) {
        PlainMenuIcon(icon: icon, size: 36, tint: gold ? tokens.gold : tokens.accent)
        VStack(alignment: .leading, spacing: 1) {
          Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(sub).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkFaint)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(minHeight: 64)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  // MARK: - Actions

  private func fillForm(_ user: AuthUser?) {
    firstName = user?.firstName ?? ""
    lastName = user?.lastName ?? ""
    username = user?.username ?? ""
    phone = user?.phone ?? ""
    gender = user?.gender
  }

  private func load() async {
    await AuthStore.shared.refreshUser()
  }

  private func save() async {
    guard !saving else { return }
    saving = true
    editError = nil
    defer { saving = false }
    do {
      let trimmed = phone.trimmingCharacters(in: .whitespacesAndNewlines)
      let loginName = username.trimmingCharacters(in: .whitespacesAndNewlines)
      let changedUsername = loginName == (AuthStore.shared.user?.username ?? "") ? nil : loginName
      try await UserAPI.updateProfile(firstName: firstName, lastName: lastName, username: changedUsername, phone: trimmed.isEmpty ? nil : trimmed, gender: gender)
      await AuthStore.shared.refreshUser()
      editing = false
      AppAlert.success(t("common.success"), t("profile.updated"))
    } catch let error as APIError where error.status == 409 {
      usernameError = t("profile.usernameTaken")
    } catch {
      editError = t("profile.updateFailed")
    }
  }

  private func upload(_ item: PhotosPickerItem) async {
    defer { photoItem = nil }
    guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
      AppAlert.error(t("common.error"), t("profile.imagePickFailed"))
      return
    }
    // RN: kare kırpma + 0.8 kalite. Kenar 1024'e sığdırılır.
    let square = image.squareCropped(maxSide: 1024)
    guard let jpeg = square.jpegData(compressionQuality: 0.8) else { return }
    localAvatar = square
    uploading = true
    defer { uploading = false }
    do {
      try await UserAPI.uploadAvatar(jpeg: jpeg)
      await AuthStore.shared.refreshUser()
      localAvatar = nil
      AppAlert.success(t("common.success"), t("profile.avatarUploaded"))
    } catch {
      localAvatar = nil
      AppAlert.error(t("common.error"), t("profile.avatarUploadFailed"))
    }
  }
}

extension UIImage {
  /// Ortadan kare kırpar ve kenarı `maxSide`'a küçültür.
  func squareCropped(maxSide: CGFloat) -> UIImage {
    let side = min(size.width, size.height)
    let target = min(side, maxSide)
    let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target))
    return renderer.image { _ in
      let scale = target / side
      draw(in: CGRect(x: -origin.x * scale, y: -origin.y * scale, width: size.width * scale, height: size.height * scale))
    }
  }
}

/// Kazanılan rozetler ve sıradaki seri rozetine ilerleme. RN: components/gamification/BadgeShowcase.tsx
struct BadgeShowcase: View {
  @Environment(\.tokens) private var tokens

  private static let streakTiers: [(value: Int, id: String)] = [
    (3, "seri_3_gun"), (7, "seri_7_gun"), (14, "seri_14_gun"), (30, "seri_30_gun"), (100, "seri_100_gun"),
  ]

  /// Kazanılan rozetler (sunucu sırasıyla; sonuncusu en son kazanılandır).
  static func earnedBadges(_ store: GamificationStore) -> [(id: String, name: String, icon: String)] {
    let all = objects(store.allBadges)
    guard case .array(let rows)? = store.badges else { return [] }
    return rows.compactMap { row in
      guard let id = row["badge_id"]?.stringValue else { return nil }
      let detail = row["details"] ?? all[id]
      guard let detail else { return nil }
      return (id, badgeName(id, detail["name"]?.stringValue ?? id), detail["icon"]?.stringValue ?? "ribbon")
    }
  }

  static func totalCount(_ store: GamificationStore) -> Int { objects(store.allBadges).count }

  var body: some View {
    let store = GamificationStore.shared
    let all = Self.objects(store.allBadges)
    let earned = Self.earnedBadges(store)
    let earnedIds = Set(earned.map(\.id))
    let streak = store.stats?.current_streak ?? 0
    let next = Self.streakTiers.first { !earnedIds.contains($0.id) && streak < $0.value }
    let dark = tokens.isDark
    let goldBg = dark ? Color(hex: 0x3d3418) : Gold.s50

    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 7) {
        Text(t("badges.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Spacer(minLength: 8)
        Text(verbatim: "\(earned.count)/\(all.count)")
          .font(.system(size: 12, weight: .semibold))
          .monospacedDigit()
          .foregroundStyle(dark ? Gold.s300 : Gold.s700)
          .padding(.horizontal, 9)
          .padding(.vertical, 3)
          .background(goldBg, in: .capsule)
      }

      if earned.isEmpty {
        HStack(spacing: 10.5) {
          Ionicon("lock-closed", size: 18, color: tokens.inkFaint)
          Text(t("badges.empty")).font(.system(size: 10.5)).foregroundStyle(tokens.textSecondary)
          Spacer(minLength: 0)
        }
        .padding(10.5)
        .background(tokens.pick(Forest.s800, Forest.s50, styled: tokens.fill), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .padding(.top, 14)
      } else {
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: 14) {
            ForEach(earned, id: \.id) { badge in
              VStack(spacing: 6) {
                Ionicon(badge.icon, size: 24, color: tokens.gold)
                  .frame(width: 52, height: 52)
                  .background(goldBg, in: .circle)
                Text(badge.name)
                  .font(.system(size: 11, weight: .semibold))
                  .foregroundStyle(tokens.textSecondary)
                  .multilineTextAlignment(.center)
                  .lineLimit(2)
              }
              .frame(width: 64)
            }
          }
          .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.top, 14)
      }

      if let next, let detail = all[next.id] {
        VStack(spacing: 8) {
          HStack(spacing: 10) {
            Ionicon(detail["icon"]?.stringValue ?? "ribbon", size: 17, color: tokens.gold)
              .frame(width: 34, height: 34)
              .background(goldBg, in: .circle)
            VStack(alignment: .leading, spacing: 0) {
              Text(t("badges.next")).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.textSecondary)
              Text(Self.badgeName(next.id, detail["name"]?.stringValue ?? next.id))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tokens.textPrimary)
            }
            Spacer()
            Text(verbatim: "\(streak)/\(next.value)")
              .font(.system(size: 12, weight: .semibold))
              .monospacedDigit()
              .foregroundStyle(tokens.textSecondary)
          }
          ProgressBar(fraction: Double(streak) / Double(next.value), height: 6, fill: Gold.s400)
        }
        .padding(12)
        .background(tokens.canvas, in: .rect(cornerRadius: 16))
        .padding(.top, 14)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .appPanel(tokens)
    .task { if store.badges == nil { await store.fetchStats() } }
  }

  /// Rozet adı seçili dilde (backend Türkçe döndürür; id ile eşlenir).
  private static func badgeName(_ id: String, _ fallback: String) -> String {
    let key = "badges.names.\(id)"
    let s = t(key)
    return s == key ? fallback : s
  }

  private static func objects(_ value: JSONValue?) -> [String: JSONValue] {
    if case .object(let o)? = value { return o }
    return [:]
  }
}
