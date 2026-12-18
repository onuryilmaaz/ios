import SwiftUI

/// Üye alanı ekranlarının ortak iskeleti: başlık, kaydırma, sayfa yenileme.
struct MemberScreen<Content: View>: View {
  let title: String
  var onRefresh: (() async -> Void)? = nil
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: title)
      ScrollView {
        VStack(alignment: .leading, spacing: 14) { content }
          .padding(14).padding(.bottom, 84)
      }
      .scrollIndicators(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await onRefresh?() }
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button(t("zakat.keyboardDone")) {
          Haptics.impact(.light)
          UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
      }
    }
  }
}

/// Yükleniyor, hata ve boş durum satırı; alan hazırsa `ready` çizilir.
private struct MemberStateView<Ready: View>: View {
  @Environment(\.tokens) private var tokens
  let store: MemberAreaStore
  @ViewBuilder var ready: (MemberArea.Area) -> Ready

  var body: some View {
    if let area = store.area {
      ready(area)
    } else if store.hidden {
      Text(t("member.empty")).font(.subheadline).foregroundStyle(tokens.textSecondary)
    } else if store.failed {
      VStack(alignment: .leading, spacing: 12) {
        Text(t("member.error")).font(.subheadline).foregroundStyle(tokens.textSecondary)
        AppButton(title: t("common.retry"), variant: .outline, loading: store.loading) { Task { await store.load() } }.frame(maxWidth: 180)
      }
    } else {
      ProgressView().tint(tokens.accent).frame(maxWidth: .infinity, minHeight: 120)
    }
  }
}

/// Üye alanı listesi: filtre çipleri ve kartlar.
struct MemberAreaListView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  @State private var filter = MemberAreaLogic.Filter.all
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: t("member.title"), onRefresh: { await store.load(userInitiated: true) }) {
      MemberStateView(store: store) { area in
        MemberQuickLinks(orgId: orgId, area: area)
        chips
        let items = MemberAreaLogic.filtered(area.items, filter)
        let showNotices = MemberAreaLogic.showsClassicNotices(filter) && !area.notices.isEmpty
        if items.isEmpty && !showNotices {
          Text(t(area.items.isEmpty && filter == .all ? "member.empty" : "member.emptyFilter"))
            .font(.subheadline).foregroundStyle(tokens.textSecondary).frame(maxWidth: .infinity, minHeight: 80)
        }
        ForEach(items) { item in
          MemberItemCard(store: store, item: item, compact: true) {
            Haptics.impact(.light)
            HomeNavigation.shared.path.append(.memberItem(orgId, item.id))
          }
        }
        if showNotices { noticesLink(area.notices.count) }
      }
    }
    .task { await store.load() }
  }

  private var chips: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(MemberAreaLogic.Filter.allCases) { item in
          let selected = item == filter
          Button {
            Haptics.selection()
            filter = item
          } label: {
            Text(t(item.titleKey)).font(.subheadline.weight(.semibold))
              .foregroundStyle(selected ? tokens.onAccent : tokens.textPrimary)
              .padding(.horizontal, 14).frame(minHeight: 44)
              .background(selected ? tokens.accent : tokens.surface, in: .capsule)
              .overlay(Capsule().stroke(selected ? .clear : tokens.line, lineWidth: 1))
              .contentShape(.capsule)
          }
          .buttonStyle(PressableStyle())
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
    }
  }

  private func noticesLink(_ count: Int) -> some View {
    Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(.memberNotices(orgId))
    } label: {
      HStack(spacing: 10) {
        Ionicon("megaphone-outline", size: 18, color: tokens.accent)
        Text(t("member.notices.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Spacer()
        Text("\(count)").font(.subheadline).foregroundStyle(tokens.textSecondary).tabularNumbers()
        Ionicon(dirIcon("chevron-forward"), size: 15, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 17.5).frame(maxWidth: .infinity, minHeight: 56)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }
}

/// Kart detayı: tam metin, tüm bağlantılar ve işlemler.
struct MemberItemDetailView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  let itemId: String
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: store.area?.item(itemId).map { $0.card == .text ? t("member.title") : t("member.kind.\($0.card.rawValue)") } ?? t("member.title"),
      onRefresh: { await store.load(userInitiated: true) }) {
      MemberStateView(store: store) { area in
        if let item = area.item(itemId) {
          MemberItemCard(store: store, item: item)
        } else {
          Text(t("member.itemGone")).font(.subheadline).foregroundStyle(tokens.textSecondary)
        }
      }
    }
    .task { await store.load() }
  }
}

/// Klasik etkinlik/duyuru ekranında bulunamayan kimlik için üye alanı öğesini aynı ekranda gösterir; yoksa `fallback`.
struct MemberItemInlineView<Fallback: View>: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  let itemId: String
  @ViewBuilder var fallback: Fallback
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    if store.hidden || (store.failed && store.area == nil) {
      fallback.task { await store.load() }
    } else {
      MemberStateView(store: store) { area in
        if let item = area.item(itemId) {
          MemberItemCard(store: store, item: item)
        } else {
          Text(t("member.itemGone")).font(.subheadline).foregroundStyle(tokens.textSecondary)
        }
      }
      .task { await store.load() }
    }
  }
}

/// Duyurular: klasik duyurular ve `notice` kartları, tarihe göre.
struct MemberNoticesView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  @State private var selected: MemberAreaLogic.NoticeRow?
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: t("member.notices.title"), onRefresh: { await store.load(userInitiated: true) }) {
      MemberStateView(store: store) { area in
        let rows = MemberAreaLogic.noticeRows(area)
        if rows.isEmpty {
          Text(t("member.empty")).font(.subheadline).foregroundStyle(tokens.textSecondary).frame(maxWidth: .infinity, minHeight: 80)
        }
        ForEach(rows) { row in rowView(row) }
      }
    }
    .task { await store.load() }
    .sheet(item: $selected) { row in noticeSheet(row) }
  }

  private func rowView(_ row: MemberAreaLogic.NoticeRow) -> some View {
    Button {
      Haptics.impact(.light)
      if row.classic {
        selected = row
        if row.unread { Task { await store.run(.read(id: row.id), key: "read-" + row.id, silent: true) } }
      } else {
        HomeNavigation.shared.path.append(.memberItem(orgId, row.id))
      }
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          if row.unread {
            Text(t("member.notices.unread")).font(.system(size: 11, weight: .semibold)).foregroundStyle(tokens.onAccent)
              .padding(.horizontal, 8).frame(height: 20).background(tokens.accent, in: .capsule)
          }
          if let date = row.date {
            let text = OrgFormat.date(date)
            if !text.isEmpty { Text(text).font(.system(size: 12)).foregroundStyle(tokens.textSecondary) }
          }
        }
        Text(row.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.leading)
        if !row.body.isEmpty {
          Text(row.body).font(.system(size: 15)).foregroundStyle(tokens.textPrimary).lineLimit(3).multilineTextAlignment(.leading)
        }
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
  }

  private func noticeSheet(_ row: MemberAreaLogic.NoticeRow) -> some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          Text(row.title).font(.title3.bold()).foregroundStyle(tokens.textPrimary)
          let date = OrgFormat.date(row.date)
          if !date.isEmpty { Text(date).font(.footnote).foregroundStyle(tokens.textSecondary) }
          Text(row.body).font(.body).lineSpacing(4).foregroundStyle(tokens.textPrimary).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
      }
      .background(tokens.surface)
      .navigationTitle(t("member.notices.title"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("common.close")) { selected = nil } } }
    }
    .presentationDragIndicator(.visible)
  }
}

/// Üye kartım: ham `profile.card` içeriğiyle QR. Ekran parlaklığı değiştirilmez.
struct MemberCardView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: t("member.card.title"), onRefresh: { await store.load(userInitiated: true) }) {
      MemberStateView(store: store) { area in
        let profile = area.profile
        VStack(spacing: 14) {
          Text(profile.organization).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center)
          Text(profile.name).font(.system(size: 22, weight: .bold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center)
          if let image = OrgQR.image(profile.card), !profile.card.isEmpty {
            Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
              .frame(width: 240, height: 240)
              .padding(14).background(Color.white, in: .rect(cornerRadius: 21))
              .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
              .accessibilityLabel(t("member.card.qrLabel"))
          }
          VStack(spacing: 4) {
            Text(t("member.card.number")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
            Text(MemberAreaLogic.shortCard(profile.card)).font(.system(size: 22, weight: .semibold, design: .monospaced))
              .foregroundStyle(tokens.textPrimary).textSelection(.enabled)
            Text(profile.card.lowercased()).font(.system(size: 11, design: .monospaced)).foregroundStyle(tokens.textSecondary)
              .multilineTextAlignment(.center).textSelection(.enabled)
          }
          .accessibilityElement(children: .combine)
          let joined = OrgFormat.date(profile.joined)
          if !joined.isEmpty {
            Text(t("member.card.joined", ["date": joined])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          }
          Text(t("member.card.hint")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
        }
        .padding(20).frame(maxWidth: .infinity)
        .background(tokens.surface, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
      }
    }
    .task { await store.load() }
  }
}

/// Bildirim tercihleri: dört anahtar. Anahtar hemen döner (iyimser); sunucu reddederse eski durumuna geri alınır.
struct MemberPrefsView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  @State private var local: [String]?
  @State private var syncing = false
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: t("member.prefs.title"), onRefresh: { await store.load(userInitiated: true) }) {
      MemberStateView(store: store) { area in
        Text(t("member.prefs.hint")).font(.subheadline).foregroundStyle(tokens.textSecondary)
        Card {
          ForEach(Array(MemberAreaLogic.categoryKeys.enumerated()), id: \.element) { index, key in
            if index > 0 { Divider().overlay(tokens.line).padding(.vertical, 4) }
            Toggle(isOn: binding(key, muted: local ?? area.profile.muted)) {
              Text(t("member.prefs.\(key)")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
            }
            .tint(tokens.accent).frame(minHeight: 44)
          }
        }
      }
    }
    .task { await store.load() }
  }

  private func binding(_ key: String, muted: [String]) -> Binding<Bool> {
    Binding(
      get: { !muted.contains(key) },
      set: { on in
        local = MemberAreaLogic.toggled(muted, key: key, on: on)
        Task { await sync() }
      })
  }

  /// Bekleyen yerel durumu sırayla sunucuya yazar; başarısızlıkta yerel durum atılır (sunucudaki değer görünür).
  private func sync() async {
    guard !syncing else { return }
    syncing = true
    defer { syncing = false }
    while let want = local {
      let server = store.area?.profile.muted ?? []
      if Set(want) == Set(server) { break }
      if await store.run(.preferences(muted: want), key: "prefs") == false {
        local = nil
        return
      }
    }
    local = nil
  }
}

/// Dua ve öneri gönderme + onaylı dua istekleri.
struct MemberFeedbackView: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  @State private var prayer = true
  @State private var text = ""
  @State private var anonymous = true
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    MemberScreen(title: t("member.feedback.title"), onRefresh: { await store.load(userInitiated: true) }) {
      kindPicker
      TextEditor(text: $text)
        .scrollContentBackground(.hidden)
        .font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
        .frame(minHeight: 140).padding(8)
        .background(tokens.surface, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
        .overlay(alignment: .topLeading) {
          if text.isEmpty {
            Text(t("member.feedback.placeholder")).font(.system(size: 15)).foregroundStyle(tokens.inkSubtle)
              .padding(.horizontal, 13).padding(.vertical, 16).allowsHitTesting(false)
          }
        }
        .onChange(of: text) { _, value in if value.count > 1200 { text = String(value.prefix(1200)) } }
        .accessibilityLabel(t("member.feedback.placeholder"))
      Toggle(isOn: $anonymous) {
        Text(t("member.feedback.anonymous")).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
      }
      .tint(tokens.accent).frame(minHeight: 44)
      AppButton(title: t("member.feedback.send"), loading: store.isBusy("message"), disabled: !MemberAreaLogic.validMessage(text)) { send() }
      if let messages = store.area?.messages, !messages.isEmpty {
        Text(t("member.feedback.prayers")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .padding(.top, 8).accessibilityAddTraits(.isHeader)
        ForEach(messages) { message in
          Card {
            VStack(alignment: .leading, spacing: 4) {
              Text(message.body).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
              Text(message.author ?? t("member.feedback.anonymousAuthor")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
            }
          }
        }
      }
    }
    .task { await store.load() }
  }

  private var kindPicker: some View {
    HStack(spacing: 8) {
      kindButton(true, "member.feedback.prayer")
      kindButton(false, "member.feedback.suggestion")
    }
  }

  private func kindButton(_ value: Bool, _ key: String) -> some View {
    let selected = prayer == value
    return Button {
      Haptics.selection()
      prayer = value
    } label: {
      Text(t(key)).font(.subheadline.weight(.semibold)).foregroundStyle(selected ? tokens.onAccent : tokens.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(selected ? tokens.accent : tokens.surface, in: .capsule)
        .overlay(Capsule().stroke(selected ? .clear : tokens.line, lineWidth: 1))
        .contentShape(.capsule)
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func send() {
    guard MemberAreaLogic.validMessage(text), !store.isBusy("message") else { return }
    Haptics.impact(.medium)
    let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    Task {
      if await store.run(.message(body: body, anonymous: anonymous, prayer: prayer), key: "message") {
        text = ""
        Toast.success(t("member.feedback.sent"))
      }
    }
  }
}

