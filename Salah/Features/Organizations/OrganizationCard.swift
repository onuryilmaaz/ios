import SwiftUI

/// Ana sayfa: vitrin derneğin kartı (logo, ad, son duyuru, en yakın etkinlik). Üyelik ya da modül yoksa görünmez.
struct OrganizationCard: View {
  @Environment(\.tokens) private var tokens
  let onOpen: (String) -> Void

  var body: some View {
    let store = OrganizationStore.shared
    if store.enabled, let showcase = store.showcase, showcase.isActive {
      let page = store.showcasePage
      let announcement = page?.announcements.first
      let event = page?.events.first
      Button { Haptics.impact(.light); onOpen(showcase.id) } label: {
        HStack(spacing: 10.5) {
          OrgLogo(org: showcase.org, size: 42)
          VStack(alignment: .leading, spacing: 2) {
            Text(showcase.org.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
            if let announcement {
              Text(announcement.title).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(1)
            }
            if let event {
              Text("\(event.title)  ·  \(OrgFormat.date(event.startsAt, time: true))")
                .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).lineLimit(1).tabularNumbers()
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
        }
        .padding(17.5)
        .background(tokens.surface, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      }
      .buttonStyle(PressableStyle())
      .padding(.horizontal, 14).padding(.bottom, 10.5)
    }
  }
}
