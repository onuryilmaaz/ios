import SwiftUI

/// Plus ekranlarının sabit renkleri (prototip).
enum PlusInk {
  static let ivory = Color(hex: 0xfffaeb)
  static let mist = Color(hex: 0xb9d3cc)
  static let gold = Color(hex: 0xf6cf82)
  static let night = Color(hex: 0x04211f)
  static let quiet = Color(hex: 0x93b2aa)
}

enum PlusLinks {
  static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
  static let privacy = URL(string: "https://salah-app.com/legal/#privacy")!
  static let manage = URL(string: "https://apps.apple.com/account/subscriptions")!
}

/// Bir vaktin sahnesi: gökyüzü sırası, anlattığı özellik ve metni.
struct PlusSceneItem: Equatable {
  let sky: Int
  /// Hiç sahne kalmadığında nil.
  let feature: PlusFeature?

  static let prayers = ["imsak", "ogle", "ikindi", "aksam", "yatsi"]

  var title: String { feature?.title ?? "Salah Plus" }
  var detail: String { feature?.detail ?? t("plus.memberInfo") }
  var vakit: String { prayerLabel(Self.prayers[sky]) }

  /// Ayara ve açık modüllere göre süzülmüş, vakit sırasındaki sahneler: kapalı bölüm paywall'da vaat edilmez.
  static func list(_ config: PlusSettings, on: (String) -> Bool = { _ in true }) -> [PlusSceneItem] {
    var items: [PlusSceneItem] = []
    if on("learn") {
      if config.academyPlus != false { items.append(.init(sky: 0, feature: .academy)) }
      else if config.learnPremium == true { items.append(.init(sky: 0, feature: .learn)) }
    }
    if config.assistantPlus != false && on("assistant") { items.append(.init(sky: 1, feature: .assistant)) }
    if config.insightsPlus != false && on("tracker") { items.append(.init(sky: 2, feature: .insights)) }
    if config.studio?.enabled != false && on("quran") { items.append(.init(sky: 3, feature: .studio)) }
    if config.program != false && on("quran") { items.append(.init(sky: 4, feature: .program)) }
    return items.isEmpty ? [.init(sky: 4, feature: nil)] : items
  }

  /// İstenen özelliğin sahnesi; yoksa ilki. Kilitli ders isteği akademi sahnesiyle açılır.
  static func start(_ items: [PlusSceneItem], _ feature: PlusFeature?) -> Int {
    guard let feature else { return 0 }
    if let i = items.firstIndex(where: { $0.feature == feature }) { return i }
    if feature == .learn || feature == .academy, let i = items.firstIndex(where: { $0.sky == 0 }) { return i }
    return 0
  }
}

struct PlusPaywall: View {
  let session: PlusPaywallSession
  @State private var store: PlusStoreModel
  @State private var index = 0
  @State private var clock = PlusSceneClock()
  @State private var started = false
  @State private var shown = false
  @State private var held: Date?
  @State private var copyTop: CGFloat = 300
  @State private var checked: Bool
  @State private var busy = false
  @State private var message = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scenePhase
  @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = 17

  init(session: PlusPaywallSession) {
    self.session = session
    _store = State(initialValue: PlusStoreModel(id: session.id, preview: session.preview != nil))
    _checked = State(initialValue: session.preview != nil)
  }

  private var config: PlusSettings { AppControlStore.shared.snapshot.plus ?? PlusSettings() }
  private var items: [PlusSceneItem] { PlusSceneItem.list(config, on: AppControlStore.shared.isOn) }
  private var item: PlusSceneItem { items[min(index, items.count - 1)] }
  private var won: Bool { clock.wonAt != nil }
  private var auto: Bool { !reduceMotion && !voiceOver && held == nil && scenePhase == .active && !won && items.count > 1 }
  private var zoom: CGFloat { typeSize.isAccessibilitySize ? min(1.8, scaled / 17) : 1 }
  private var waiting: Bool { !checked || !store.loaded }
  private var trial: Bool {
    let access = AppControlStore.shared.plusAccess
    if session.preview != nil { return config.trial }
    return checked && config.trial && access?.used != true && access?.active() != true && !session.upgrade
  }
  private var needsVerify: Bool { store.pending || (store.subscribed && !session.upgrade) }

  var body: some View {
    GeometryReader { geo in
      let top = geo.safeAreaInsets.top, bottom = geo.safeAreaInsets.bottom
      let height = geo.size.height + top + bottom
      let width = min(geo.size.width, 480) - 40
      let safe = typeSize.isAccessibilitySize || height < 520
      ZStack {
        PlusScene(clock: clock, copyTop: safe ? height * 0.35 : copyTop, calm: reduceMotion, paused: scenePhase != .active, fades: auto)
          .ignoresSafeArea()
        VStack(spacing: 0) {
          header
          if safe {
            ScrollView {
              VStack(spacing: 0) {
                Color.clear.frame(height: height * 0.3)
                details(height: height, width: width).padding(.top, 12).background(PlusInk.night.opacity(0.9))
              }
            }
            buy(height).padding(.top, 8)
          } else {
            Spacer(minLength: 0)
            copy(height)
              .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { copyTop = $0 }
            tabs(height)
            plans(height, width)
            buy(height).padding(.top, height * 0.014)
            below(width)
          }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 20)
        .padding(.top, max(0, height * 0.022 - top))
        .padding(.bottom, max(4, height * 0.016 - bottom))
        .frame(maxWidth: .infinity)
        .opacity(shown && !won ? 1 : 0)
        .animation(.easeInOut(duration: 0.5), value: won)
        .allowsHitTesting(!won)
        .accessibilityHidden(won)
        done(height)
      }
    }
    .foregroundStyle(PlusInk.ivory)
    .background(PlusInk.night.ignoresSafeArea())
    .contentShape(Rectangle())
    .simultaneousGesture(swipe)
    .statusBar(.light, priority: 2)
    .accessibilityAction(.escape) { PlusFlow.shared.paywallClose() }
    .onAppear(perform: start)
    .task { await open() }
    .task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
        if auto && Date().timeIntervalSince(clock.since) > PlusSceneClock.hold { show((index + 1) % items.count) }
      }
    }
    // Başka yoldan (ör. başka cihazdaki alım) etkinleşen üyeye paywall kalmaz.
    .onChange(of: LearnPremiumState.isPremium) { _, active in
      if active && !session.upgrade && !busy && !won && session.preview == nil { PlusFlow.shared.paywallDone() }
    }
  }

  // MARK: Akış

  private func start() {
    guard !started else { return }
    started = true
    index = PlusSceneItem.start(items, session.feature)
    let now = Date()
    clock = PlusSceneClock(from: 4, cur: items[index].sky, since: now.addingTimeInterval(1.1), open0: now)
    if session.preview == "plus-won" { clock.wonAt = now }
    if reduceMotion { shown = true }
    else { withAnimation(.linear(duration: 0.72).delay(1.43)) { shown = true } }
  }

  /// Erişim bu açılışta doğrulanmadıysa açılış animasyonu sırasında sorulur.
  private func open() async {
    guard session.preview == nil else { return }
    if AppControlStore.shared.verifiedAccess != session.id {
      let access = try? await AppControlStore.shared.fetchPlusAccess()
      if access?.active() == true && !session.upgrade { return PlusFlow.shared.paywallDone() }
    }
    guard !Task.isCancelled else { return }
    checked = true
    await store.load(paid: false)
    if store.subscribed && !session.upgrade, let access = try? await AppControlStore.shared.fetchPlusAccess(), access.active() {
      PlusFlow.shared.paywallDone()
    }
  }

  private func show(_ next: Int) {
    guard items.indices.contains(next) else { return }
    index = next
    clock.from = clock.cur
    clock.cur = items[next].sky
    clock.since = Date()
  }

  private func step(_ by: Int) {
    Haptics.selection()
    show((index + by + items.count) % items.count)
  }

  private var swipe: some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .global)
      .onChanged { _ in if held == nil { held = Date() } }
      .onEnded { value in
        if let held { clock.since = clock.since.addingTimeInterval(Date().timeIntervalSince(held)) }
        held = nil
        let dx = value.translation.width
        guard !won, items.count > 1, abs(dx) > 36, abs(dx) > abs(value.translation.height) else { return }
        let forward = Localizer.shared.language.isRTL ? dx > 0 : dx < 0
        step(forward ? 1 : -1)
      }
  }

  private func celebrate() {
    #if DEBUG
    if session.preview != nil { AppControlStore.shared.previewPlus(PlusAccess.sample(trial: false)) }
    #endif
    Haptics.notify(.success)
    clock.wonAt = Date()
  }

  /// Satın alma, geri yükleme ya da doğrulama.
  private func transact(_ work: @escaping () async -> Bool) {
    guard !busy else { return }
    busy = true
    message = ""
    Task {
      defer { busy = false }
      guard await work() else { return }
      // Sunucu üyeliği doğruladı; erişim okuması ağ yüzünden düşerse kısa aralıkla yinelenir.
      for attempt in 0..<3 {
        if (try? await AppControlStore.shared.fetchPlusAccess()) != nil { break }
        try? await Task.sleep(for: .seconds(attempt + 1))
      }
      guard AuthStore.shared.user?.id == session.id else { return }
      celebrate()
    }
  }

  private func startTrial() {
    guard session.preview == nil else { return celebrate() }
    guard !busy else { return }
    Haptics.impact(.medium)
    busy = true
    message = ""
    Task {
      defer { busy = false }
      do {
        let access = try await AppControlStore.shared.fetchPlusAccess(start: true)
        if access.active() { celebrate() } else { message = t(access.used ? "plus.trialUsed" : "plus.trialOff") }
      } catch { message = t("plus.accessFailed") }
    }
  }

  private func primary() {
    if needsVerify { return transact { await store.verify() } }
    if let plan = store.selected {
      guard session.preview == nil else { return celebrate() }
      Haptics.impact(.medium)
      return transact { await store.purchase(plan) }
    }
    if trial { return startTrial() }
    Task { await store.load(paid: false) }
  }

  private var primaryTitle: String {
    if needsVerify { return t("plusStore.verify") }
    if let plan = store.selected { return t(plan.yearly ? "plusStore.buyYearly" : "plusStore.buyMonthly") }
    if trial { return t("plusStore.trialFirst", ["count": config.trialDays ?? 7]) }
    return t("plusStore.retry")
  }

  // MARK: Parçalar

  private var header: some View {
    HStack {
      Button {
        guard session.preview == nil else { return }
        if store.key == nil { Task { await store.load(paid: false) } }
        else { transact { await store.restore() } }
      } label: {
        Text(t("plusStore.restoreShort")).font(.system(size: 14, weight: .semibold))
          .shadow(color: .black.opacity(0.4), radius: 3, y: 1).frame(minHeight: 44).contentShape(.rect)
      }
      .disabled(busy || store.working || waiting)
      Spacer()
      Button {
        Haptics.impact(.light)
        PlusFlow.shared.paywallClose()
      } label: {
        Ionicon("close", size: 22, color: PlusInk.ivory).frame(width: 44, height: 44)
          .background(PlusInk.night.opacity(0.5), in: .circle).contentShape(.circle)
      }
      .accessibilityLabel(t("common.close"))
    }
    .buttonStyle(.plain)
  }

  private func copyText(_ scene: PlusSceneItem, _ H: CGFloat) -> some View {
    VStack(spacing: H * 0.009) {
      Text(scene.title)
        .font(.system(size: min(38, max(26, H * 0.043)) * zoom, weight: .bold, design: .serif))
        .lineLimit(zoom > 1 ? nil : 2).minimumScaleFactor(0.7)
        .accessibilityAddTraits(.isHeader)
      Text(scene.detail)
        .font(.system(size: min(16.5, max(14, H * 0.0195)) * zoom))
        .foregroundStyle(PlusInk.mist)
        .lineLimit(zoom > 1 ? nil : 3).minimumScaleFactor(0.8)
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
  }

  /// Yükseklik en uzun sahneye göre sabit: sahne değişirken düzen zıplamaz.
  private func copy(_ H: CGFloat) -> some View {
    ZStack {
      ForEach(items, id: \.sky) { copyText($0, H).hidden() }
      copyText(item, H).id(item.sky)
        .transition(reduceMotion ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 16)), removal: .identity))
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: item.sky)
    .frame(maxWidth: .infinity, minHeight: max(88, H * 0.146))
  }

  @ViewBuilder private func tabs(_ H: CGFloat) -> some View {
    if items.count > 1 {
      TimelineView(.animation(minimumInterval: nil, paused: !auto)) { timeline in
        let elapsed = (held ?? timeline.date).timeIntervalSince(clock.since)
        let fraction = reduceMotion || voiceOver ? 1 : min(1, max(0, elapsed / PlusSceneClock.hold))
        HStack(spacing: 6) {
          ForEach(Array(items.enumerated()), id: \.element.sky) { i, scene in
            Button {
              Haptics.selection()
              show(i)
            } label: {
              VStack(spacing: 6) {
                Capsule().fill(.white.opacity(0.15)).frame(height: 3)
                  .overlay(alignment: .leading) {
                    GeometryReader { bar in
                      Capsule().fill(PlusInk.gold).frame(width: bar.size.width * (i == index ? fraction : 0))
                    }
                  }
                Text(scene.vakit).font(.system(size: 13, weight: i == index ? .semibold : .regular))
                  .foregroundStyle(i == index ? PlusInk.gold : Color(hex: 0x8fb0a8))
                  .lineLimit(1).minimumScaleFactor(0.6)
              }
              .frame(maxWidth: .infinity, minHeight: 40).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(scene.vakit + ", " + scene.title)
            .accessibilityAddTraits(i == index ? .isSelected : [])
          }
        }
      }
      .padding(.top, H * 0.014).padding(.bottom, H * 0.012)
    } else {
      Color.clear.frame(height: H * 0.026)
    }
  }

  private func planCard(_ plan: PlusOfferPlan, _ H: CGFloat) -> some View {
    let selected = store.selected?.yearly == plan.yearly
    let note = plan.yearly ? plan.perMonth.map { t("plusStore.perMonth", ["price": $0]) } : t("plusStore.monthlyNote")
    return Button {
      Haptics.selection()
      store.yearly = plan.yearly
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        Text(t(plan.yearly ? "plusStore.planYearly" : "plusStore.planMonthly")).font(.system(size: 15 * zoom, weight: .bold))
          .lineLimit(1).minimumScaleFactor(0.7)
        Text(plan.price).font(.system(size: min(23, max(19, H * 0.027)) * zoom, weight: .bold)).monospacedDigit()
          .lineLimit(1).minimumScaleFactor(0.5)
        Text(note ?? " ").font(.system(size: 13 * zoom)).foregroundStyle(PlusInk.mist)
          .lineLimit(2).minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      .padding(.horizontal, 14).padding(.vertical, H * 0.0145)
      .background(Color(hex: selected ? 0x13524a : 0x0b3733), in: .rect(cornerRadius: 20))
      .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(selected ? PlusInk.gold : .white.opacity(0.12), lineWidth: 1.5))
    }
    .buttonStyle(PlusPress())
    .disabled(busy || store.working)
    .overlay(alignment: .topTrailing) {
      if plan.yearly, let percent = PlusOfferPlan.saving(store.plans) {
        Text(t("plusStore.save", ["percent": percent])).font(.system(size: 13, weight: .bold)).foregroundStyle(PlusInk.night)
          .lineLimit(1).padding(.horizontal, 9).frame(height: 22).background(PlusInk.gold, in: .capsule)
          .padding(.trailing, 12).offset(y: -11)
      }
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private func plans(_ H: CGFloat, _ width: CGFloat) -> some View {
    let height = min(100, max(94, H * 0.11)) * zoom
    if waiting {
      // Aynı boyda iskelet: planlar gelince düzen zıplamaz.
      HStack(spacing: 10) {
        ForEach(0..<2, id: \.self) { i in
          RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x0b3733))
            .frame(width: (width - 10) * (i == 0 ? 1.12 : 1) / 2.12, height: height)
        }
      }.accessibilityHidden(true)
    } else if store.plans.count > 1 {
      HStack(spacing: 10) {
        ForEach(store.plans, id: \.yearly) { plan in
          planCard(plan, H).frame(width: (width - 10) * (plan.yearly ? 1.12 : 1) / 2.12)
        }
      }.frame(height: height)
    } else if let plan = store.plans.first {
      planCard(plan, H).frame(height: height)
    } else {
      // Plan gelmediyse boşluk kalmaz; işlem ve kutlama sırasında düzen korunur.
      Color.clear.frame(height: busy || won ? height : 0)
    }
  }

  private func buy(_ H: CGFloat) -> some View {
    Button(action: primary) {
      ZStack {
        if busy || store.working || waiting { ProgressView().tint(PlusInk.night) }
        else {
          Text(primaryTitle).font(.system(size: 17 * zoom, weight: .bold)).lineLimit(zoom > 1 ? 2 : 1).minimumScaleFactor(0.6)
        }
      }
      .foregroundStyle(PlusInk.night)
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, minHeight: min(58, max(50, H * 0.066)))
      .background(PlusInk.gold)
      .overlay { if !reduceMotion && scenePhase == .active { PlusSheen() } }
      .clipShape(.capsule)
    }
    .buttonStyle(PlusPress())
    .disabled(busy || store.working || waiting)
  }

  private func below(_ width: CGFloat) -> some View {
    let notice = !message.isEmpty ? message : store.notice
    let plan = store.selected
    let terms = plan.map { t($0.yearly ? "plusStore.termsYearly" : "plusStore.termsMonthly", ["price": $0.price]) } ?? ""
    return VStack(spacing: 0) {
      // Deneme satırı yalnız planlar varken; plan yoksa ana düğme deneme olur.
      if waiting || (trial && !needsVerify && plan != nil) {
        Button(action: startTrial) {
          (Text(t("plusStore.trialFirst", ["count": config.trialDays ?? 7])).fontWeight(.semibold)
            + Text(verbatim: " · " + t("plusStore.noCardShort")).foregroundStyle(PlusInk.mist))
            .font(.system(size: min(15.5, max(13, width * 0.04)) * zoom))
            .lineLimit(zoom > 1 ? nil : 1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(waiting ? 0 : 1)
        .disabled(busy || store.working || waiting)
      } else {
        Color.clear.frame(height: 10)
      }
      if session.savedPlan != nil {
        Button { PlusFlow.shared.paywallSavedPlan() } label: {
          Text(t("plus.savedPlan")).font(.system(size: 13 * zoom, weight: .semibold)).underline()
            .frame(minHeight: 30).contentShape(.rect)
        }.buttonStyle(.plain)
      }
      VStack(spacing: 2) {
        Text(notice.isEmpty ? terms : notice)
          .foregroundStyle(notice.isEmpty ? PlusInk.quiet : PlusInk.ivory)
          .lineLimit(zoom > 1 ? 8 : 2, reservesSpace: zoom == 1).minimumScaleFactor(0.75)
          .multilineTextAlignment(.center)
        HStack(spacing: 14) {
          Link(destination: PlusLinks.terms) { Text(t("plusStore.terms")).underline().padding(4) }
          Link(destination: PlusLinks.privacy) { Text(t("plusStore.privacy")).underline().padding(4) }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
      }
      .font(.system(size: 12 * zoom))
      .foregroundStyle(PlusInk.quiet)
      .tint(PlusInk.quiet)
    }
  }

  /// Güvenli kaydırma kipi: büyük erişilebilirlik yazısı ya da kısa pencere. Ana düğme altta sabit kalır.
  private func details(height: CGFloat, width: CGFloat) -> some View {
    VStack(spacing: 12) {
      copy(height)
      tabs(height)
      if waiting { plans(height, width) }
      else { ForEach(store.plans, id: \.yearly) { planCard($0, height).fixedSize(horizontal: false, vertical: true) } }
      below(width)
    }
  }

  private func done(_ H: CGFloat) -> some View {
    VStack(spacing: 0) {
      Spacer(minLength: 0)
      Text(t("plusStore.welcome")).font(.system(size: min(42, max(32, H * 0.05)), weight: .bold, design: .serif))
        .accessibilityAddTraits(.isHeader).padding(.bottom, 10)
      Text(t("plusStore.welcomeBody")).font(.system(size: 16)).foregroundStyle(PlusInk.mist).padding(.bottom, 26)
      Button {
        Haptics.impact(.light)
        PlusFlow.shared.paywallDone()
      } label: {
        Text(t("plusStore.start")).font(.system(size: 17, weight: .bold)).foregroundStyle(PlusInk.night)
          .frame(maxWidth: .infinity, minHeight: 54).background(PlusInk.gold, in: .capsule)
      }
      .buttonStyle(PlusPress())
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: 440)
    .padding(.horizontal, 28).padding(.bottom, H * 0.05)
    .frame(maxWidth: .infinity)
    .opacity(won ? 1 : 0)
    .animation(.easeIn(duration: 0.8).delay(reduceMotion ? 0 : 0.7), value: won)
    .allowsHitTesting(won)
    .accessibilityHidden(!won)
  }
}

struct PlusPress: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.2), value: configuration.isPressed)
  }
}

/// Ana düğmenin üstünden geçen ışık (4,5 sn).
private struct PlusSheen: View {
  @State private var start = Date()
  var body: some View {
    TimelineView(.animation) { timeline in
      let t = timeline.date.timeIntervalSince(start) - 2
      let phase = t < 0 ? 0 : t.truncatingRemainder(dividingBy: 4.5) / 4.5
      GeometryReader { geo in
        LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .white.opacity(0.6), location: 0.5), .init(color: .clear, location: 0.6)],
          startPoint: .leading, endPoint: .trailing)
          .offset(x: geo.size.width * (min(1, phase / 0.35) * 2 - 1))
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
