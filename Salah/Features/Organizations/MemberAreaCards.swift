import SwiftUI

/// Dernek sayfasındaki native "Üye alanı" bloğu: başlık, öne çıkan kartlar, hızlı erişim.
struct MemberAreaBlock: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  private var store: MemberAreaStore { .shared(orgId) }

  var body: some View {
    if !store.hidden {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          Ionicon("people-outline", size: 18, color: tokens.accent)
          Text(t("member.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            .accessibilityAddTraits(.isHeader)
          Spacer(minLength: 8)
          Button {
            Haptics.impact(.light)
            HomeNavigation.shared.path.append(.memberArea(orgId))
          } label: {
            HStack(spacing: 4) {
              Text(t("member.seeAll")).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.accentText)
              Ionicon(dirIcon("chevron-forward"), size: 14, color: tokens.accentText)
            }
            .frame(minHeight: 44).contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
        }
        content
        if let area = store.area { MemberQuickLinks(orgId: orgId, area: area) }
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    if let area = store.area {
      let featured = area.featuredItems
      if featured.isEmpty {
        Card { Text(t("member.empty")).font(.subheadline).foregroundStyle(tokens.textSecondary) }
      } else {
        ForEach(featured) { item in
          MemberItemCard(store: store, item: item, compact: true) {
            Haptics.impact(.light)
            HomeNavigation.shared.path.append(.memberItem(orgId, item.id))
          }
        }
      }
    } else if store.failed {
      Card {
        VStack(alignment: .leading, spacing: 12) {
          Text(t("member.error")).font(.subheadline).foregroundStyle(tokens.textSecondary)
          AppButton(title: t("common.retry"), variant: .outline) { Task { await store.load() } }.frame(maxWidth: 180)
        }
      }
    } else {
      Card {
        ProgressView().tint(tokens.accent).frame(maxWidth: .infinity, minHeight: 44)
      }
    }
  }
}

/// Hızlı erişim: Duyurular, Üye kartım, Dua ve öneri, Bildirimler (+ yakındaki dernekler).
struct MemberQuickLinks: View {
  @Environment(\.tokens) private var tokens
  let orgId: String
  let area: MemberArea.Area
  var includeNearby = false

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        if area.announcements { link("megaphone-outline", "member.notices.title", .memberNotices(orgId)) }
        link("qr-code-outline", "member.card.title", .memberCard(orgId))
        link("chatbubble-ellipses-outline", "member.feedback.title", .memberFeedback(orgId))
        link("notifications-outline", "member.prefs.title", .memberPrefs(orgId))
        if includeNearby && !area.nearby.isEmpty { link("location-outline", "member.nearby.title", .memberNearby(orgId)) }
      }
    }
  }

  private func link(_ icon: String, _ key: String, _ route: HomeRoute) -> some View {
    Button {
      Haptics.impact(.light)
      HomeNavigation.shared.path.append(route)
    } label: {
      HStack(spacing: 8) {
        Ionicon(icon, size: 16, color: tokens.accent)
        Text(t(key)).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.textPrimary).lineLimit(1)
      }
      .padding(.horizontal, 14).frame(minHeight: 44)
      .background(tokens.surface, in: .capsule)
      .overlay(Capsule().stroke(tokens.line, lineWidth: 1))
      .contentShape(.capsule)
    }
    .buttonStyle(PressableStyle())
  }
}

private struct ImageTarget: Identifiable {
  let url: URL
  var id: String { url.absoluteString }
}

/// Üye alanı kartı. `compact`: listede ve dernek sayfasında; detayda tam hal.
struct MemberItemCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  let store: MemberAreaStore
  let item: MemberArea.Item
  var compact = false
  var onOpen: (() -> Void)? = nil
  @State private var answer = ""
  @State private var amount = ""
  @State private var viewing: ImageTarget?

  private var busy: Bool { store.isBusy(item.id) }
  private var gold: Color { tokens.isDark ? Gold.s300 : Gold.s700 }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let onOpen {
        Button(action: onOpen) { header.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
          .buttonStyle(PressableStyle())
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isButton)
      } else {
        header.accessibilityElement(children: .combine)
      }
      if item.card != .gallery { inlineImages }
      interactive
      if !compact { linkList }
    }
    .padding(17.5)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(item.card == .welcome ? tokens.accentSoft : tokens.surface, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(item.pinned ? gold.opacity(0.6) : tokens.line, lineWidth: 1))
    .overlay(alignment: .topTrailing) {
      if busy { ProgressView().tint(tokens.accent).padding(14) }
    }
    .sheet(item: $viewing) { target in MemberImageViewer(url: target.url) }
  }

  // MARK: Üst bölüm

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        if item.card != .text {
          Text(t("member.kind.\(item.card.rawValue)")).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.accent)
        }
        if item.pinned {
          Text(t("member.pinned")).font(.system(size: 11, weight: .semibold)).foregroundStyle(gold)
            .padding(.horizontal, 8).frame(height: 20)
            .background(tokens.isDark ? Gold.s500.opacity(0.2) : Gold.s100, in: .capsule)
        }
      }
      if !item.title.isEmpty {
        Text(item.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .multilineTextAlignment(.leading)
      }
      if !item.body.isEmpty {
        Text(item.body).font(.system(size: 15)).lineSpacing(2).foregroundStyle(tokens.textPrimary)
          .lineLimit(compact ? 4 : nil).multilineTextAlignment(.leading)
      }
      if let text = Self.schedule(item) {
        Text(text).font(.system(size: 13, weight: item.card == .event ? .semibold : .regular))
          .foregroundStyle(item.card == .event ? tokens.accentText : tokens.textSecondary).tabularNumbers()
      }
      if item.card == .event, let days = MemberAreaLogic.daysLeft(item) {
        Text(days == 0 ? t("member.today") : t("member.daysLeft", ["n": days]))
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(gold)
      }
      if let teacher = item.teacher, !teacher.isEmpty {
        Text(t("member.teacher", ["name": teacher])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      }
    }
  }

  /// Tarih satırı: `when` (ISO ise seçili dilde biçimlenir, değilse ham metin), yoksa `start - end`.
  static func schedule(_ item: MemberArea.Item) -> String? {
    func format(_ raw: String) -> String {
      let text = OrgFormat.date(raw, time: true)
      return text.isEmpty ? raw : text
    }
    if let when = item.when, !when.isEmpty { return format(when) }
    guard let start = item.start, !start.isEmpty else { return nil }
    var text = format(start)
    if let end = item.end, !end.isEmpty { text += " - " + format(end) }
    return text
  }

  // MARK: İşlemler

  @ViewBuilder
  private var interactive: some View {
    if let place = item.place, !place.isEmpty {
      Button {
        Haptics.impact(.light)
        if let url = MemberAreaLogic.mapURL(place) { open(url) }
      } label: {
        HStack(spacing: 6) {
          Ionicon("location-outline", size: 15, color: tokens.accentText)
          Text(place).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.accentText).multilineTextAlignment(.leading)
        }
        .frame(minHeight: 44, alignment: .leading).contentShape(.rect)
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(t("member.openMap") + ": " + place)
    }
    switch item.card {
    case .event, .activity, .text: participation
    case .progress: progressSection
    case .poll: if !compact { pollSection } else { pollSummary }
    case .form: if !compact { formSection } else { formSummary }
    case .dues: duesSection
    case .certificate: certificateSection
    case .gallery: gallerySection
    case .notice: noticeSection
    case .welcome: welcomeSection
    }
  }

  private func confirmLeave() {
    AppAlert.confirm(t("member.leave"), t("member.leaveConfirm")) {
      await store.run(.reply(id: item.id, answer: nil), key: item.id)
    }
  }

  private var participation: some View {
    VStack(alignment: .leading, spacing: 8) {
      if item.card != .text || item.actions.contains(.join) || item.actions.contains(.leave) {
        if let counter = MemberAreaLogic.counterText(item) {
          Text(counter).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }
        statusLine
        if item.closed {
          Text(t("member.closed")).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.textSecondary)
        }
        if item.actions.contains(.join) {
          AppButton(title: t(MemberAreaLogic.joinTitleKey(item)), loading: busy) {
            Haptics.impact(.medium)
            Task { await store.run(.reply(id: item.id, answer: "yes"), key: item.id) }
          }
        }
        if item.actions.contains(.leave) {
          AppButton(title: t("member.leave"), variant: .outline, disabled: busy) {
            Haptics.impact(.light)
            confirmLeave()
          }
        }
      }
    }
  }

  @ViewBuilder
  private var statusLine: some View {
    switch MemberAreaLogic.participation(item) {
    case .waitlist(let n):
      Text(t("member.waitlist", ["n": n])).font(.system(size: 14, weight: .semibold)).foregroundStyle(gold)
    case .approved:
      Text(t("member.approved")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
    case .joined:
      Text(t("member.joined")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
    case nil:
      EmptyView()
    }
  }

  @ViewBuilder
  private var progressSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let fraction = MemberAreaLogic.progressFraction(item), let goal = item.goal {
        ProgressView(value: fraction).tint(tokens.accent)
          .accessibilityValue("\(Int(MemberAreaLogic.progressValue(item))) / \(Int(goal))")
        Text("\(Int(MemberAreaLogic.progressValue(item))) / \(Int(goal))").font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
      }
      participation
      if !compact && item.actions.contains(.contribute) { contributeField }
    }
  }

  private var contributeField: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(t(MemberAreaLogic.contributeKey(item))).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
      HStack(spacing: 10) {
        TextField("", text: $amount)
          .keyboardType(.numberPad).font(.system(size: 16)).foregroundStyle(tokens.textPrimary).tabularNumbers()
          .padding(.horizontal, 14).frame(height: 42)
          .background(tokens.surface, in: .rect(cornerRadius: 10.5))
          .overlay(RoundedRectangle(cornerRadius: 10.5).stroke(tokens.line, lineWidth: 1))
          .accessibilityLabel(t(MemberAreaLogic.contributeKey(item)))
        AppButton(title: t("member.contributeSave"), loading: busy, disabled: MemberAreaLogic.contribution(amount, goal: item.goal) == nil) {
          guard let value = MemberAreaLogic.contribution(amount, goal: item.goal) else { return }
          Haptics.impact(.medium)
          Task { await store.run(.reply(id: item.id, answer: String(value)), key: item.id) }
        }
        .frame(maxWidth: 170)
      }
    }
    .task(id: item.mine.answer) {
      amount = item.mine.answer.flatMap { Int($0) }.map(String.init) ?? String(Int(item.contributed))
    }
  }

  @ViewBuilder
  private var pollSummary: some View {
    if let answer = item.mine.answer {
      Text(t("member.yourVote") + ": " + answer).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
    }
  }

  private var pollSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      ForEach(Array(item.options.enumerated()), id: \.offset) { index, option in
        pollOption(index: index, option: option)
      }
      if item.closed {
        Text(t("member.closed")).font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.textSecondary)
      }
      if item.actions.contains(.leave), item.mine.answer != nil {
        Button {
          Haptics.impact(.light)
          Task { await store.run(.reply(id: item.id, answer: nil), key: item.id) }
        } label: {
          Text(t("member.unvote")).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.accentText)
            .frame(minHeight: 44, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .disabled(busy)
      }
    }
  }

  private func pollOption(index: Int, option: String) -> some View {
    let selected = item.mine.answer == option
    let fraction = MemberAreaLogic.pollFraction(item, index: index)
    return Button {
      guard !selected else { return }
      Haptics.impact(.medium)
      Task { await store.run(.reply(id: item.id, answer: option), key: item.id) }
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Ionicon(selected ? "checkmark-circle" : "ellipse-outline", size: 20, color: selected ? tokens.accent : tokens.inkSubtle)
          Text(option).font(.system(size: 15, weight: selected ? .semibold : .regular)).foregroundStyle(tokens.textPrimary)
            .multilineTextAlignment(.leading)
          Spacer(minLength: 6)
          if let totals = item.totals, index < totals.count {
            Text(t("member.votes", ["n": totals[index]])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
          }
        }
        if let fraction {
          ProgressView(value: fraction).tint(tokens.accent)
        }
        if selected {
          Text(t("member.yourVote")).font(.system(size: 12, weight: .semibold)).foregroundStyle(tokens.accentText)
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 44)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(selected ? tokens.accentSoft : .clear, in: .rect(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? tokens.accent : tokens.line, lineWidth: 1))
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .disabled(busy || !item.actions.contains(.vote))
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder
  private var formSummary: some View {
    if item.mine.answer != nil {
      Text(t("member.answerSaved")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
    }
  }

  @ViewBuilder
  private var formSection: some View {
    if item.actions.contains(.answer) {
      VStack(alignment: .leading, spacing: 10) {
        TextEditor(text: $answer)
          .scrollContentBackground(.hidden)
          .font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          .frame(minHeight: 96)
          .padding(8)
          .background(tokens.surface, in: .rect(cornerRadius: 14))
          .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
          .overlay(alignment: .topLeading) {
            if answer.isEmpty {
              Text(t("member.answerPlaceholder")).font(.system(size: 15)).foregroundStyle(tokens.inkSubtle)
                .padding(.horizontal, 13).padding(.vertical, 16).allowsHitTesting(false)
            }
          }
          .onChange(of: answer) { _, value in if value.count > 1500 { answer = String(value.prefix(1500)) } }
        AppButton(title: t("member.answerSend"), loading: busy, disabled: !MemberAreaLogic.validAnswer(answer)) {
          Haptics.impact(.medium)
          Task {
            if await store.run(.reply(id: item.id, answer: answer.trimmingCharacters(in: .whitespacesAndNewlines)), key: item.id) {
              Toast.success(t("member.answerSaved"))
            }
          }
        }
        if item.actions.contains(.leave), item.mine.answer != nil {
          AppButton(title: t("member.leave"), variant: .outline, disabled: busy) { Haptics.impact(.light); confirmLeave() }
        }
      }
      .task(id: item.mine.answer) { answer = item.mine.answer ?? "" }
    } else if let saved = item.mine.answer {
      Text(saved).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
    }
  }

  @ViewBuilder
  private var duesSection: some View {
    switch MemberAreaLogic.dues(item) {
    case .verified:
      Text(t("member.paymentVerified")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
    case .reported:
      Text(t("member.paymentReported")).font(.system(size: 14, weight: .semibold)).foregroundStyle(gold)
      if item.actions.contains(.leave) {
        AppButton(title: t("member.leave"), variant: .outline, disabled: busy) { Haptics.impact(.light); confirmLeave() }
      }
    case .none:
      if item.actions.contains(.reportPayment) {
        AppButton(title: t("member.reportPayment"), loading: busy) {
          Haptics.impact(.medium)
          Task { await store.run(.reply(id: item.id, answer: "yes"), key: item.id) }
        }
      }
    }
  }

  private var certificateSection: some View {
    VStack(spacing: 6) {
      Ionicon("ribbon-outline", size: 28, color: gold)
      Text(t("member.certificateHolder", ["name": store.area?.profile.name ?? ""]))
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity).padding(16)
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(gold, lineWidth: 1.5))
    .accessibilityElement(children: .combine)
  }

  /// Galeri dışı kartlardaki görseller: tam genişlikte; özette yalnız ilki. Dokununca tam ekran.
  @ViewBuilder
  private var inlineImages: some View {
    let images = item.links.filter { $0.type == .image }.compactMap { MemberAreaLogic.safeURL($0.url) }
    ForEach(Array((compact ? Array(images.prefix(1)) : images).enumerated()), id: \.offset) { _, url in
      Button { Haptics.impact(.light); viewing = ImageTarget(url: url) } label: {
        Color.clear.aspectRatio(16 / 10, contentMode: .fit)
          .overlay { RemoteImage(url: url) { tokens.fill } }
          .clipShape(.rect(cornerRadius: 14))
          .contentShape(.rect)
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(t("member.link.image"))
    }
  }

  private var gallerySection: some View {
    let images = item.links.filter { $0.type == .image }
    let shown = compact ? Array(images.prefix(2)) : images
    return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
      ForEach(shown) { link in
        if let url = MemberAreaLogic.safeURL(link.url) {
          Button { Haptics.impact(.light); viewing = ImageTarget(url: url) } label: {
            Color.clear.aspectRatio(1, contentMode: .fit)
              .overlay { RemoteImage(url: url) { tokens.fill } }
              .clipShape(.rect(cornerRadius: 14))
              .contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("member.link.image"))
        }
      }
    }
  }

  @ViewBuilder
  private var noticeSection: some View {
    if item.mine.answer != nil {
      HStack(spacing: 6) {
        Ionicon("checkmark-circle", size: 16, color: tokens.accent)
        Text(t("member.acknowledged")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accentText)
      }
    } else if item.actions.contains(.acknowledge) {
      AppButton(title: t("member.acknowledge"), loading: busy) {
        Haptics.impact(.medium)
        Task { await store.run(.reply(id: item.id, answer: "yes"), key: item.id) }
      }
    }
  }

  @ViewBuilder
  private var welcomeSection: some View {
    if item.actions.contains(.dismissWelcome) {
      AppButton(title: t("member.dismissWelcome"), loading: busy) {
        Haptics.impact(.medium)
        Task { await store.run(.welcome, key: item.id) }
      }
    }
  }

  // MARK: Bağlantılar

  @ViewBuilder
  private var linkList: some View {
    // Görseller bağlantı satırı olarak değil, kartın içinde gösterilir (inlineImages / gallerySection).
    let others = item.links.filter { $0.type != .image }
    ForEach(others) { link in
      if let url = MemberAreaLogic.safeURL(link.url) {
        Button {
          Haptics.impact(.light)
          if link.type == .image { viewing = ImageTarget(url: url) } else { open(url) }
        } label: {
          HStack(spacing: 10) {
            if link.type == .image {
              RemoteImage(url: url) { tokens.fill }.frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
            } else {
              Ionicon(Self.icon(link.type), size: 18, color: tokens.accent)
                .frame(width: 34, height: 34).background(tokens.accentSoft, in: .circle)
            }
            VStack(alignment: .leading, spacing: 2) {
              Text(t("member.link.\(link.type.rawValue)")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
              if !link.label.isEmpty {
                Text(link.label).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).lineLimit(1)
              }
            }
            Spacer(minLength: 6)
            Ionicon("open-outline", size: 15, color: tokens.inkSubtle)
          }
          .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
      }
    }
  }

  static func icon(_ type: MemberArea.LinkType) -> String {
    switch type {
    case .image: "image-outline"
    case .video: "play-circle-outline"
    case .live: "radio-outline"
    case .document: "document-text-outline"
    case .map: "location-outline"
    case .web: "link-outline"
    }
  }

  private func open(_ url: URL) {
    openURL(url) { accepted in
      if !accepted { Toast.error(t("community.openLinkError")) }
    }
  }
}

/// Görseli tam ekran gösterir.
struct MemberImageViewer: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let url: URL

  var body: some View {
    NavigationStack {
      RemoteImage(url: url, fit: true) { ProgressView().tint(tokens.accent) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tokens.surface)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button(t("common.close")) { dismiss() } }
        }
    }
    .presentationDragIndicator(.visible)
  }
}
