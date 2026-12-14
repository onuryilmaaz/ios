import SwiftUI

/// Sor ve Dua ekranlarında ortak rapor akışı. Yalnız seçilen model çıktısı gönderilir.
struct AiReportButton: View {
  private enum Reason: String, CaseIterable { case inappropriate, inaccurate, other }
  private enum Status { case sending, sent }

  @Environment(\.tokens) private var tokens
  @State private var clientRef = UUID()
  @State private var status: Status?
  @State private var pendingBody: JSONValue?
  @State private var visible = false

  let reply: String

  var body: some View {
    if let account = AuthStore.shared.user?.id,
       !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reply.utf16.count <= 12_000 {
      Button {
        Haptics.impact(.light)
        AppAlert.show(.confirm, t("assistant.report.title"), t("assistant.report.disclosure"), buttons:
          Reason.allCases.map { reason in
            AppAlert.Button(text: t("assistant.report.\(reason.rawValue)")) { await report(reason, account: account) }
          } + [AppAlert.Button(text: t("common.cancel"), style: .cancel)]
        )
      } label: {
        Label {
          Text(t(status == .sent ? "assistant.report.sent" : status == .sending ? "assistant.report.sending" : "assistant.report.action"))
        } icon: {
          Ionicon(status == .sent ? "checkmark-outline" : "flag-outline", size: 14, color: tokens.learn.muted)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(tokens.learn.muted)
        .padding(.horizontal, 7)
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(PressableStyle())
      .disabled(status != nil || DebugLaunch.isIsolated)
      .onAppear { visible = true }
      .onDisappear { visible = false }
    }
  }

  private func report(_ reason: Reason, account: String) async {
    guard visible, AuthStore.shared.user?.id == account, status == nil, !DebugLaunch.isIsolated else { return }
    let body: JSONValue = pendingBody ?? [
      "clientRef": .string(clientRef.uuidString.lowercased()),
      "response": .string(reply),
      "reason": .string(reason.rawValue),
      "language": .string(Localizer.shared.serverLanguage),
    ]
    pendingBody = body
    status = .sending
    defer { if status == .sending { status = nil } }

    struct Response: Decodable { let success: Bool }
    do {
      let result = try await APIClient.shared.post("/assistant/reports", body: body, as: Response.self)
      guard result.success else {
        if visible, AuthStore.shared.user?.id == account { AppAlert.error(t("common.error"), t("assistant.report.failed")) }
        return
      }
      status = .sent
      if visible, AuthStore.shared.user?.id == account {
        Toast.success(t("assistant.report.sent"), t("assistant.report.thanks"))
      }
    } catch is CancellationError {
      return
    } catch {
      if visible, AuthStore.shared.user?.id == account { AppAlert.error(t("common.error"), t("assistant.report.failed")) }
    }
  }
}
