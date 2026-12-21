import SwiftUI

/// Tek ince kartta dört kısayol. RN: components/home/QuickActionsGrid.tsx
struct QuickActionsCard: View {
  @Environment(\.tokens) private var tokens
  let onSelect: (HomeRoute) -> Void

  private static let actions: [(key: String, icon: String, route: HomeRoute)] = [
    ("dua", "hand-left-outline", .dua),
    ("calendar", "moon-outline", .calendar),
    ("esma", "sparkles-outline", .esma),
    ("history", "calendar-outline", .history),
  ]

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Self.actions.filter { $0.key == "history" || AppControlStore.shared.isOn($0.key) }, id: \.key) { action in
        Button {
          Haptics.impact(.light)
          onSelect(action.route)
        } label: {
          VStack(spacing: 7) {
            AppSeal(icon: action.icon, size: 46)
            Text(t("home.quick.short.\(action.key)"))
              .font(.system(size: 13, weight: .medium))
              .foregroundStyle(tokens.ink)
              .multilineTextAlignment(.center)
              .lineLimit(2)
              .padding(.horizontal, 3.5)
          }
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressableStyle(pressedOpacity: 0.6))
        .accessibilityLabel(t("home.quick.\(action.key)"))
      }
    }
    .padding(.horizontal, 7)
    .padding(.vertical, 14)
    .appPanel(tokens)
    .padding(.horizontal, 14)
    .padding(.bottom, 10.5)
  }
}
