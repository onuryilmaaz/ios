import SwiftUI

// Yönetim paneli. RN: screens/admin/* ve modules/admin/admin.api.ts.
// Metinler RN'deki gibi yalnız Türkçe (CLAUDE.md: admin ekranları çevrilmez).

struct AdminUser: Decodable, Identifiable, Equatable {
  let id: String
  let email: String
  var username: String?
  var roles: [String]?
  var firstName: String?
  var lastName: String?
  var isActive: Bool?
  var isPremium: Bool?
  var premiumUntil: String?
  var avatarUrl: String?
  var organizations: [AdminUserOrg]?
  var createdAt: String?
  /// ISO kodu ya da ad; bildirim kaydı olmayan hesapta boş.
  var country: String?

  /// İki harfli ülke kodunun bayrağı; kod değilse nil.
  var flag: String? {
    guard let code = country?.uppercased(), code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) else { return nil }
    return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
  }
}

struct AdminUserOrg: Decodable, Identifiable, Equatable {
  let id: String
  let name: String
  var logoUrl: String?
  var role: String?
  var status: String?
  var joinedAt: String?

  var pending: Bool { status == "pending" }
  var roleLabel: String {
    switch role {
    case "owner": return "Sahip"
    case "admin": return "Yönetici"
    case "teacher": return "Hoca"
    default: return "Üye"
    }
  }
  var summary: OrgModels.Summary {
    OrgModels.Summary(id: id, slug: id, name: name, logoUrl: logoUrl, color: "forest", joinMode: "open")
  }
}

struct AdminRole: Decodable, Identifiable, Equatable {
  let id: String
  let name: String
}

enum AdminAPI {
  struct UserList: Decodable {
    let users: [AdminUser]
    let total: Int
    let page: Int
    let totalPages: Int
  }

  /// `[...]` ya da `{ roles: [...] }`.
  static func roles() async throws -> [AdminRole] {
    let data = try await send("GET", "/admin/roles")
    return try decodeRoles(data)
  }

  static func decodeRoles(_ data: Data) throws -> [AdminRole] {
    struct Wrapped: Decodable { let roles: [AdminRole] }
    if let list = try? JSONDecoder().decode([AdminRole].self, from: data) { return list }
    return try JSONDecoder().decode(Wrapped.self, from: data).roles
  }

  /// `{...}` ya da `{ user: {...} }`.
  static func user(_ id: String) async throws -> AdminUser {
    let data = try await send("GET", "/admin/users/\(encode(id))")
    return try decodeUser(data)
  }

  static func decodeUser(_ data: Data) throws -> AdminUser {
    struct Wrapped: Decodable { let user: AdminUser }
    if let w = try? JSONDecoder().decode(Wrapped.self, from: data) { return w.user }
    return try JSONDecoder().decode(AdminUser.self, from: data)
  }

  static func sessionCount(_ id: String) async -> Int {
    guard let data = try? await send("GET", "/admin/users/\(encode(id))/sessions"),
      let value = try? JSONDecoder().decode(JSONValue.self, from: data)
    else { return 0 }
    if case .array(let list) = value { return list.count }
    if case .array(let list)? = value["sessions"] { return list.count }
    return 0
  }

  static func encode(_ s: String) -> String {
    s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
  }

  static func users(page: Int, search: String, org: String? = nil) async throws -> UserList {
    var path = "/admin/users?page=\(page)&limit=20"
    if let org, !org.isEmpty { path += "&org=\(encode(org))" }
    if !search.isEmpty { path += "&search=\(encode(String(search.prefix(100))))" }
    return try JSONDecoder().decode(UserList.self, from: await send("GET", path))
  }

  @discardableResult
  static func send(_ method: String, _ path: String, body: JSONValue? = nil) async throws -> Data {
    #if DEBUG
    if DebugLaunch.adminPreview { return try AdminPreview.response(method, path) }
    #endif
    guard AuthStore.shared.user?.roles?.contains("admin") == true else {
      throw APIError.http(status: 403, body: Data())
    }
    return try await APIClient.shared.send(method, path, body: body)
  }

  /// Sunucu bu işlemi yalnız e-posta koduyla açılan panel oturumunda yapar (`MFA_REQUIRED`): panel önerilir.
  static func offerPanel(_ error: any Error) -> Bool {
    guard needsPanel(error) else { return false }
    AppAlert.confirm("Web paneli gerekli", "Bu işlem yalnız e-posta koduyla girilen web panelinden yapılabilir.", confirmText: "Paneli aç", cancelText: "Vazgeç") {
      HomeNavigation.shared.path.append(.panelWeb(nil))
    }
    return true
  }

  static func needsPanel(_ error: any Error) -> Bool {
    guard case .http(403, let body)? = error as? APIError,
      case .object(let fields)? = try? JSONDecoder().decode(JSONValue.self, from: body) else { return false }
    return fields["code"] == .string("MFA_REQUIRED")
  }
}

/// RN Dashboard ve kart içi ekran ortak kabuğu.
struct AdminScreen<Content: View>: View {
  @Environment(\.tokens) private var tokens
  let title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: title)
      if AuthStore.shared.user?.roles?.contains("admin") == true || DebugLaunch.adminPreview {
        content
      } else {
        Spacer()
        EmptyState(icon: "lock-closed-outline", title: "Erişim Yok", message: "Bu ekran için yönetici yetkisi gerekiyor.")
        Spacer()
      }
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
  }
}

private let red = Color(hex: 0xdc2626)

// MARK: - Ortak parçalar

private let cardRadius: CGFloat = 22
private let innerRadius: CGFloat = 14

private extension View {
  func adminCard() -> some View { modifier(AdminCardStyle()) }
  /// Satır satır çizilen kartın bir dilimi.
  func adminCardSegment(first: Bool, last: Bool) -> some View { modifier(AdminCardSegmentStyle(first: first, last: last)) }
}

private struct AdminCardStyle: ViewModifier {
  @Environment(\.tokens) private var tokens
  func body(content: Content) -> some View {
    content
      .background(tokens.surface, in: .rect(cornerRadius: cardRadius))
      .overlay(RoundedRectangle(cornerRadius: cardRadius).stroke(tokens.line, lineWidth: 1))
  }
}

private struct AdminCardSegmentStyle: ViewModifier {
  @Environment(\.tokens) private var tokens
  let first: Bool
  let last: Bool
  func body(content: Content) -> some View {
    let top = first ? cardRadius : 0, bottom = last ? cardRadius : 0
    let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top)
    content
      .background(tokens.surface, in: shape)
      // Ara dilimlerde üst/alt çizgi taşırılıp kırpılır; yalnız yanlar kalır.
      .overlay { shape.strokeBorder(tokens.line, lineWidth: 1).padding(.top, first ? 0 : -2).padding(.bottom, last ? 0 : -2) }
      .clipped()
  }
}

/// Kart dışı bölüm başlığı, isteğe bağlı sayı kapsülü.
private struct SectionTitle: View {
  @Environment(\.tokens) private var tokens
  let text: String
  var count: Int?

  var body: some View {
    HStack(spacing: 7) {
      Text(text.uppercased(with: Locale(identifier: "tr_TR")))
        .font(.system(size: 13, weight: .semibold)).tracking(0.3).foregroundStyle(tokens.textSecondary)
      if let count {
        Text("\(count)").font(.system(size: 11, weight: .semibold)).tabularNumbers()
          .foregroundStyle(tokens.textSecondary)
          .padding(.horizontal, 7).padding(.vertical, 2)
          .background(tokens.fill, in: .capsule)
      }
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Simge kabı: accent %12 zemin, accent simge.
private struct IconCircle: View {
  @Environment(\.tokens) private var tokens
  let name: String
  var size: CGFloat = 40

  var body: some View {
    Ionicon(name, size: size * 0.5, color: tokens.accent)
      .frame(width: size, height: size)
      .background(tokens.accent.opacity(0.12), in: .circle)
  }
}

private struct AdminChip: View {
  enum Style { case outline, accent, gold, danger }
  @Environment(\.tokens) private var tokens
  let text: String
  var style = Style.outline

  var body: some View {
    let dark = tokens.isDark
    let goldText = dark ? Gold.s300 : Gold.s700
    let (fg, bg, stroke): (Color, Color, Color) =
      switch style {
      case .outline: (tokens.textSecondary, .clear, tokens.line)
      case .accent: (tokens.accent, tokens.accent.opacity(0.12), .clear)
      case .gold: (goldText, Gold.s500.opacity(0.14), .clear)
      case .danger: (tokens.danger, tokens.danger.opacity(0.12), .clear)
      }
    Text(text)
      .font(.system(size: 12, weight: .medium)).lineLimit(1)
      .foregroundStyle(fg)
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background(bg, in: .capsule)
      .overlay(Capsule().stroke(stroke, lineWidth: stroke == .clear ? 0 : 1))
  }
}

private func initials(_ user: AdminUser) -> String {
  let f = user.firstName?.trimmingCharacters(in: .whitespaces).first
  let l = user.lastName?.trimmingCharacters(in: .whitespaces).first
  if f != nil || l != nil { return "\(f.map(String.init) ?? "")\(l.map(String.init) ?? "")".uppercased(with: Locale(identifier: "tr_TR")) }
  return user.email.first.map { String($0).uppercased() } ?? "?"
}

private func fullName(_ user: AdminUser) -> String {
  let name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
  return name.isEmpty ? "İsimsiz Kullanıcı" : name
}

/// Hesabın ülke bayrağı; ülke bilinmiyorsa hiçbir şey.
private struct CountryFlag: View {
  let user: AdminUser
  let size: CGFloat

  var body: some View {
    if let flag = user.flag, let code = user.country {
      Text(flag).font(.system(size: size)).fixedSize()
        .accessibilityLabel(Locale(identifier: "tr_TR").localizedString(forRegionCode: code) ?? code)
    }
  }
}

/// Profil fotoğrafı ya da baş harfler; premiumda gold halka.
private struct AdminAvatar: View {
  @Environment(\.tokens) private var tokens
  let user: AdminUser
  let size: CGFloat
  var onHero = false

  var body: some View {
    let premium = user.isPremium == true
    ZStack {
      if let url = user.avatarUrl, let u = URL(string: url) {
        RemoteImage(url: u, maxPixel: size * 3) { Color.clear }
          .frame(width: size, height: size)
          .clipShape(.circle)
      } else {
        Text(initials(user))
          .font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(onHero ? .white : tokens.accent)
          .frame(width: size, height: size)
          .background(onHero ? Color.white.opacity(0.14) : tokens.accent.opacity(0.12), in: .circle)
      }
    }
    .padding(premium ? 3 : 0)
    .overlay { if premium { Circle().stroke(onHero ? Gold.s300 : Gold.s500, lineWidth: 2) } }
    .overlay(alignment: .bottomTrailing) {
      if premium {
        Ionicon("star", size: size * 0.2, color: Gold.s700)
          .frame(width: max(14, size * 0.3), height: max(14, size * 0.3))
          .background(Gold.s300, in: .circle)
          .overlay(Circle().stroke(onHero ? (tokens.isDark ? Accent.s900 : Accent.s800) : tokens.surface, lineWidth: 1.5))
      }
    }
  }
}

private func dateText(_ s: String?, style: Date.FormatStyle = .dateTime.day().month(.wide).year()) -> String? {
  guard let s, let d = ISO8601DateFormatter.lenient(s) else { return nil }
  return d.formatted(style.locale(Locale(identifier: "tr_TR")))
}

// MARK: - Panel

struct AdminDashboardView: View {
  @Environment(\.tokens) private var tokens
  @State private var stats: JSONValue?
  @State private var loading = true
  @State private var failed = false

  var body: some View {
    AdminScreen(title: "Admin Paneli") {
      if AuthStore.shared.user?.roles?.contains("admin") == true {
        AppButton(title: t("orgs.adminWebPanel"), variant: .outline) {
          HomeNavigation.shared.path.append(.panelWeb(nil))
        }
        .padding(.horizontal, 14)
      }
      if loading && stats == nil {
        Spacer()
        ProgressView("Dashboard yükleniyor...").tint(tokens.accent)
        Spacer()
      } else if failed && stats == nil {
        Spacer()
        EmptyState(icon: "cloud-offline-outline", title: "Yükleme Hatası", message: "İstatistikler alınamadı") {
          AppButton(title: "Tekrar Dene") { Task { await load() } }.frame(width: 180)
        }
        Spacer()
      } else {
        ScrollView {
          VStack(spacing: 10) {
            if let users = stats?["users"] { hero(users).padding(.bottom, 4) }
            if let orgs = stats?["organizations"], let section = orgSection(orgs) { section }
            SectionTitle(text: "Yönetim").padding(.top, 4)
            VStack(spacing: 0) {
              menu("people-outline", "Kullanıcılar", "Kullanıcıları görüntüle ve yönet", .adminUsers)
              menuDivider
              menu("key-outline", "Roller", "Sistem rollerini yönet", .adminRoles)
              menuDivider
              menu("flag-outline", "Grup şikâyetleri", "Şikâyet edilen grup hatimlerini incele", .adminGroupReports)
              menuDivider
              menu("notifications-outline", "Bildirim planı", "Bu cihazda kurulu bildirimler ve ezan ayarları", .adminNotifications)
            }
            .adminCard()
          }
          .padding(14)
          .padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      }
    }
    .task { await load() }
  }

  private var menuDivider: some View {
    Rectangle().fill(tokens.line).frame(height: 1).padding(.leading, 68)
  }

  private func hero(_ users: JSONValue) -> some View {
    let bg = tokens.isDark ? Accent.s900 : Accent.s800
    let total = users["total"]?.intValue ?? 0
    let active = users["active"]?.intValue ?? 0
    let inactive = users["inactive"]?.intValue ?? 0
    let last24h = users["last24h"]?.intValue ?? 0
    let sessions = stats?["sessions"]?["active"]?.intValue ?? 0
    let barGreen = tokens.isDark ? Accent.s400 : Accent.s300
    let fraction = (active + inactive) > 0 ? Double(active) / Double(active + inactive) : 0
    return VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Toplam kullanıcı").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
        HStack(alignment: .lastTextBaseline, spacing: 10) {
          Text("\(total)").font(.system(size: 36, weight: .bold)).foregroundStyle(.white).tabularNumbers()
          if last24h > 0 {
            Text("+\(last24h) son 24 saat").font(.system(size: 12, weight: .semibold)).foregroundStyle(Gold.s300).tabularNumbers()
              .padding(.horizontal, 9).padding(.vertical, 4)
              .background(.white.opacity(0.12), in: .capsule)
          }
        }
      }
      VStack(alignment: .leading, spacing: 10) {
        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.18))
            Capsule().fill(barGreen).frame(width: geo.size.width * fraction)
          }
        }
        .frame(height: 8)
        HStack(spacing: 14) {
          legend("\(active)", "aktif", dot: barGreen)
          legend("\(inactive)", "pasif", dot: .white.opacity(0.18))
          Spacer()
          legend("\(sessions)", "oturum", dot: nil)
        }
      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(bg, in: .rect(cornerRadius: cardRadius))
  }

  private func legend(_ n: String, _ label: String, dot: Color?) -> some View {
    HStack(spacing: 5) {
      if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
      (Text(n).fontWeight(.semibold).foregroundStyle(.white) + Text(" \(label)").foregroundStyle(.white.opacity(0.75)))
        .font(.system(size: 12)).tabularNumbers()
    }
  }

  /// Dernekler bölümü; alan yoksa ya da bozuksa çizilmez.
  private func orgSection(_ orgs: JSONValue) -> AnyView? {
    guard let total = orgs["total"]?.intValue, let inOrgs = orgs["usersInOrgs"]?.intValue else { return nil }
    var rows: [(id: String, name: String, logo: String?, members: Int, pending: Int)] = []
    if case .array(let items)? = orgs["items"] {
      for item in items {
        guard let id = item["id"]?.stringValue, let name = item["name"]?.stringValue else { continue }
        rows.append((id, name, item["logoUrl"]?.stringValue, item["members"]?.intValue ?? 0, item["pending"]?.intValue ?? 0))
      }
    }
    let without = max(0, (stats?["users"]?["total"]?.intValue ?? 0) - inOrgs)
    let maxMembers = max(1, rows.map(\.members).max() ?? 1)
    return AnyView(
      VStack(spacing: 10) {
        HStack {
          SectionTitle(text: "Dernekler", count: total)
          Text("\(inOrgs) kullanıcı dernekte").font(.system(size: 12)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }
        .padding(.top, 4)
        VStack(spacing: 0) {
          ForEach(rows, id: \.id) { row in
            orgRow(title: row.name, members: row.members, pending: row.pending, fraction: Double(row.members) / Double(maxMembers),
              route: .adminUsersFiltered(org: row.id, title: row.name)) {
              OrgLogo(org: OrgModels.Summary(id: row.id, slug: row.id, name: row.name, logoUrl: row.logo, color: "forest", joinMode: "open"), size: 40)
            }
            Rectangle().fill(tokens.line).frame(height: 1).padding(.leading, 68)
          }
          orgRow(title: "Derneği olmayanlar", members: without, pending: 0, fraction: nil,
            route: .adminUsersFiltered(org: "none", title: "Derneği olmayanlar"), unit: "kullanıcı") {
            IconCircle(name: "person-outline", size: 40)
          }
        }
        .adminCard()
      })
  }

  private func orgRow<Leading: View>(
    title: String, members: Int, pending: Int, fraction: Double?, route: HomeRoute, unit: String = "üye",
    @ViewBuilder leading: () -> Leading
  ) -> some View {
    Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(route)
    } label: {
      HStack(spacing: 12) {
        leading()
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
            if pending > 0 {
              Circle().fill(Gold.s500).frame(width: 6, height: 6)
              Text("\(pending) onay").font(.system(size: 12)).foregroundStyle(tokens.isDark ? Gold.s300 : Gold.s600).lineLimit(1)
                .fixedSize()
            }
          }
          if let fraction {
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(tokens.line)
                Capsule().fill(tokens.accent).frame(width: max(4, geo.size.width * fraction))
              }
            }
            .frame(height: 4)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .trailing, spacing: 1) {
          Text("\(members)").font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
          Text(unit).font(.system(size: 11)).foregroundStyle(tokens.textSecondary)
        }
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  private func menu(_ icon: String, _ title: String, _ subtitle: String, _ route: HomeRoute) -> some View {
    Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(route)
    } label: {
      HStack(spacing: 12) {
        IconCircle(name: icon, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(subtitle).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  private func load() async {
    loading = true
    defer { loading = false }
    if let data = try? await AdminAPI.send("GET", "/admin/dashboard"), let value = try? JSONDecoder().decode(JSONValue.self, from: data) {
      stats = value
      failed = false
    } else {
      failed = true
    }
  }
}


// MARK: - Kullanıcılar

struct AdminUsersView: View {
  @Environment(\.tokens) private var tokens
  @State private var store: AdminUsersStore
  private let org: String?
  private let title: String

  init(org: String? = nil, title: String = "Kullanıcılar") {
    self.org = org
    self.title = title
    _store = State(initialValue: AdminUsersStore(org: org))
  }

  var body: some View {
    AdminScreen(title: title) {
      VStack(alignment: .leading, spacing: 0) {
        searchField
        if store.total > 0 {
          Text(org == nil ? "\(store.total) kullanıcı" : (org == "none" ? "\(store.total) kullanıcı" : "\(store.total) üye"))
            .font(.system(size: 12)).foregroundStyle(tokens.textSecondary).tabularNumbers().padding(.top, 8).padding(.horizontal, 4)
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 14)

      if store.failed { ErrorBanner(message: "Kullanıcı listesi alınamadı").padding(14) }

      ScrollView {
        LazyVStack(spacing: 0) {
          // Satırlar doğrudan LazyVStack'te: yalnız görünenler çizilir.
          ForEach(Array(store.users.enumerated()), id: \.element.id) { index, user in
            let last = index == store.users.count - 1
            VStack(spacing: 0) {
              row(user)
              if !last { Rectangle().fill(tokens.line).frame(height: 1).padding(.leading, 76) }
            }
            .adminCardSegment(first: index == 0, last: last)
            .onAppear { if index >= store.users.count - 5 { Task { await store.load(append: true) } } }
          }
          if store.loading || store.loadingMore { ProgressView().tint(tokens.accent).padding(.vertical, 14) }
          if store.users.isEmpty && !store.loading {
            EmptyState(
              icon: "people-outline", title: "Kullanıcı bulunamadı",
              message: store.search.trimmingCharacters(in: .whitespaces).isEmpty ? "Henüz sistemde kayıtlı kullanıcı yok" : "Aramanla eşleşen kullanıcı yok"
            )
            .padding(.top, 42)
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 84)
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await store.load() }
    }
    // Arama değişince 400 ms bekleyip baştan yükle (ilk açılışta da çalışır).
    .task(id: store.search) {
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled else { return }
      await store.load()
    }
  }

  private var searchField: some View {
    HStack(spacing: 10) {
      Ionicon("search", size: 18, color: tokens.inkSubtle)
      TextField("", text: $store.search, prompt: Text("Ad, soyad, kullanıcı adı veya e-posta ara...").foregroundStyle(tokens.inkSubtle))
        .font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .onChange(of: store.search) { _, v in if v.count > 100 { store.search = String(v.prefix(100)) } }
      if !store.search.isEmpty {
        Button { store.search = "" } label: { Ionicon("close-circle", size: 18, color: tokens.inkSubtle) }
          .buttonStyle(PressableStyle())
          .accessibilityLabel("Aramayı temizle")
      }
    }
    .padding(.horizontal, 16)
    .frame(height: 46)
    .background(tokens.surface, in: .capsule)
    .overlay(Capsule().stroke(tokens.line, lineWidth: 1))
  }

  /// Süzülen dernek önce gelir.
  private func sortedOrgs(_ list: [AdminUserOrg]?) -> [AdminUserOrg] {
    let all = list ?? []
    guard let org, org != "none" else { return all }
    return all.filter { $0.id == org } + all.filter { $0.id != org }
  }

  private func row(_ user: AdminUser) -> some View {
    let roles = (user.roles ?? []).filter { $0 != "user" }
    let orgs = sortedOrgs(user.organizations)
    return Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(.adminUser(user.id))
    } label: {
      HStack(alignment: .top, spacing: 12) {
        AdminAvatar(user: user, size: 44)
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 7) {
            Text(fullName(user)).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
            CountryFlag(user: user, size: 15)
            if user.isActive != true { AdminChip(text: "Pasif", style: .danger) }
          }
          Text(user.username.map { "@\($0)" } ?? user.email)
            .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(1)
          if !roles.isEmpty || !orgs.isEmpty {
            FlowLayout(spacing: 6) {
              ForEach(roles, id: \.self) { AdminChip(text: $0, style: .accent) }
              ForEach(orgs) { o in orgChip(o) }
            }
            .padding(.top, 2)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .trailing, spacing: 8) {
          Text(dateText(user.createdAt, style: .dateTime.day().month(.abbreviated)) ?? "")
            .font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
          Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.8))
  }

  private func orgChip(_ o: AdminUserOrg) -> some View {
    let dark = tokens.isDark
    return HStack(spacing: 5) {
      OrgLogo(org: o.summary, size: 16)
      Text(o.pending ? "\(o.name) · Onay bekliyor" : "\(o.name) · \(o.roleLabel)")
        .font(.system(size: 12, weight: .medium)).lineLimit(1)
        .foregroundStyle(o.pending ? (dark ? Gold.s300 : Gold.s700) : tokens.accent)
    }
    .padding(.leading, 4).padding(.trailing, 9).padding(.vertical, 3)
    .background(o.pending ? Gold.s500.opacity(0.14) : tokens.accent.opacity(0.08), in: .capsule)
  }
}


// MARK: - Kullanıcı ayrıntısı

struct AdminUserDetailView: View {
  @Environment(\.tokens) private var tokens
  let userId: String
  @State private var user: AdminUser?
  @State private var roles: [AdminRole] = []
  @State private var sessions = 0
  @State private var loading = true
  @State private var busy = false

  private var isCurrentUser: Bool { AuthStore.shared.user?.id == userId }

  var body: some View {
    AdminScreen(title: "Kullanıcı Detayı") {
      if loading && user == nil {
        Spacer()
        ProgressView("Kullanıcı bilgileri yükleniyor...").tint(tokens.accent)
        Spacer()
      } else if let user {
        ScrollView {
          VStack(spacing: 10) {
            profile(user).padding(.bottom, 4)
            SectionTitle(text: "Dernek üyeliği")
            orgsCard(user)
            SectionTitle(text: "Roller").padding(.top, 4)
            rolesCard(user)
            SectionTitle(text: "Premium").padding(.top, 4)
            premium(user)
            SectionTitle(text: "Hesap").padding(.top, 4)
            accountCard(user)
          }
          .padding(14)
          .padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      } else {
        Spacer()
        EmptyState(icon: "person-outline", title: "Kullanıcı Bulunamadı", message: "Bu kullanıcıya ait bilgi bulunamadı.") {
          AppButton(title: "Geri Dön") { HomeNavigation.shared.path.removeLast() }.frame(width: 180)
        }
        Spacer()
      }
    }
    .task { await load() }
  }

  private func profile(_ user: AdminUser) -> some View {
    let inactive = user.isActive == false
    let isPremium = user.isPremium == true
    let bg = tokens.isDark ? Accent.s900 : Accent.s800
    let shownRoles = (user.roles ?? []).filter { $0 != "user" }
    return VStack(spacing: 6) {
      AdminAvatar(user: user, size: 72, onHero: true).padding(.bottom, 8)
      HStack(spacing: 8) {
        Text(fullName(user)).font(.system(size: 20, weight: .bold)).foregroundStyle(.white).multilineTextAlignment(.center)
        CountryFlag(user: user, size: 20)
      }
      Text(user.email).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
      FlowLayout(spacing: 6) {
        heroChip(inactive ? "Pasif" : "Aktif", bg: inactive ? Color(hex: 0xdc2626).opacity(0.25) : .white.opacity(0.14), fg: .white)
        if isPremium { heroChip("Premium", bg: .white.opacity(0.12), fg: Gold.s300) }
        ForEach(shownRoles, id: \.self) { heroChip($0, bg: .white.opacity(0.14), fg: .white) }
      }
      .frame(maxWidth: .infinity)
      .padding(.top, 6)
      HStack(spacing: 0) {
        heroMetric("Oturum", "\(sessions)")
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 30)
        heroMetric("Dernek", "\((user.organizations ?? []).count)")
        Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 30)
        heroMetric("Kayıt", dateText(user.createdAt, style: .dateTime.day().month(.abbreviated).year()) ?? "-")
      }
      .padding(.top, 14)
    }
    .padding(20)
    .frame(maxWidth: .infinity)
    .background(bg, in: .rect(cornerRadius: cardRadius))
  }

  private func heroChip(_ text: String, bg: Color, fg: Color) -> some View {
    Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).foregroundStyle(fg)
      .padding(.horizontal, 9).padding(.vertical, 4)
      .background(bg, in: .capsule)
  }

  private func heroMetric(_ label: String, _ value: String) -> some View {
    VStack(spacing: 2) {
      Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).tabularNumbers().lineLimit(1).minimumScaleFactor(0.8)
      Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
    }
    .frame(maxWidth: .infinity)
  }

  private func premium(_ user: AdminUser) -> some View {
    let isPremium = user.isPremium == true
    let status: String = isPremium
      ? (dateText(user.premiumUntil).map { "Bitiş: \($0)" } ?? "Premium üye") : "Ücretsiz"
    return VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Premium").font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Text(status).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
      HStack(spacing: 8) {
        premiumButton("+1 ay") { setPremium("monthly") }
        premiumButton("+1 yıl") { setPremium("yearly") }
        Spacer()
        if isPremium {
          Button { Haptics.impact(.light); setPremium("none") } label: {
            Text("Kaldır").font(.system(size: 14, weight: .medium)).foregroundStyle(tokens.danger).frame(minHeight: 36)
          }
          .buttonStyle(PressableStyle())
          .disabled(busy)
        }
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .adminCard()
  }

  private func premiumButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(tokens.accent)
        .padding(.horizontal, 16).frame(height: 36)
        .overlay(Capsule().stroke(tokens.accent.opacity(0.5), lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .disabled(busy)
  }


  private func orgsCard(_ user: AdminUser) -> some View {
    let orgs = user.organizations ?? []
    return VStack(spacing: 0) {
      if orgs.isEmpty {
        Text("Hiçbir derneğe üye değil").font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      } else {
        ForEach(Array(orgs.enumerated()), id: \.element.id) { index, o in
          if index > 0 { Rectangle().fill(tokens.line).frame(height: 1) }
          Button {
            Haptics.impact(.light)
            HomeNavigation.shared.path.append(.adminUsersFiltered(org: o.id, title: o.name))
          } label: {
            HStack(spacing: 12) {
              OrgLogo(org: o.summary, size: 40)
              VStack(alignment: .leading, spacing: 3) {
                Text(o.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
                Text(orgSubtitle(o))
                  .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(1)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              if o.pending { AdminChip(text: "Onay bekliyor", style: .gold) }
              Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
        }
      }
    }
    .adminCard()
  }

  private func orgSubtitle(_ o: AdminUserOrg) -> String {
    var parts = [o.roleLabel]
    if let d = dateText(o.joinedAt) { parts.append("Katılma \(d)") }
    return parts.joined(separator: " · ")
  }

  private func rolesCard(_ user: AdminUser) -> some View {
    let userRoles = user.roles ?? []
    let addable = roles.filter { !userRoles.contains($0.name) }
    return VStack(alignment: .leading, spacing: 12) {
      if userRoles.isEmpty {
        Text("Hiç rol atanmamış").font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      } else {
        FlowLayout(spacing: 7) {
          ForEach(userRoles, id: \.self) { name in
            HStack(spacing: 5) {
              Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textPrimary)
              if let role = roles.first(where: { $0.name == name }) {
                Button { Haptics.impact(.light); Task { await removeRole(role) } } label: {
                  Ionicon("close", size: 12, color: tokens.danger)
                    .frame(width: 18, height: 18)
                    .background(tokens.danger.opacity(0.12), in: .circle)
                }
                .buttonStyle(PressableStyle())
                .disabled(busy)
                .accessibilityLabel("\(name) rolünü kaldır")
              }
            }
            .padding(.leading, 11).padding(.trailing, role(name) ? 6 : 11).padding(.vertical, 6)
            .overlay(Capsule().stroke(tokens.line, lineWidth: 1))
          }
        }
      }
      if !addable.isEmpty {
        Rectangle().fill(tokens.line).frame(height: 1)
        Text("Rol ekle").font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
        FlowLayout(spacing: 7) {
          ForEach(addable) { role in
            Button { Haptics.impact(.light); Task { await assignRole(role) } } label: {
              HStack(spacing: 4) {
                Ionicon("add", size: 16, color: tokens.accent)
                Text(role.name).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.accent)
              }
              .padding(.horizontal, 11).padding(.vertical, 6)
              .overlay(Capsule().stroke(tokens.accent.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
            .disabled(busy)
          }
        }
      }
      if roles.isEmpty {
        Text("Eklenebilecek rol bulunamadı").font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .adminCard()
  }

  private func role(_ name: String) -> Bool { roles.contains { $0.name == name } }

  private func accountCard(_ user: AdminUser) -> some View {
    let inactive = user.isActive == false
    return VStack(spacing: 0) {
      if sessions > 0 {
        accountRow("log-out-outline", "Tüm oturumları kapat", destructive: true) { revokeAll() }
        Rectangle().fill(tokens.line).frame(height: 1)
      }
      accountRow(inactive ? "checkmark-circle-outline" : "ban-outline", inactive ? "Hesabı aktifleştir" : "Hesabı pasife al", destructive: !inactive) {
        Task { await toggleStatus(user) }
      }
    }
    .adminCard()
  }

  private func accountRow(_ icon: String, _ title: String, destructive: Bool, action: @escaping () -> Void) -> some View {
    let color = destructive ? tokens.danger : tokens.accent
    return Button {
      Haptics.impact(.light)
      action()
    } label: {
      HStack(spacing: 12) {
        Ionicon(icon, size: 20, color: color)
        Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(color)
        Spacer()
        if busy { ProgressView().tint(color) }
      }
      .padding(.horizontal, 16).padding(.vertical, 14)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .disabled(busy)
  }

  // MARK: İşlemler

  private func load() async {
    loading = true
    defer { loading = false }
    do {
      async let u = AdminAPI.user(userId)
      async let r = AdminAPI.roles()
      user = try await u
      roles = (try? await r) ?? []
      sessions = await AdminAPI.sessionCount(userId)
    } catch {
      AppAlert.error("Hata", "Kullanıcı bilgileri alınamadı")
    }
  }

  private func toggleStatus(_ user: AdminUser) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    let activating = user.isActive == false
    do {
      try await AdminAPI.send("POST", "/admin/users/\(userId)/\(activating ? "activate" : "deactivate")")
      await load()
      AppAlert.success("Başarılı", "Kullanıcı \(activating ? "aktif edildi" : "pasife alındı")")
    } catch {
      AppAlert.error("Hata", "Durum değiştirilemedi")
    }
  }

  private func assignRole(_ role: AdminRole) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      try await AdminAPI.send("POST", "/admin/users/\(userId)/roles", body: ["roleId": .string(role.id)])
      updateRoles((user?.roles ?? []) + [role.name])
      AppAlert.success("Başarılı", "Rol atandı")
    } catch {
      await load()
      if !AdminAPI.offerPanel(error) { AppAlert.error("Hata", "Rol atanamadı") }
    }
  }

  private func removeRole(_ role: AdminRole) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      try await AdminAPI.send("DELETE", "/admin/users/\(userId)/roles/\(role.id)")
      updateRoles((user?.roles ?? []).filter { $0 != role.name })
      AppAlert.success("Başarılı", "Rol kaldırıldı")
    } catch {
      await load()
      if !AdminAPI.offerPanel(error) { AppAlert.error("Hata", "Rol kaldırılamadı") }
    }
  }

  private func updateRoles(_ list: [String]) {
    user?.roles = list
    if isCurrentUser { AuthStore.shared.setRoles(list) }
  }

  private func setPremium(_ plan: String) {
    let remove = plan == "none"
    let message = remove ? "Bu kullanıcının premium üyeliği kaldırılacak." : "Bu kullanıcıya \(plan == "monthly" ? "1 aylık" : "1 yıllık") premium verilecek."
    AppAlert.confirm("Emin misin?", message, confirmText: remove ? "Kaldır" : "Ver", cancelText: "Vazgeç", destructive: remove) {
      busy = true
      defer { busy = false }
      do {
        try await AdminAPI.send("POST", "/admin/users/\(userId)/premium", body: ["plan": .string(plan)])
        await load()
        AppAlert.success("Başarılı", remove ? "Premium kaldırıldı" : "Premium verildi")
      } catch {
        if !AdminAPI.offerPanel(error) { AppAlert.error("Hata", "Premium durumu değiştirilemedi") }
      }
    }
  }

  private func revokeAll() {
    AppAlert.confirm(
      "Emin misin?", "Kullanıcının tüm oturumları kapatılacak; her cihazda yeniden giriş yapması gerekecek.", confirmText: "Kapat",
      cancelText: "Vazgeç", destructive: true
    ) {
      busy = true
      defer { busy = false }
      do {
        try await AdminAPI.send("POST", "/admin/users/\(userId)/sessions/revoke-all")
        sessions = 0
        AppAlert.success("Başarılı", "Tüm oturumlar kapatıldı")
      } catch {
        AppAlert.error("Hata", "Oturumlar kapatılamadı")
      }
    }
  }
}

extension ISO8601DateFormatter {
  /// Kesirli saniyeli ya da saniyesiz ISO tarih.
  static func lenient(_ s: String) -> Date? {
    fractional.date(from: s) ?? whole.date(from: s)
  }

  // Satır başına biçimlendirici yaratılmaz; ayarlandıktan sonra değişmez, yalnız okunur.
  private nonisolated(unsafe) static let fractional: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
  private nonisolated(unsafe) static let whole: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
  }()
}

// MARK: - Roller

/// Şikâyet edilen grup hatimleri: yoksay, incelendi ya da grubu sil.
struct AdminGroupReportsView: View {
  private struct Report: Decodable, Identifiable {
    let id: String
    let groupId: String
    let groupName: String
    let currentName: String
    let reason: String
    let memberCount: Int
    let createdAt: String
  }
  private struct Response: Decodable {
    struct Payload: Decodable { let items: [Report] }
    let data: Payload
  }

  @Environment(\.tokens) private var tokens
  @State private var reports: [Report] = []
  @State private var loading = true
  @State private var failed = false

  var body: some View {
    AdminScreen(title: "Grup şikâyetleri") {
      if loading && reports.isEmpty {
        Spacer()
        ProgressView().tint(tokens.accent)
        Spacer()
      } else if failed && reports.isEmpty {
        Spacer()
        EmptyState(icon: "cloud-offline-outline", title: "Yükleme Hatası", message: "Şikâyetler yüklenemedi") {
          AppButton(title: "Tekrar Dene") { Task { await load() } }.frame(width: 180)
        }
        Spacer()
      } else if reports.isEmpty {
        Spacer()
        EmptyState(icon: "flag-outline", title: "Bekleyen şikâyet yok", message: nil) { EmptyView() }
        Spacer()
      } else {
        ScrollView {
          VStack(spacing: 10.5) {
            ForEach(reports) { row($0) }
          }
          .padding(14)
          .padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      }
    }
    .task { await load() }
  }

  private func row(_ report: Report) -> some View {
    Card {
      VStack(alignment: .leading, spacing: 4) {
        Text(report.currentName).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        if report.groupName != report.currentName {
          Text("Şikâyet anındaki ad: \(report.groupName)").font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
        }
        Text("\(reasonText(report.reason))  ·  \(report.memberCount) üye  ·  \(String(report.createdAt.prefix(10)))")
          .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        HStack(spacing: 7) {
          AppButton(title: "Yoksay", variant: .outline) { Task { await review(report, "dismissed") } }
          AppButton(title: "İncelendi", variant: .outline) { Task { await review(report, "reviewed") } }
        }
        .padding(.top, 8)
        AppButton(title: "Grubu sil", variant: .danger) {
          AppAlert.confirm("Grubu sil", "\"\(report.currentName)\" grubu herkes için silinecek.", destructive: true) {
            do {
              try await AdminAPI.send("DELETE", "/admin/hatim-groups/\(report.groupId)")
              Haptics.notify(.success)
              await load()
            } catch { Toast.error("Hata", "İşlem yapılamadı") }
          }
        }
      }
    }
  }

  private func reasonText(_ reason: String) -> String {
    switch reason {
    case "name": "Uygunsuz grup adı"
    case "member": "Rahatsız edici üye"
    default: "Başka bir sorun"
    }
  }

  private func review(_ report: Report, _ status: String) async {
    Haptics.impact(.medium)
    do {
      try await AdminAPI.send("PATCH", "/admin/hatim-group-reports/\(report.id)", body: ["status": .string(status)])
      await load()
    } catch { Toast.error("Hata", "İşlem yapılamadı") }
  }

  private func load() async {
    loading = true
    defer { loading = false }
    do {
      let data = try await AdminAPI.send("GET", "/admin/hatim-group-reports?status=pending")
      reports = try JSONDecoder().decode(Response.self, from: data).data.items
      failed = false
    } catch { if !(error is CancellationError) { failed = true } }
  }
}

struct AdminRolesView: View {
  @Environment(\.tokens) private var tokens
  @State private var roles: [AdminRole] = []
  @State private var newRole = ""
  @State private var editing: AdminRole?
  @State private var editName = ""
  @State private var loading = false
  @State private var initialLoading = true

  var body: some View {
    AdminScreen(title: "Roller") {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          Card {
            HStack(spacing: 7) {
              Ionicon(editing == nil ? "add-circle-outline" : "create-outline", size: 20, color: tokens.accent)
              Text(editing == nil ? "Yeni Rol Oluştur" : "Rolü Düzenle").font(.system(size: 15.75, weight: .bold)).foregroundStyle(tokens.textPrimary)
            }
            .padding(.bottom, 10.5)
            InputField(placeholder: editing == nil ? "Örn: editor" : "Rol adı", text: editing == nil ? $newRole : $editName)
            HStack(spacing: 7) {
              if editing != nil {
                AppButton(title: "İptal", variant: .outline) {
                  editing = nil
                  editName = ""
                }
              }
              AppButton(title: editing == nil ? "Oluştur" : "Güncelle", loading: loading) {
                Task { if editing == nil { await create() } else { await update() } }
              }
            }
            .padding(.top, 10.5)
          }
          .padding(.bottom, 14)

          Text("Mevcut Roller").font(.system(size: 15.75, weight: .bold)).foregroundStyle(tokens.textPrimary).padding(.leading, 3.5).padding(.bottom, 10.5)

          if initialLoading {
            HStack {
              Spacer()
              ProgressView("Roller yükleniyor...").tint(tokens.accent)
              Spacer()
            }
            .padding(.vertical, 21)
          } else if roles.isEmpty {
            EmptyState(icon: "shield-outline", title: "Henüz rol oluşturulmamış", message: "Yukarıdaki formdan yeni bir rol oluşturabilirsiniz")
              .frame(maxWidth: .infinity)
              .padding(.top, 21)
          } else {
            VStack(spacing: 10.5) {
              ForEach(roles) { role in row(role) }
            }
          }
        }
        .padding(14)
        .padding(.bottom, 84)
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await load() }
    }
    .task { await load() }
  }

  private func row(_ role: AdminRole) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3.5) {
        Badge(role.name)
        Text("ID: \(role.id)").font(.system(size: 10.5)).foregroundStyle(Forest.s400)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 7) {
        Button {
          Haptics.impact(.light)
          editing = role
          editName = role.name
        } label: {
          Ionicon("pencil", size: 18, color: tokens.isDark ? Forest.s300 : Forest.s600)
            .frame(width: 34, height: 34)
            .background(tokens.isDark ? Color.white.opacity(0.1) : Forest.s100, in: .circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(role.name) rolünü düzenle")
        Button { Haptics.impact(.light); delete(role) } label: {
          Ionicon("trash-outline", size: 18, color: red)
            .frame(width: 34, height: 34)
            .background(tokens.isDark ? red.opacity(0.1) : Color(hex: 0xfef2f2), in: .circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(role.name) rolünü sil")
      }
    }
    .padding(14)
    .appPanel(tokens)
  }

  private static func valid(_ name: String) -> Bool {
    AdminRoleName.valid(name)
  }

  private static func clean(_ name: String) -> String { AdminRoleName.clean(name) }

  private func load() async {
    loading = true
    defer {
      loading = false
      initialLoading = false
    }
    do { roles = try await AdminAPI.roles() } catch { AppAlert.error("Hata", "Roller alınamadı") }
  }

  private func create() async {
    guard !newRole.isEmpty else { return AppAlert.error("Hata", "Rol adı gerekli") }
    guard Self.valid(newRole) else { return AppAlert.error("Hata", "Rol adı sadece harf ve alt çizgi (_) içerebilir.\nÖrnek: test_role") }
    loading = true
    defer { loading = false }
    do {
      try await AdminAPI.send("POST", "/admin/roles", body: ["name": .string(Self.clean(newRole))])
      newRole = ""
      AppAlert.success("Başarılı", "Rol oluşturuldu")
      await load()
    } catch {
      AppAlert.error("Hata", "Rol oluşturulamadı. Bu isimde rol zaten var olabilir.")
    }
  }

  private func update() async {
    guard let editing, !editName.isEmpty else { return }
    guard Self.valid(editName) else { return AppAlert.error("Hata", "Rol adı sadece harf ve alt çizgi (_) içerebilir.\nÖrnek: test_role") }
    loading = true
    defer { loading = false }
    do {
      try await AdminAPI.send("PATCH", "/admin/roles/\(editing.id)", body: ["name": .string(Self.clean(editName))])
      self.editing = nil
      editName = ""
      AppAlert.success("Başarılı", "Rol güncellendi")
      await load()
    } catch {
      AppAlert.error("Hata", "Rol güncellenemedi")
    }
  }

  private func delete(_ role: AdminRole) {
    AppAlert.confirm("Rolü Sil", "Bu rolü silmek istediğinize emin misiniz?", confirmText: "Sil", cancelText: "Vazgeç", destructive: true) {
      loading = true
      defer { loading = false }
      do {
        try await AdminAPI.send("DELETE", "/admin/roles/\(role.id)")
        AppAlert.success("Başarılı", "Rol silindi")
        await load()
      } catch {
        AppAlert.error("Hata", "Rol silinemedi")
      }
    }
  }
}
