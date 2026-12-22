import SwiftUI

/// Only the app uses the drawings. Widget glyph names remain unchanged.
extension ActivityType {
  var activitySymbol: String {
    let key = self == .dua ? "salah-dua" : "activity-" + rawValue
    return SalahIcons.paths[key] == nil ? icon : key
  }
}

struct TrackerView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var scenePhase
  @State private var formType: ActivityType? = DebugLaunch.form
  @State private var yearSummary = false
  /// Namaz geçmişinden seçilen gün.
  @State private var selectedDay: DaySelection? = DebugLaunch.day.map(DaySelection.init)

  var body: some View {
    let store = TrackerStore.shared
    let insights = InsightsStore.shared
    VStack(spacing: 0) {
      StandardHeader(title: t("tracker.title"), showBackButton: false) { ProfileButton() }
      ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 0) {
          hero(store.todayLogs)
            .tourAnchor("tracker.hero")
            .padding(.bottom, 14)

          if let id = AuthStore.shared.user?.id, !insights.unavailable {
            let key = "tracker.goal." + String(describing: id)
            GoalCard(storage: key, open: open).id(key).padding(.bottom, 14)
          }

          GroupedCard {
            ForEach(Array(ActivityType.allCases.enumerated()), id: \.element) { i, type in
              if i > 0 { RowDivider(leading: 68) }
              ActivityRow(type: type, logs: store.todayLogs) { open(type) }
            }
          }
          .tourAnchor("tracker.activities")

          if !store.todayLogs.isEmpty {
            SectionLabel(t("tracker.todayEntries")).padding(.top, 21)
            GroupedCard {
              ForEach(Array(store.todayLogs.enumerated()), id: \.element.id) { i, log in
                if i > 0 { RowDivider() }
                LogRow(log: log)
              }
            }
          }

          if AuthStore.shared.isAuthenticated && !insights.unavailable {
            SectionLabel(t("insights.section")).padding(.top, 21).id("insights")
            VStack(spacing: 14) {
              if YearSummaryStore.available { YearSummaryEntryCard { yearSummary = true }.tourAnchor("tracker.year") }
              RecapCard().tourAnchor("tracker.insights")
              HeatmapCard { date in
                guard let day = parseLocalDate(date) else { return }
                Haptics.impact(.light)
                selectedDay = DaySelection(day: day)
              }
              .tourAnchor("tracker.heatmap")
              HatimCard().tourAnchor("tracker.hatim")
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
      .refreshable { await load() }
      .tourScroll(proxy, top: "tracker.hero")
      .task(id: AppLinks.shared.pendingInsights) {
        // salah://istatistik ile gelince istatistikler bölümüne kaydır.
        guard AppLinks.shared.pendingInsights else { return }
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation { proxy.scrollTo("insights", anchor: .top) }
        AppLinks.shared.pendingInsights = false
      }
      }
    }
    .learnBackground()
    .fullScreenCover(isPresented: $yearSummary) { YearSummaryView().environment(\.tokens, tokens) }
    .task { await load() }
    // Sekmeye girişliyken ilk girişte bir kez (istatistikler gelsin diye kısa bekler).
    .task(id: TourStore.shared.replayNonce) {
      guard AuthStore.shared.isAuthenticated else { return }
      let tours = TourStore.shared
      let tour: Tour = !tours.isDone("tracker") ? .tracker : !tours.isDone("trackerNew") ? .trackerNew : .trackerNew2
      await tours.startIfNeeded(tour) {
        let anchors = TourStore.shared.anchors
        let idle = formType == nil && selectedDay == nil && !yearSummary
        if tour.id == "trackerNew2" { return idle && !insights.unavailable && (anchors["tracker.heatmap"] != nil || anchors["tracker.hatim"] != nil) }
        return idle && anchors["tracker.activities"] != nil && (insights.unavailable || anchors["tracker.insights"] != nil)
      }
    }
    // İbadet widget'ı / derin bağlantıyla gelen tür: ilgili kayıt formu açılır.
    .task(id: AppLinks.shared.pendingForm) {
      guard let type = AppLinks.shared.pendingForm else { return }
      AppLinks.shared.pendingForm = nil
      formType = type
    }
    .onChange(of: store.todayLogs.count) { Task { await insights.fetchAll() } }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await load() } }
    }
    .sheet(item: $selectedDay) { sel in
      DayDetailView(day: sel.day) { selectedDay = nil }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(tokens.canvas)
        .presentationCornerRadius(24)
        .environment(\.tokens, tokens)
    }
    .sheet(item: $formType) { type in
      LogFormView(type: type) { formType = nil }
        .presentationDetents([.fraction(0.8), .fraction(0.9), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(tokens.surface)
        .presentationCornerRadius(24)
        .environment(\.tokens, tokens)
    }
  }

  private func hero(_ logs: [TrackerLog]) -> some View {
    let types = Set(logs.compactMap(\.type)).count
    let date = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localizer.shared.locale))
    return HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 3.5) {
        Text(date.capitalized(with: Localizer.shared.locale))
          .font(.system(size: 15))
          .foregroundStyle(.white.opacity(0.7))
        HStack(alignment: .firstTextBaseline, spacing: 5.25) {
          Text("\(logs.count)")
            .font(.system(size: 44, weight: .light))
            .foregroundStyle(.white)
            .tabularNumbers()
          Text(t("tracker.hero.entries"))
            .font(.system(size: 15))
            .foregroundStyle(.white.opacity(0.75))
        }
      }
      Spacer(minLength: 0)
      VStack(spacing: 6) {
        let total = ActivityType.allCases.count
        ZStack {
          ForEach(0..<total, id: \.self) { i in
            Circle()
              .trim(from: (CGFloat(i) + 0.09) / CGFloat(total), to: (CGFloat(i) + 0.91) / CGFloat(total))
              .stroke(i < types ? Gold.s300 : Color.white.opacity(0.24), style: StrokeStyle(lineWidth: 5, lineCap: .round))
              .rotationEffect(.degrees(-90))
          }
          Text("\(types)/\(total)").font(.system(size: 19, weight: .semibold))
            .foregroundStyle(Gold.s300).tabularNumbers()
        }.frame(width: 68, height: 68)
        Text(t("tracker.hero.types")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
          .multilineTextAlignment(.center)
      }.accessibilityElement(children: .combine)
    }
    .padding(17.5)
    .background(tokens.heroBand, in: .rect(cornerRadius: 21))
  }

  private func open(_ type: ActivityType) {
    Haptics.impact(.light)
    formType = type
  }

  private func load() async {
    TrackerStore.shared.ensureFreshToday()
    async let logs: Void = TrackerStore.shared.fetchTodayLogs()
    async let stats: Void = InsightsStore.shared.fetchAll()
    _ = await (logs, stats)
  }
}

/// Isı haritasında dokunulan gün (sayfa kimliği).
struct DaySelection: Identifiable {
  let day: Date
  var id: Date { day }
}

extension ActivityType: Identifiable {
  var id: String { rawValue }
}

struct ActivityRow: View {
  @Environment(\.tokens) private var tokens
  let type: ActivityType
  let logs: [TrackerLog]
  let onTap: () -> Void

  var body: some View {
    let total = TrackerText.aggregate(logs, type)
    let count = logs.filter { $0.type == type }.count
    let has = count > 0
    let summary =
      has
      ? (total > 0 ? "\(formatNumber(total)) \(type.unit)".trimmingCharacters(in: .whitespaces) : t("tracker.summary.entries", ["count": count]))
        + (count > 1 ? t("tracker.summary.moreEntries", ["count": count]) : "")
      : t("tracker.summary.none")

    Button(action: onTap) {
      HStack(spacing: 10.5) {
        Ionicon(type.activitySymbol, size: 22, color: has ? tokens.onAccent : tokens.accent, detail: has ? nil : tokens.gold)
          .frame(width: 35, height: 35)
          .background(has ? tokens.accent : tokens.accentSoft, in: .circle)
        VStack(alignment: .leading, spacing: 1.75) {
          Text(type.label)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(tokens.textPrimary)
          Text(summary)
            .font(.system(size: 13, weight: has ? .medium : .regular))
            .foregroundStyle(has ? (tokens.accentText) : tokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Ionicon("add", size: 20, color: tokens.accent)
          .frame(width: 32, height: 32).background(tokens.accentSoft, in: .circle)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 10.5)
      .contentShape(.rect)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.6))
    .accessibilityLabel(t("tracker.addA11y", ["label": type.label, "summary": summary]))
  }
}

struct LogRow: View {
  @Environment(\.tokens) private var tokens
  let log: TrackerLog
  /// Varsayılan: bugünün listesinden silme.
  var onDelete: (() async -> Void)?

  var body: some View {
    let label = log.type?.label ?? log.activity_type
    HStack(spacing: 10.5) {
      VStack(alignment: .leading, spacing: 1.75) {
        Text(label)
          .font(.system(size: 15, weight: .medium))
          .foregroundStyle(tokens.textPrimary)
        Text(TrackerText.valueLabel(log))
          .font(.system(size: 13))
          .foregroundStyle(tokens.textSecondary)
        if let notes = log.notes, !notes.isEmpty {
          Text(notes)
            .font(.system(size: 13))
            .lineSpacing(2)
            .foregroundStyle(tokens.inkSecondary)
            .lineLimit(3)
            .padding(.top, 3.5)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        AppAlert.confirm(
          t("tracker.delete.title"), t("tracker.delete.message"),
          confirmText: t("tracker.delete.confirm"), destructive: true
        ) {
          Haptics.impact(.medium)
          if let onDelete { await onDelete() } else { try? await TrackerStore.shared.delete(log.id) }
        }
      } label: {
        Ionicon("trash-outline", size: 17, color: tokens.inkSubtle)
          .frame(width: 31.5, height: 31.5)
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(t("tracker.delete.a11y", ["label": label]))
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10.5)
  }
}

/// Sekme kökü başlığındaki profil düğmesi. RN: StandardHeader `showProfile`.
struct ProfileButton: View {
  @Environment(\.tokens) private var tokens
  /// Varsayılan: oturum varsa Ana Sayfa yığınında profil, yoksa giriş (RN StandardHeader `showProfile`).
  var action: (() -> Void)?
  var learn = false

  var body: some View {
    let look = tokens.learn
    Button(action: {
      Haptics.impact(.light)
      if let action { action() } else { Self.openProfile() }
    }) {
      UserAvatar(iconColor: learn ? look.muted : tokens.inkMuted)
        .frame(width: 35, height: 35)
        .background(learn ? look.quranCard : tokens.surface, in: .circle)
        .clipShape(.circle)
        .overlay(Circle().stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("common.profile"))
  }

  static func openProfile() {
    guard AuthStore.shared.isAuthenticated else { return AuthFlow.shared.present() }
    HomeNavigation.shared.path = [.profile]
    NotificationNavigation.shared.requestHome()
  }
}


private struct GoalCard: View {
  @Environment(\.tokens) private var tokens
  let storage: String
  let open: (ActivityType) -> Void
  @State private var goal: WorshipGoal?
  @State private var editing = false
  @State private var draft = WorshipGoal()
  @State private var amount = "7"

  init(storage: String, open: @escaping (ActivityType) -> Void) {
    self.storage = storage
    self.open = open
    _goal = State(initialValue: WorshipGoal.decode(LocalStore.string(storage)))
  }

  var body: some View {
    Card {
      Button {
        draft = goal ?? WorshipGoal()
        amount = String(draft.target)
        editing.toggle()
      } label: {
        HStack(spacing: 10) {
          Ionicon((goal?.type.activitySymbol) ?? "flag-outline", size: 20, color: tokens.accent)
          Text(goal.map { $0.type.label + " · " + period($0.days) } ?? t("personalGoal.title"))
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Spacer()
          Ionicon(editing ? "chevron-up" : "chevron-down", size: 17, color: tokens.textSecondary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
      if editing { editor }
      else if let goal { status(goal) }
    }
  }

  private func period(_ days: Int) -> String { t("personalGoal.period", ["days": days]) }
  private func unit(_ type: ActivityType) -> String { type == .quran ? type.unit : t("personalGoal.entries") }

  @ViewBuilder private func status(_ g: WorshipGoal) -> some View {
    let insights = InsightsStore.shared
    if let r = insights.recap(g.days == 7 ? .week : .month) {
      let done = g.count(r)
      AppProgressBar(value: Double(done), total: Double(g.target), height: 7).padding(.top, 12)
      Text("\(done) / \(g.target) " + unit(g.type) + (done >= g.target ? " · " + t("personalGoal.done") : ""))
        .font(.subheadline).foregroundStyle(tokens.textSecondary).padding(.top, 6)
      if let month = insights.recap(.month), month.to == r.to, r.to == localDateString(),
         let n = g.suggestion(done: done, monthly: g.count(month), loggedToday: TrackerStore.shared.todayLogs.contains { $0.type == g.type }) {
        Button { open(g.type) } label: {
          HStack {
            Text(t("personalGoal.today") + " · \(n) " + unit(g.type))
            Spacer()
            Ionicon("add", size: 20, color: tokens.accent)
          }.font(.subheadline.weight(.medium)).foregroundStyle(tokens.accent).frame(minHeight: 42).contentShape(Rectangle())
        }
      }
    } else {
      Text("\(g.target) " + unit(g.type)).foregroundStyle(tokens.textSecondary)
    }
  }

  private var editor: some View {
    VStack(spacing: 12) {
      FlowLayout(spacing: 6) {
        ForEach(ActivityType.allCases, id: \.self) { type in
          Chip(title: type.label, selected: draft.type == type) { draft.type = type }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 8) {
        ForEach([7, 30], id: \.self) { days in
          Chip(title: period(days), selected: draft.days == days) { draft.days = days }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      HStack {
        NumberStepper(value: Binding(get: { amount }, set: { amount = String($0.filter(\.isNumber).prefix(4)) }), range: 1...9999)
        Text(unit(draft.type)).font(.subheadline).foregroundStyle(tokens.textSecondary)
      }
      HStack {
        AppButton(title: t("common.cancel"), variant: .secondary) { editing = false }
        AppButton(title: t("common.save")) {
          guard let n = Int(amount), n > 0 else { return }
          draft.target = n
          save(draft)
        }.disabled((Int(amount) ?? 0) < 1)
      }
      if goal != nil {
        Button { save(nil) } label: {
          HStack(spacing: 6) {
            Ionicon("trash-outline", size: 16, color: tokens.textSecondary)
            Text(t("common.delete")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary)
          }.frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(PressableStyle())
      }
    }.padding(.top, 12)
  }

  private func save(_ value: WorshipGoal?) {
    LocalStore.set(value?.encoded, for: storage)
    goal = value
    editing = false
  }
}
