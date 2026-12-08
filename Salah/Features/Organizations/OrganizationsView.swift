import SwiftUI

/// Katılma isteği: bağlantı ya da QR'dan gelen slug ve kod; `scan` kamerayı doğrudan açar.
struct OrgJoinRequest: Identifiable {
  let id = UUID()
  var slug: String?
  var code: String?
  var scan = false
}

/// Derneğim: üyelikler, kodla katılma, QR okutma, vitrin seçimi ve Dernek görünümü.
struct OrganizationsView: View {
  @Environment(\.tokens) private var tokens
  private let store = OrganizationStore.shared
  @State private var loaded = false
  @State private var failed = false
  @State private var attempt = 0
  @State private var request: OrgJoinRequest?

  var body: some View {
    let signedIn = AuthStore.shared.isAuthenticated
    VStack(spacing: 0) {
      StandardHeader(title: t("orgs.title"))
      if !signedIn {
        Spacer()
        Text(t("orgs.signIn")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 24)
        AppButton(title: t("auth.login.submit")) { AuthFlow.shared.present() }.frame(width: 200).padding(.top, 16)
        Spacer()
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) { content }
            .padding(14).padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      }
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
    .task(id: "\(attempt)|\(signedIn)") { await load() }
    .onAppear { consumeLink() }
    .onChange(of: signedIn) { consumeLink() }
    .sheet(item: $request) { item in
      OrgJoinSheet(request: item) { membership in
        request = nil
        store.update(membership)
      }
      .presentationDetents([.large])
      .presentationDragIndicator(.visible)
      .presentationBackground(tokens.surface)
      .presentationCornerRadius(24)
      .environment(\.tokens, tokens)
    }
  }

  private func consumeLink() {
    guard AuthStore.shared.isAuthenticated, let link = store.pendingLink else { return }
    store.pendingLink = nil
    request = OrgJoinRequest(slug: link.slug, code: link.code)
  }

  @ViewBuilder
  private var content: some View {
    let list = store.memberships
    if list.isEmpty && !loaded && !failed {
      ProgressView().tint(tokens.accent).frame(maxWidth: .infinity).padding(30)
    } else {
      if list.isEmpty {
        Card { Text(t("orgs.intro")).font(.system(size: 15)).lineSpacing(3).foregroundStyle(tokens.textPrimary) }
      }
      HStack(spacing: 10) {
        AppButton(title: t("orgs.joinWithCode")) { Haptics.impact(.light); request = OrgJoinRequest() }
        AppButton(title: t("orgs.scan.title"), variant: .outline) { Haptics.impact(.light); request = OrgJoinRequest(scan: true) }
      }
      if failed && list.isEmpty {
        VStack(spacing: 16) {
          Text(t("orgs.error.failed")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
          AppButton(title: t("common.retry")) { attempt += 1 }.frame(width: 180)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24)
      }
      ForEach(list) { membership in row(membership) }
      if list.contains(where: \.isActive) { viewToggle }
      Text(t("orgs.privacy")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).padding(.horizontal, 4)
    }
  }

  private var viewToggle: some View {
    Card {
      Toggle(isOn: Binding(get: { store.orgView }, set: { Haptics.impact(.medium); store.setOrgView($0) })) {
        VStack(alignment: .leading, spacing: 3) {
          Text(t("orgs.view.title")).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text(t("orgs.view.sub")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        }
      }
      .tint(tokens.accent)
    }
  }

  private func row(_ membership: OrgModels.Membership) -> some View {
    let org = membership.org
    return HStack(spacing: 4) {
      Button {
        Haptics.impact(.light)
        if membership.isActive { HomeNavigation.shared.path.append(.organization(membership.id)) } else { Toast.info(t("orgs.pendingStatus"), t("orgs.pendingHint")) }
      } label: {
        HStack(spacing: 12) {
          OrgLogo(org: org, size: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text(org.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
            Text(membership.isActive ? t("orgs.role.\(membership.role)") : t("orgs.pendingStatus"))
              .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          if membership.isActive { Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle) }
        }
        .contentShape(.rect)
      }
      .buttonStyle(PressableStyle(pressedOpacity: 0.85))
      if membership.isActive {
        let showcase = store.showcase?.id == membership.id
        Button {
          Haptics.impact(.medium)
          Task { await makeShowcase(membership.id) }
        } label: {
          Ionicon(showcase ? "star" : "star-outline", size: 20, color: showcase ? tokens.gold : tokens.inkSubtle).frame(width: 44, height: 44)
        }
        .buttonStyle(PressableStyle())
        .disabled(showcase)
        .accessibilityLabel(t(showcase ? "orgs.showcase" : "orgs.makeShowcase"))
        .accessibilityAddTraits(showcase ? .isSelected : [])
      }
    }
    .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 10)
    .background(tokens.surface, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }

  private func makeShowcase(_ id: String) async {
    do {
      store.replace(try await OrganizationAPI.makeShowcase(id))
      Haptics.notify(.success)
    } catch {
      Haptics.notify(.error)
      Toast.error(t("common.error"), OrganizationAPI.errorText(error))
    }
  }

  private func load() async {
    guard AuthStore.shared.isAuthenticated else { return }
    failed = false
    do {
      let list = try await OrganizationAPI.list()
      if Task.isCancelled { return }
      store.replace(list)
      loaded = true
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      failed = true
    }
  }
}

/// Kodla ya da bağlantıyla katılma: önizleme (logo, ad, gizlilik metni) sonra Katıl.
struct OrgJoinSheet: View {
  @Environment(\.tokens) private var tokens
  let request: OrgJoinRequest
  let onDone: (OrgModels.Membership) -> Void
  @State private var code = ""
  @State private var slug: String?
  @State private var preview: OrgModels.Preview?
  @State private var previewedCode: String?
  @State private var scanning = false
  @State private var busy = false
  @FocusState private var focused: Bool

  private var validCode: String? { OrgLogic.normalizedCode(code) }

  var body: some View {
    Group {
      if scanning { scanner } else { form }
    }
    .task {
      code = request.code ?? ""
      slug = request.slug
      if request.scan { await startScan() } else if request.code != nil || request.slug != nil { await loadPreview() }
    }
  }

  private var scanner: some View {
    ZStack(alignment: .topLeading) {
      QRScannerView { text in
        guard let link = OrgLogic.parse(text) else {
          Haptics.notify(.error)
          Toast.warning(t("orgs.scan.unreadable"))
          return false
        }
        Haptics.notify(.success)
        code = link.code ?? ""
        slug = link.slug
        scanning = false
        Task { await loadPreview() }
        return true
      }
      .ignoresSafeArea()
      VStack(alignment: .leading, spacing: 6) {
        Text(t("orgs.scan.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
        Text(t("orgs.scan.hint")).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85))
        Spacer()
        AppButton(title: t("common.cancel"), variant: .outline) { Haptics.impact(.light); scanning = false }
      }
      .padding(20).padding(.top, 8)
    }
  }

  private var form: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text(t("orgs.joinTitle")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Text(t("orgs.codeHint")).font(.system(size: 14)).lineSpacing(3).foregroundStyle(tokens.textSecondary)
        TextField("", text: $code, prompt: Text(verbatim: "K7M2QPXA").foregroundStyle(tokens.inkSubtle))
          .font(.system(size: 24, weight: .semibold, design: .monospaced))
          .foregroundStyle(tokens.textPrimary).tint(tokens.accent)
          .multilineTextAlignment(.center)
          .textInputAutocapitalization(.characters).autocorrectionDisabled().keyboardType(.asciiCapable)
          .focused($focused)
          .frame(height: 58)
          .background(tokens.fill, in: .rect(cornerRadius: 14))
          .accessibilityLabel(t("orgs.code"))
          .onChange(of: code) { _, next in
            let clean = String(next.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
            if clean != next { code = clean }
            if previewedCode != nil, previewedCode != clean { preview = nil; previewedCode = nil }
          }
        Button { Haptics.impact(.light); Task { await startScan() } } label: {
          HStack(spacing: 6) {
            Ionicon("qr-code-outline", size: 18, color: tokens.accent)
            Text(t("orgs.scan.title")).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.accent)
          }
          .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(PressableStyle())
        if let preview { previewCard(preview) }
        AppButton(title: t(preview == nil ? "orgs.preview" : "orgs.join"), loading: busy, disabled: !canSubmit) { submit() }
          .padding(.top, 4)
      }
      .padding(20).padding(.top, 8)
    }
    .scrollIndicators(.hidden)
  }

  private var canSubmit: Bool {
    guard validCode != nil else { return false }
    if let preview, previewedCode != nil { return preview.inviteValid }
    return true
  }

  private func previewCard(_ preview: OrgModels.Preview) -> some View {
    let org = preview.org
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 12) {
        OrgLogo(org: org, size: 52)
        VStack(alignment: .leading, spacing: 2) {
          Text(org.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          if !OrgFormat.place(org).isEmpty { Text(OrgFormat.place(org)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary) }
        }
      }
      if previewedCode != nil, !preview.inviteValid {
        Text(t("orgs.error.invalidCode")).font(.system(size: 14, weight: .medium)).foregroundStyle(tokens.danger)
      } else {
        Text(t("orgs.privacy")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary)
        if org.joinMode == "approval" { Text(t("orgs.approvalNote")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary) }
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.fill, in: .rect(cornerRadius: 18))
  }

  private func startScan() async {
    guard await OrgCameraAccess.request() else { return }
    focused = false
    scanning = true
  }

  private func loadPreview() async {
    let used = validCode
    guard used != nil || slug != nil else { return }
    busy = true
    defer { busy = false }
    do {
      preview = try await OrganizationAPI.preview(code: used, slug: used == nil ? slug : nil)
      previewedCode = used
    } catch {
      Haptics.notify(.error)
      Toast.error(t("common.error"), OrganizationAPI.errorText(error))
    }
  }

  private func submit() {
    guard !busy, let used = validCode else { return }
    Haptics.impact(.medium)
    if preview == nil {
      Task { await loadPreview() }
      return
    }
    busy = true
    Task {
      defer { busy = false }
      do {
        let membership = try await OrganizationAPI.join(code: used)
        Haptics.notify(.success)
        Toast.success(t(membership.isActive ? "orgs.joined" : "orgs.joinedPending"))
        onDone(membership)
      } catch {
        Haptics.notify(.error)
        Toast.error(t("common.error"), OrganizationAPI.errorText(error))
      }
    }
  }
}
