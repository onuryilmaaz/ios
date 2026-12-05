import SwiftUI

struct SettingsView: View {
  let model: WatchModel
  let theme: WatchTheme

  var body: some View {
    VStack(spacing: 8) {
      Toggle(WL.t("watch.vibrate"), isOn: Binding(get: { model.vibrate }, set: { model.setVibrate($0) }))
        .font(.system(size: 15, weight: .semibold))
        .tint(theme.accentStrong)
    }
    .padding(.horizontal, 6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
