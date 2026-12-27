import SwiftUI
import LocalAuthentication

/// Only the app uses the drawings. Widget glyph names remain unchanged.
extension ActivityType {
  var activitySymbol: String {
    let key = self == .dua ? "salah-dua" : "activity-" + rawValue
    return SalahIcons.paths[key] == nil ? icon : key
  }
}

struct TrackerView: View {
  var body: some View {
    let id = AuthStore.shared.user?.id ?? "guest"
    PrivateTracker(id: id).id(id)
  }
}

private struct PrivateTracker: View {
  let id: String
  @Environment(\.scenePhase) private var phase
  @Environment(\.tokens) private var colors
  @State private var enabled: Bool
  @State private var unlocked = false
  @State private var context: LAContext?
  @State private var failed = false
  init(id: String) {
    self.id = id
    _enabled = State(initialValue: LocalStore.string("tracker.lock." + id) == "1")
  }
  var body: some View {
    Group {
      if enabled && !unlocked {
        VStack(spacing: 20) {
          Text(t("tracker.title")).font(.title.bold()).foregroundStyle(colors.textPrimary)
          LibraryAction(icon: "lock-closed-outline", label: t("toolsHub.unlock")) { authenticate(toggle: false) }
          if failed { Text(t("common.retry")).foregroundStyle(colors.textSecondary) }
        }.padding().frame(maxWidth: .infinity, maxHeight: .infinity).learnBackground()
      } else {
        TrackerContents(enabled: enabled, toggle: { authenticate(toggle: true) })
      }
    }
    .onChange(of: phase) { _, next in
      if next == .background { relock() }
    }
    .onDisappear { relock() }
  }
  private func relock() {
    context?.invalidate()
    context = nil
    unlocked = false
  }
  private func authenticate(toggle: Bool) {
    guard context == nil else { return }
    let auth = LAContext()
    context = auth
    Task {
      let ok = (try? await auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: t("tracker.title"))) == true
      guard context === auth, phase != .background else { return }
      context = nil
      failed = !ok
      guard ok else { return }
      if toggle {
        enabled.toggle()
        LocalStore.set(enabled ? "1" : nil, for: "tracker.lock." + id)
      }
      unlocked = true
    }
  }
}

private struct TrackerContents: View {
  let enabled: Bool
  let toggle: () -> Void
  @State private var calendarOpen = false
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var scenePhase
  @State private var formType: ActivityType? = DebugLaunch.form
  @State private var yearSummary = false
  /// Namaz geçmişinden seçilen gün.
  @State private var selectedDay: DaySelection? = DebugLaunch.day.map(DaySelection.init)
  /// Şeritte seçili geçmiş gün; nil bugün.
  @State private var pastDay: Date?
  @State private var pastDone: Set<String> = []
  @State private var pastLogs: [TrackerLog] = []

  var body: some View {
    let visibleLogs = AuthStore.shared.isAuthenticated ? TrackerStore.shared.todayLogs : GuestJournal.shared.logs(localDateString())
    let insights = InsightsStore.shared
    VStack(spacing: 0) {
      StandardHeader(title: t("tracker.title"), showBackButton: false) { ProfileButton() }
      DayStrip(selected: pastDay ?? Calendar.current.startOfDay(for: Date())) { select($0) }
      ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 0) {
          hero(pastDay == nil ? visibleLogs : pastLogs, day: pastDay ?? Date())
            .tourAnchor("tracker.hero")
            .padding(.bottom, 14)

          if !AuthStore.shared.isAuthenticated {
            Text(t("tracker.guestStorage")).font(.footnote).foregroundStyle(tokens.textSecondary)
              .frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,14)
          }
          LibraryAction(icon: enabled ? "lock-closed-outline" : "lock-open-outline", label: t("toolsHub.lock"), selected: enabled, action: toggle)
          LibraryAction(icon: "calendar-outline", label: t("toolsHub.compare") + " · " + t("toolsHub.diary")) { calendarOpen = true }
            .padding(.vertical, 12)
          if let pastDay {
            DayDetailContent(day: pastDay, done: $pastDone, logs: $pastLogs)
          } else {
            if let id = AuthStore.shared.user?.id, !insights.unavailable {
              let key = "tracker.goal." + String(describing: id)
              GoalBoard(storage: key, open: open).id(key)
            }

            GroupedCard {
              ForEach(Array(ActivityType.allCases.enumerated()), id: \.element) { i, type in
                if i > 0 { RowDivider(leading: 68) }
                ActivityRow(type: type, logs: visibleLogs) { open(type) }
              }
            }
            .tourAnchor("tracker.activities")

            if !visibleLogs.isEmpty {
              SectionLabel(t("tracker.todayEntries")).padding(.top, 21)
              GroupedCard {
                ForEach(Array(visibleLogs.enumerated()), id: \.element.id) { i, log in
                  if i > 0 { RowDivider() }
                  LogRow(log: log)
                }
              }
            }

            if AuthStore.shared.isAuthenticated && !insights.unavailable {
              SectionLabel(t("insights.section")).padding(.top, 21).id("insights")
              VStack(spacing: 14) {
                RecapCard().tourAnchor("tracker.insights")
                if YearSummaryStore.available {
                  YearSummaryEntryCard(locked: PlusFeature.insights.locked) {
                    PlusFlow.shared.require(.insights) { yearSummary = true }
                  }.tourAnchor("tracker.year")
                }
                if PlusFeature.insights.locked {
                  PlusInsightsCard()
                } else {
                  HeatmapCard { date in
                    guard let day = parseLocalDate(date) else { return }
                    Haptics.impact(.light)
                    selectedDay = DaySelection(day: day)
                  }
                  .tourAnchor("tracker.heatmap")
                  HatimCard().tourAnchor("tracker.hatim")
                }
              }
              // Üyelik gelince ya da eksik veri varsa istatistikler istenir.
              .task(id: PlusFeature.insights.locked) {
                if PlusFeature.insights.required && !PlusFeature.insights.locked && insights.history == nil { await insights.fetchAll() }
              }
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
        pastDay = nil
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
        let idle = formType == nil && selectedDay == nil && pastDay == nil && !yearSummary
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
    .onChange(of: visibleLogs.count) { Task { await insights.fetchAll() } }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await load() } }
    }
    .sheet(isPresented: $calendarOpen) {
      TrackerCalendar { date in
        calendarOpen = false
        selectedDay = DaySelection(day: date)
      }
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

  private func select(_ day: Date) {
    let next = Calendar.current.isDateInToday(day) ? nil : day
    guard next != pastDay else { return }
    // Önceki günün kayıtları yeni günde bir an bile görünmesin.
    pastDone = []
    pastLogs = []
    pastDay = next
  }

  private func hero(_ logs: [TrackerLog], day: Date) -> some View {
    let types = Set(logs.compactMap(\.type)).count
    let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Localizer.shared.locale))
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
    guard AuthStore.shared.isAuthenticated else { return }
    if let id = AuthStore.shared.user?.id { await GuestJournal.shared.sync(id) }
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

  let changed: () -> Void
  init(storage: String, open: @escaping (ActivityType) -> Void, changed: @escaping () -> Void) {
    self.changed = changed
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
      if g.days == 30 && PlusFeature.insights.locked { PlusUnlockRow() }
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
          let month = days == 30
          Chip(title: period(days), selected: draft.days == days, plus: month && PlusFeature.insights.locked) {
            PlusFlow.shared.require(.insights, when: month) { draft.days = days }
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      HStack {
        NumberStepper(value: Binding(get: { amount }, set: { amount = String(ZakatCalc.latinDigits($0).filter(\.isNumber).prefix(4)) }), range: 1...9999)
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
    let stamp = max(Int(Date().timeIntervalSince1970 * 1000), (Int(LocalStore.string(storage + ".stamp") ?? "") ?? 0) + 1)
    LocalStore.set(String(stamp), for: storage + ".stamp")
    changed()
    editing = false
  }
}

private struct GoalBoard: View {
  struct Row: Decodable { let slot, stamp: Int; let value: String? }
  struct Response: Decodable { let data: [Row] }
  let storage: String
  let open: (ActivityType) -> Void
  @State private var revision = 0
  var keys: [String] { [storage, storage + ".2", storage + ".3"] }
  var body: some View {
    let values = keys.map { LocalStore.string($0) }
    VStack(spacing: 14) {
      ForEach(keys.indices, id: \.self) { i in
        if values[i] != nil || values.firstIndex(of: nil) == i {
          GoalCard(storage: keys[i], open: open) { revision += 1 }.id(keys[i] + (values[i] ?? ""))
        }
      }
    }.padding(.bottom, 14).task(id: revision) { await reconcile() }
  }

  private func reconcile() async {
    guard !DebugLaunch.isIsolated, let id = AuthStore.shared.user?.id, storage == "tracker.goal." + id,
      let response = try? await APIClient.shared.get("/tracker/goals", as: Response.self) else { return }
    var refresh = false
    for (slot, key) in keys.enumerated() {
      guard !Task.isCancelled, AuthStore.shared.user?.id == id else { return }
      let row = response.data.first { $0.slot == slot }
      let value = LocalStore.string(key)
      let stamp = Int(LocalStore.string(key + ".stamp") ?? "") ?? (value == nil ? 0 : 1)
      if stamp > (row?.stamp ?? 0) {
        _ = try? await APIClient.shared.send("PUT", "/tracker/goals", body: .object([
          "slot": .number(Double(slot)), "stamp": .number(Double(stamp)), "value": value.map(JSONValue.string) ?? .null
        ]))
      } else if let row, row.value == nil || WorshipGoal.decode(row.value) != nil {
        if row.value != value { LocalStore.set(row.value, for: key); refresh = true }
        LocalStore.set(String(row.stamp), for: key + ".stamp")
      }
    }
    if refresh { revision += 1 }
  }
}

private struct TrackerCalendar: View {
  let select: (Date) -> Void
  @Environment(\.tokens) private var colors
  @Environment(\.dismiss) private var dismiss
  @State private var date = Date()
  private let calendar = Calendar(identifier: .gregorian)
  private var first: Date { calendar.dateInterval(of: .month, for: date)?.start ?? date }
  private var previous: Date { calendar.date(byAdding: .month, value: -1, to: first) ?? first }
  private var next: Date { calendar.date(byAdding: .month, value: 1, to: first) ?? first }
  private func length(_ month: Date) -> Int { calendar.range(of: .day, in: .month, for: month)?.count ?? 28 }
  private func day(_ n: Int, _ month: Date) -> Date { calendar.date(byAdding: .day, value: n - 1, to: month) ?? month }
  private var span: Int {
    let last = min(InsightsStore.shared.history.flatMap { Heatmap.parse($0.to) } ?? Date(), Date())
    return min(length(previous), length(first), calendar.isDate(last, equalTo: first, toGranularity: .month) ? calendar.component(.day, from: last) : 31)
  }
  private func key(_ d: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }
  private func total(_ month: Date) -> String {
    if !AuthStore.shared.isAuthenticated {
      return String((1...span).reduce(0) { $0 + GuestJournal.shared.prayers(key(day($1,month))).today_prayers.count })
    }
    guard let history = InsightsStore.shared.history else { return "—" }
    let start = key(month), end = key(day(span, month))
    guard start >= history.from, end <= history.to else { return "—" }
    return String(history.days.filter { $0.date >= start && $0.date <= end }.reduce(0) { $0 + $1.count })
  }
  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Text(t("toolsHub.compare")).font(.headline)
        Spacer()
        CircleIconButton(icon: "close", accessibilityLabel: t("common.close")) { dismiss() }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            CircleIconButton(icon: dirIcon("chevron-back"), accessibilityLabel: t("common.back")) { date = previous }
            Text(first, format: .dateTime.month(.wide).year()).font(.headline)
            Spacer()
            if next <= Date() {
              CircleIconButton(icon: dirIcon("chevron-forward"), accessibilityLabel: next.formatted(.dateTime.month().year())) { date = next }
            }
          }
          Text(t("tracker.day.worship") + " · 1–\(span)").foregroundStyle(colors.textSecondary)
          if AuthStore.shared.isAuthenticated && PlusFeature.insights.locked { PlusUnlockRow() }
          else { ForEach([first, previous], id: \.self) { month in
            HStack {
              Text(month, format: .dateTime.month(.wide).year())
              Spacer()
              Text(total(month)).bold().monospacedDigit()
            }.foregroundStyle(colors.accent)
          } }
          grid
          LibraryAction(icon: "calendar-outline", label: key(date) + " · " + t("tracker.day.entries")) { select(date) }
          if let user = AuthStore.shared.user {
            DiaryEntry(storage: "tracker.diary." + user.id + "." + key(date)).id(key(date))
          }
        }
      }
    }.padding().foregroundStyle(colors.textPrimary).learnBackground()
  }
  private var grid: some View {
    let offset = (calendar.component(.weekday, from: first) + 5) % 7
    let names = Localizer.shared.list("common.weekdaysShort")
    let days = InsightsStore.shared.history?.days ?? []
    return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 6) {
      // Kimlikler ızgarada tekil olmalı: başlıklarla çakışan günler (1-6) hiç çizilmiyordu.
      ForEach(names.indices.map { -100 - $0 }, id: \.self) { i in
        Text(names[-100 - i]).font(.caption).foregroundStyle(colors.textSecondary)
      }
      ForEach((0..<offset).map { -200 - $0 }, id: \.self) { _ in Color.clear.frame(height: 1) }
      ForEach(1...length(first), id: \.self) { n in
        let d = day(n, first)
        let stamp = key(d)
        let count = AuthStore.shared.isAuthenticated ? days.first { $0.date == stamp }?.count : (d > Date() ? nil : GuestJournal.shared.prayers(stamp).today_prayers.count)
        Button { date = d } label: {
          VStack(spacing: 3) {
            Text(String(n)).font(.body)
            Text(count.map { "\($0)/5" } ?? "·").font(.caption2).foregroundStyle(colors.accent)
          }.frame(maxWidth: .infinity, minHeight: 50)
            .background(calendar.isDate(d, inSameDayAs: date) ? colors.accent.opacity(0.2) : colors.surface, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).disabled(d > Date())
      }
    }
  }
}

private struct DiaryEntry: View {
  let storage: String
  @Environment(\.tokens) private var colors
  @State private var note = ""
  @State private var message = ""
  @State private var unreadable = false
  private var url: URL {
    URL.applicationSupportDirectory.appending(path: "Diary").appending(path: storage.replacingOccurrences(of: "/", with: "_"))
  }
  var body: some View {
    Text(t("toolsHub.diary")).font(.headline)
    TextField(t("toolsHub.diary"), text: $note, axis: .vertical)
      .lineLimit(4...12).padding().background(colors.surface, in: RoundedRectangle(cornerRadius: 16))
      .disabled(unreadable).onChange(of: note) { _, _ in message = "" }
      .onAppear {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do { note = try String(contentsOf: url, encoding: .utf8) }
        catch { unreadable = true; message = t("common.error") }
      }
    Button(t("common.save")) {
      do {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var local = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try local.setResourceValues(values)
        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } else {
          try Data(note.utf8).write(to: url, options: [.atomic, .completeFileProtection])
        }
        message = t("common.success")
      } catch { message = t("common.error") }
    }.font(.headline).foregroundStyle(colors.accent).frame(minHeight: 46).disabled(unreadable)
    if !message.isEmpty { Text(message).foregroundStyle(colors.textSecondary) }
  }
}
