import SwiftUI

/// Dernek görünümü ayarları: dernek rengi, logo gösterimi ve filigranlar (cihazda tutulur). Android OrganizationAppearanceScreen.
struct OrgAppearanceView: View {
  @Environment(\.tokens) private var tokens
  let id: String

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("orgs.settingsLook"))
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Card {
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
            watermarkToggle("orgs.watermarkWidgets", hint: "orgs.watermarkHint", isOn: OrganizationStore.shared.watermarkWidgets) { OrganizationStore.shared.setWatermarkWidgets($0) }
            watermarkToggle("orgs.watermarkWatch", isOn: OrganizationStore.shared.watermarkWatch) { OrganizationStore.shared.setWatermarkWatch($0) }
          }
        }
        .padding(14).padding(.bottom, 84)
      }
      .scrollIndicators(.hidden)
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
  }

  /// Filigran anahtarı: "logoyu göster" kapalıyken pasif.
  private func watermarkToggle(_ key: String, hint: String? = nil, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
    Toggle(isOn: Binding(get: { isOn }, set: { Haptics.impact(.medium); set($0) })) {
      VStack(alignment: .leading, spacing: 3) {
        Text(t(key)).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
        if let hint { Text(t(hint)).font(.system(size: 13)).lineSpacing(2).foregroundStyle(tokens.textSecondary) }
      }
    }
    .tint(tokens.accent)
    .disabled(!OrganizationStore.shared.logoVisible)
    .padding(.top, 10)
  }
}
