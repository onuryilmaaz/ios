import SwiftUI

/// Üyelik ekranı: etkin ücretli üye ve denemedekiler için. Android `PlusMembership`.
struct PlusMembership: View {
  let id: String
  /// Debug önizlemesinin örnek erişimi.
  var preview: PlusAccess?
  /// Kapatır; verilen iş kapandıktan sonra çalışır.
  let close: (_ then: (() -> Void)?) -> Void
  @State private var store: PlusStoreModel
  @State private var clock = PlusSceneClock(since: Date(), open0: nil)
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  init(id: String, preview: PlusAccess? = nil, close: @escaping (_ then: (() -> Void)?) -> Void) {
    self.id = id
    self.preview = preview
    self.close = close
    _store = State(initialValue: PlusStoreModel(id: id))
  }

  private var access: PlusAccess? { preview ?? AppControlStore.shared.plusAccess }

  /// Şu anki vaktin gökyüzü (0 imsak … 4 yatsı); vakit bilinmiyorsa saate göre.
  private static func currentSky(now: Date = Date()) -> Int {
    let times = PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId)
      .first { $0.localDay.map(PrayerZone.calendar.isDateInToday) == true }?.times
    guard let times else {
      let hour = Calendar.current.component(.hour, from: now)
      return hour < 5 ? 4 : hour < 12 ? 0 : hour < 16 ? 1 : hour < 19 ? 2 : hour < 21 ? 3 : 4
    }
    let starts = [times.imsak, times.ogle, times.ikindi, times.aksam, times.yatsi]
    return starts.lastIndex { timeOn($0, now) <= now } ?? 4
  }

  /// Açık olan Plus özellikleri.
  private var included: [PlusFeature] {
    let config = AppControlStore.shared.snapshot.plus ?? PlusSettings()
    let app = AppControlStore.shared
    var list: [PlusFeature] = []
    if app.isOn("learn") {
      if config.academyPlus != false { list.append(.academy) }
      else if config.learnPremium == true { list.append(.learn) }
    }
    if config.assistantPlus != false && app.isOn("assistant") { list.append(.assistant) }
    if config.insightsPlus != false && app.isOn("tracker") { list.append(.insights) }
    if config.studio?.enabled != false && app.isOn("quran") { list.append(.studio) }
    if config.program != false && app.isOn("quran") { list.append(.program) }
    return list
  }

  private func icon(_ feature: PlusFeature) -> String {
    switch feature {
    case .academy, .learn: "school-outline"
    case .assistant: "sparkles"
    case .insights: "stats-chart-outline"
    case .studio: "color-palette-outline"
    case .program: "calendar-outline"
    }
  }

  private func open(_ feature: PlusFeature) {
    Haptics.impact(.light)
    close {
      let post = { (tab: RootView.Tab) in NotificationCenter.default.post(name: Notification.Name("salah.find.tab"), object: tab) }
      switch feature {
      case .academy, .learn: post(.learn)
      case .assistant: post(.assistant)
      case .insights: AppLinks.shared.request = URL(string: "salah://istatistik")
      case .studio: PlusFlow.shared.openStudio()
      case .program: PlusFlow.shared.openProgram()
      }
    }
  }

  var body: some View {
    GeometryReader { geo in
      let top = geo.safeAreaInsets.top
      let scene = max(200, (geo.size.height + top) * 0.34)
      VStack(spacing: 0) {
        PlusScene(clock: clock, copyTop: scene * 0.8, calm: reduceMotion, paused: scenePhase != .active, fades: false, member: true)
          .frame(height: scene)
          .clipped()
          .overlay(alignment: .topTrailing) {
            Button {
              Haptics.impact(.light)
              close(nil)
            } label: {
              Ionicon("close", size: 22, color: PlusInk.ivory).frame(width: 44, height: 44)
                .background(PlusInk.night.opacity(0.5), in: .circle).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t("common.close"))
            .padding(.top, top + 4).padding(.trailing, 20)
          }
        ScrollView {
          content.frame(maxWidth: 480).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
      }
      .ignoresSafeArea(edges: .top)
    }
    .foregroundStyle(PlusInk.ivory)
    .background(PlusInk.night.ignoresSafeArea())
    .statusBar(.light, priority: 1)
    .accessibilityAction(.escape) { close(nil) }
    .onAppear {
      let sky = Self.currentSky()
      clock = PlusSceneClock(from: sky, cur: sky, since: Date())
    }
    .task {
      guard preview == nil else { return }
      _ = try? await AppControlStore.shared.fetchPlusAccess()
      await store.load(paid: true)
    }
  }

  @ViewBuilder private var content: some View {
    let active = access?.active() == true
    let trial = active && access?.paid != true
    VStack(spacing: 14) {
      VStack(spacing: 6) {
        if let access, active {
          Text(trial ? t("plus.trialLeft", ["count": Int(ceil(access.until.timeIntervalSinceNow / 86_400))]) : t("plus.active"))
            .font(.system(size: 26, weight: .bold, design: .serif))
            .accessibilityAddTraits(.isHeader)
          if !trial && !access.unknownEnd {
            Text(t("plusStore.validUntil", ["date": Self.date(access.until)])).font(.system(size: 14)).foregroundStyle(PlusInk.mist)
          }
        } else {
          Text("Salah Plus").font(.system(size: 26, weight: .bold, design: .serif))
          Text(t("plus.needsPlus")).font(.system(size: 14)).foregroundStyle(PlusInk.mist)
        }
      }
      .multilineTextAlignment(.center)

      if trial || !active {
        Button {
          Haptics.impact(.medium)
          PlusFlow.shared.upgrade(nil)
        } label: {
          Text(t("plusStore.goPlus")).font(.system(size: 17, weight: .bold)).foregroundStyle(PlusInk.night)
            .frame(maxWidth: .infinity, minHeight: 54).background(PlusInk.gold, in: .capsule)
        }
        .buttonStyle(PlusPress())
      }

      if !included.isEmpty {
        Text(t("plusStore.included")).font(.system(size: 13, weight: .semibold)).foregroundStyle(PlusInk.quiet)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        VStack(spacing: 0) {
          ForEach(included, id: \.self) { feature in
            if feature != included.first { Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.leading, 54) }
            Button { open(feature) } label: {
              HStack(spacing: 12) {
                Ionicon(icon(feature), size: 22, color: PlusInk.gold).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                  Text(feature.title).font(.system(size: 15, weight: .semibold))
                  Text(feature.detail.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 13))
                    .foregroundStyle(PlusInk.mist).lineLimit(2).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Ionicon(dirIcon("chevron-forward"), size: 17, color: PlusInk.quiet)
              }
              .padding(.horizontal, 14).padding(.vertical, 12).contentShape(.rect)
            }
            .buttonStyle(PressableStyle())
          }
        }
        .background(Color(hex: 0x0b3733), in: .rect(cornerRadius: 22))
      }

      VStack(spacing: 2) {
        if store.working { ProgressView().tint(PlusInk.gold) }
        if !store.notice.isEmpty { Text(store.notice).font(.system(size: 14)).multilineTextAlignment(.center) }
        if store.key != nil {
          link("plusStore.manage") { openURL(PlusLinks.manage) }
        }
        link("plusStore.restore") {
          guard preview == nil else { return }
          Task {
            if store.key == nil { await store.load(paid: true) }
            if await store.restore() { _ = try? await AppControlStore.shared.fetchPlusAccess() }
          }
        }
        .disabled(store.working)
        link("plusStore.terms") { openURL(PlusLinks.terms) }
        link("plusStore.privacy") { openURL(PlusLinks.privacy) }
      }
      .padding(.top, 4)
    }
    .padding(.top, 8)
  }

  private func link(_ key: String, _ action: @escaping () -> Void) -> some View {
    Button {
      Haptics.impact(.light)
      action()
    } label: {
      Text(t(key)).font(.system(size: 14, weight: .medium)).foregroundStyle(PlusInk.mist)
        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
  }

  static func date(_ value: Date) -> String {
    value.formatted(.dateTime.day().month(.wide).year().locale(Localizer.shared.locale))
  }
}

/// Profildeki üyelik kartı (iki uygulamada aynı).
struct PlusProfileCard: View {
  var body: some View {
    if PlusFeature.visibleNow {
      let access = AppControlStore.shared.plusAccess
      let active = access?.active() == true
      let subtitle: String = if let access, active {
        access.paid
          ? [t("plus.active"), access.unknownEnd ? nil : PlusMembership.date(access.until)].compactMap { $0 }.joined(separator: " · ")
          : t("plus.trialLeft", ["count": Int(ceil(access.until.timeIntervalSinceNow / 86_400))]) + " · " + PlusMembership.date(access.until)
      } else {
        t("plusStore.allFeatures")
      }
      Button {
        Haptics.impact(.light)
        PlusFlow.shared.openMembership()
      } label: {
        HStack(spacing: 12) {
          ZStack {
            LearnStar().fill(PlusInk.gold)
            LearnStar().stroke(PlusInk.night, lineWidth: 1).padding(7)
          }.frame(width: 40, height: 40)
          VStack(alignment: .leading, spacing: 2) {
            Text("Salah Plus").font(.system(size: 17, weight: .bold, design: .serif)).foregroundStyle(PlusInk.ivory)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(PlusInk.mist).fixedSize(horizontal: false, vertical: true)
          }
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
          if active {
            Ionicon(dirIcon("chevron-forward"), size: 17, color: PlusInk.gold)
          } else {
            Text(t("plusStore.goPlus")).font(.system(size: 13, weight: .bold)).foregroundStyle(PlusInk.night)
              .lineLimit(1).padding(.horizontal, 12).padding(.vertical, 7).background(PlusInk.gold, in: .capsule)
          }
        }
        .padding(16)
        .background(Color(hex: 0x0a3b34), in: .rect(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(PlusInk.gold.opacity(0.45), lineWidth: 1))
      }
      .buttonStyle(PressableStyle())
      .padding(.horizontal, 14).padding(.bottom, 14)
    }
  }
}
