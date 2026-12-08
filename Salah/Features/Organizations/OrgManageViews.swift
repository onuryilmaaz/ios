import SwiftUI

/// Yönetim ekranları için ortak iskelet: başlık, yükleme, hata, boş durum.
private struct OrgListScreen<Content: View>: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let loaded: Bool
  let failed: Bool
  let retry: () -> Void
  let refresh: () async -> Void
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: title)
      if loaded {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) { content }.padding(14).padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await refresh() }
      } else if failed {
        Spacer()
        VStack(spacing: 16) {
          Text(t("orgs.error.failed")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
          AppButton(title: t("common.retry"), action: retry).frame(width: 180)
        }
        Spacer()
      } else {
        ProgressView().tint(tokens.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
  }
}

/// Davet kodları (owner, admin): göster, paylaş, QR, yeni kod, iptal.
struct OrgInvitesView: View {
  private struct ShareItem: Identifiable {
    let text: String
    var id: String { text }
  }
  private struct QRItem: Identifiable {
    let code: String
    var id: String { code }
  }

  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  @State private var invites: [OrgModels.Invite]?
  @State private var failed = false
  @State private var attempt = 0
  @State private var busy = false
  @State private var share: ShareItem?
  @State private var qr: QRItem?

  var body: some View {
    OrgListScreen(title: t("orgs.invites"), loaded: invites != nil, failed: failed, retry: { attempt += 1 }, refresh: { await load() }) {
      HStack(spacing: 10) {
        AppButton(title: t("orgs.invite.member"), loading: busy) { create("member") }
        AppButton(title: t("orgs.invite.teacher"), variant: .outline, loading: busy) { create("teacher") }
      }
      if invites?.isEmpty == true {
        Text(t("orgs.invite.empty")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.horizontal, 4)
      }
      ForEach(invites ?? []) { invite in card(invite) }
    }
    .task(id: attempt) { await load() }
    .sheet(item: $share) { item in ShareSheet(items: [item.text]).presentationDetents([.medium, .large]) }
    .sheet(item: $qr) { item in
      OrgQRSheet(org: org, code: item.code)
        .presentationDetents([.height(480)])
        .presentationDragIndicator(.visible)
        .presentationBackground(tokens.surface)
        .presentationCornerRadius(24)
        .environment(\.tokens, tokens)
    }
  }

  private func card(_ invite: OrgModels.Invite) -> some View {
    let usage = invite.maxUses.map { t("orgs.invite.uses", ["used": invite.usedCount, "max": $0]) } ?? t("orgs.invite.usesOpen", ["used": invite.usedCount])
    let status = invite.revoked ? t("orgs.invite.revoked") : invite.expiresAt.map { t("orgs.invite.expires", ["date": OrgFormat.date($0)]) }
    return Card {
      HStack {
        Text(invite.code).font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(invite.revoked ? tokens.inkSubtle : tokens.textPrimary).textSelection(.enabled)
        Spacer()
        Text(t(invite.role == "teacher" ? "orgs.role.teacher" : "orgs.role.member")).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.accent)
          .padding(.horizontal, 10).frame(height: 26).background(tokens.accentSoft, in: .capsule)
      }
      Text([usage, status].compactMap { $0 }.joined(separator: "  ·  ")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers().padding(.top, 4)
      if !invite.revoked {
        HStack(spacing: 6) {
          action("share-outline", "orgs.invite.share") {
            share = ShareItem(text: t("orgs.invite.text", ["name": org.name, "link": OrgLogic.inviteLink(slug: org.slug, code: invite.code), "code": invite.code]))
          }
          action("qr-code-outline", "orgs.invite.showQR") { qr = QRItem(code: invite.code) }
          action("copy-outline", "orgs.copy") {
            Haptics.notify(.success)
            UIPasteboard.general.string = invite.code
            Toast.success(t("orgs.copied"))
          }
          Spacer(minLength: 0)
          action("close", "orgs.invite.revoke", color: tokens.danger) {
            AppAlert.confirm(t("orgs.invite.revoke"), t("orgs.invite.revokeConfirm"), destructive: true) {
              do { try await OrganizationAPI.revokeInvite(org.id, code: invite.code) } catch { Toast.error(t("common.error"), OrganizationAPI.errorText(error)) }
              attempt += 1
            }
          }
        }
        .padding(.top, 8)
      }
    }
  }

  private func action(_ icon: String, _ label: String, color: Color? = nil, _ run: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); run() } label: {
      Ionicon(icon, size: 19, color: color ?? tokens.accent).frame(width: 44, height: 44).background(tokens.fill, in: .circle)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t(label))
  }

  private func create(_ role: String) {
    guard !busy else { return }
    Haptics.impact(.medium)
    busy = true
    Task {
      defer { busy = false }
      do {
        let invite = try await OrganizationAPI.createInvite(org.id, role: role, expiresInDays: 30)
        Haptics.notify(.success)
        invites = [invite] + (invites ?? []).filter { $0.code != invite.code }
      } catch {
        Haptics.notify(.error)
        Toast.error(t("common.error"), OrganizationAPI.errorText(error))
      }
    }
  }

  private func load() async {
    failed = false
    do {
      let list = try await OrganizationAPI.invites(org.id)
      if Task.isCancelled { return }
      invites = list
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      if invites == nil { failed = true }
    }
  }
}

/// Bekleyen üye onayı (owner, admin).
struct OrgPendingView: View {
  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  @State private var members: [OrgModels.Member]?
  @State private var failed = false
  @State private var attempt = 0

  var body: some View {
    OrgListScreen(title: t("orgs.pending"), loaded: members != nil, failed: failed, retry: { attempt += 1 }, refresh: { await load() }) {
      if members?.isEmpty == true {
        Text(t("orgs.noPending")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.horizontal, 4)
      }
      ForEach(members ?? []) { member in
        let name = OrgFormat.name(member.name)
        Card {
          HStack(spacing: 10) {
            Text(OrgFormat.initials(name)).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.accent)
              .frame(width: 36, height: 36).background(tokens.accentSoft, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
              Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).lineLimit(1)
              Text(OrgFormat.date(member.joinedAt)).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
            }
            Spacer(minLength: 6)
            Button {
              Haptics.impact(.light)
              AppAlert.confirm(t("orgs.reject"), t("orgs.rejectConfirm", ["name": name]), destructive: true) {
                await run { try await OrganizationAPI.removeMember(org.id, userId: member.userId) }
              }
            } label: {
              Ionicon("close", size: 19, color: tokens.danger).frame(width: 44, height: 44).background(tokens.fill, in: .circle)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(t("orgs.reject"))
            Button {
              Haptics.impact(.medium)
              Task { await run { try await OrganizationAPI.approve(org.id, userId: member.userId) } }
            } label: {
              Ionicon("checkmark", size: 19, color: .white).frame(width: 44, height: 44).background(tokens.isDark ? Accent.s500 : Accent.s600, in: .circle)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(t("orgs.approve"))
          }
        }
      }
    }
    .task(id: attempt) { await load() }
  }

  private func run(_ work: () async throws -> Void) async {
    do {
      try await work()
      Haptics.notify(.success)
    } catch {
      Haptics.notify(.error)
      Toast.error(t("common.error"), OrganizationAPI.errorText(error))
    }
    await load()
  }

  private func load() async {
    failed = false
    do {
      let list = try await OrganizationAPI.members(org.id, status: "pending")
      if Task.isCancelled { return }
      members = list
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      if members == nil { failed = true }
    }
  }
}

/// Öğrencilerim: ilerlemesini paylaşan üyeler (hoca, owner, admin).
struct OrgLearnersView: View {
  @Environment(\.tokens) private var tokens
  let org: OrgModels.Summary
  @State private var learners: [OrgModels.Learner]?
  @State private var failed = false
  @State private var attempt = 0

  var body: some View {
    OrgListScreen(title: t("orgs.learners"), loaded: learners != nil, failed: failed, retry: { attempt += 1 }, refresh: { await load() }) {
      Text(t("orgs.learnersHint")).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary).padding(.horizontal, 4)
      if learners?.isEmpty == true {
        Text(t("orgs.noLearners")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.horizontal, 4)
      }
      ForEach(learners ?? []) { learner in
        let name = OrgFormat.name(learner.name)
        Card {
          HStack(spacing: 10) {
            Text(OrgFormat.initials(name)).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.accent)
              .frame(width: 36, height: 36).background(tokens.accentSoft, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
              Text(name).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).lineLimit(1)
              if learner.lastStudiedAt != nil {
                Text(t("orgs.lastStudied", ["date": OrgFormat.date(learner.lastStudiedAt)])).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
              }
            }
            Spacer(minLength: 6)
            Text(t("orgs.lessons", ["count": learner.completedLessons])).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .task(id: attempt) { await load() }
  }

  private func load() async {
    failed = false
    do {
      let list = try await OrganizationAPI.learners(org.id)
      if Task.isCancelled { return }
      learners = list
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      if learners == nil { failed = true }
    }
  }
}
