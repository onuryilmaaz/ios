import SwiftUI
import UIKit

/// Uygulama turu: ekranın gerçek öğelerini sırayla gösteren ipucu balonları.
///
/// Bir ekrana tur eklemek: öğeleri `.tourAnchor("quran.search")` ile işaretle, `Tour` tanımla (metinler
/// `tour.<adım anahtarı>.title|body`), ekran açılınca `TourStore.shared.startIfNeeded(...)`. Kaydırılan
/// içerikteki adımlar (`scroll`) `.tourScroll(proxy)` ile ekrana getirilir. Görünmeyen (gizli kart, ekran
/// dışında) öğelerin adımı atlanır. Tur bitince ya da geçilince bir daha kendiliğinden açılmaz; Ayarlar'dan
/// tekrar izlenebilir. Giriş isteyen sekmelerin turları ilk girişte açılır. Android `ui/Tour.kt` aynı yapı.
struct Tour: Sendable {
  struct Step: Sendable {
    /// `.tourAnchor` kimliği; `tabBar` sekme çubuğu.
    let anchor: String
    /// Balondaki Ionicons simgesi.
    let icon: String
    /// Kaydırılan içerikte: ekran dışında olsa da adım gösterilir, ekran ona kaydırılır.
    var scroll = false
    /// Metin anahtarı `tour.<text>.title|body`; verilmezse öğe kimliği.
    var key: String?

    var text: String { key ?? anchor }
  }

  let id: String
  let steps: [Step]
  /// Bitince birlikte görüldü sayılan turlar (girişliyken ana sayfa turu hesap adımlarını da içerir).
  var covers: [String] = []
  /// Tam ekran bir pencerenin (Mushaf) içinde gösterilir: katmanı o ekran kendisi çizer.
  var inline = false

  /// Ana sayfa; girişliyse seri ve kısayol adımları da eklenir. Yeni kartlar (zikirmatik, kaza, düzen) da içindedir;
  /// eski turu görmüş kullanıcıya bunlar `homeNew` olarak ayrıca gösterilir.
  static func home(signedIn: Bool) -> Tour {
    // Sıra ekrandaki sıraya göre; kaydırılan adımlar başlarken öğenin konumuna göre de dizilir (kullanıcı düzenini değiştirmiş olabilir).
    let head: [Step] = [
      .init(anchor: "home.hero", icon: "time-outline"),
      .init(anchor: "home.location", icon: "location"),
      .init(anchor: "home.alarms", icon: "alarm-outline"),
      .init(anchor: "home.times", icon: "timer-outline"),
      .init(anchor: "home.tracker", icon: "checkmark-done-outline", scroll: true),
      prayerLockStep,
    ]
    let middle: [Step] = [dhikrStep, discoverStep, inspirationStep, dayRingStep, kazaStep, layoutStep]
    let tail: [Step] = [
      .init(anchor: "home.qibla", icon: "compass-outline"),
      orgLogoStep,
      .init(anchor: "home.profile", icon: "person-circle-outline"),
      .init(anchor: tabBarAnchor, icon: "apps-outline", key: "home.tabs"),
    ]
    return signedIn
      ? Tour(id: "home", steps: head + homeAccount.steps + middle + tail, covers: [homeAccount.id, homeNew.id, homeNew2.id, homePrayerLock.id])
      : Tour(id: "home", steps: head + middle + tail, covers: [homeNew.id, homeNew2.id, homePrayerLock.id])
  }

  private static let discoverStep = Step(anchor: "home.discover", icon: "compass-outline", scroll: true)
  private static let inspirationStep = Step(anchor: "home.inspiration", icon: "bulb-outline", scroll: true)
  private static let dayRingStep = Step(anchor: "home.dayRing", icon: "sync-circle-outline", scroll: true)
  private static let orgLogoStep = Step(anchor: "home.orgLogo", icon: "business-outline")

  private static let dhikrStep = Step(anchor: "home.dhikr", icon: "finger-print-outline", scroll: true)
  private static let prayerLockStep = Step(anchor: "home.prayerLock", icon: "lock-closed-outline", scroll: true)
  private static let kazaStep = Step(anchor: "home.kaza", icon: "hourglass-outline", scroll: true)
  private static let circlesStep = Step(anchor: "home.circles", icon: "people-outline", scroll: true)
  private static let layoutStep = Step(anchor: "home.layout", icon: "options-outline", scroll: true)

  /// Misafirken ana sayfa turunu görüp sonradan giriş yapana: yalnız girişle gelen kartlar.
  static let homeAccount = Tour(id: "homeAccount", steps: [
    .init(anchor: "home.streak", icon: "flame-outline", scroll: true),
    circlesStep,
    .init(anchor: "home.quickActions", icon: "grid-outline", scroll: true),
  ])

  /// Ana sayfa turunu önceki sürümde görmüş kullanıcıya yeni kartlar.
  static let homeNew = Tour(id: "homeNew", steps: [dhikrStep, kazaStep, circlesStep, layoutStep])

  /// Ana sayfa turunu önceki sürümlerde görmüş kullanıcıya: Keşfet, günün ilhamı, gün çemberi, dernek logosu.
  static let homeNew2 = Tour(id: "homeNew2", steps: [discoverStep, inspirationStep, dayRingStep, orgLogoStep])

  /// Önceki ana sayfa turlarını görmüş kullanıcıya: vakit kilidi kartı (yalnız iOS).
  static let homePrayerLock = Tour(id: "homePrayerLock", steps: [prayerLockStep])

  /// Vakit kilidi ilk açıldığında: ne yapar, nasıl açılır, gizlilik.
  static let prayerLock = Tour(id: "prayerLock", steps: [
    .init(anchor: "prayerLock.intro", icon: "lock-closed-outline"),
    .init(anchor: "prayerLock.enable", icon: "toggle-outline"),
    .init(anchor: "prayerLock.info", icon: "shield-checkmark-outline", scroll: true),
  ])

  /// Vakit kilidi açılınca: uygulama seçimi, kip, süre, vakitler.
  static let prayerLockSetup = Tour(id: "prayerLockSetup", steps: [
    .init(anchor: "prayerLock.apps", icon: "apps-outline"),
    .init(anchor: "prayerLock.mode", icon: "time-outline", scroll: true),
    .init(anchor: "prayerLock.duration", icon: "hourglass-outline", scroll: true),
    .init(anchor: "prayerLock.prayers", icon: "checkmark-done-outline", scroll: true),
  ])

  static let quran = Tour(id: "quran", steps: [
    .init(anchor: "quran.search", icon: "search-outline"),
    .init(anchor: "quran.mushaf", icon: "book-outline"),
    .init(anchor: "quran.continue", icon: "bookmark-outline"),
    .init(anchor: "quran.list", icon: "list-outline"),
    hifzStep,
  ], covers: ["quranNew"])

  private static let hifzStep = Step(anchor: "quran.hifz", icon: "school-outline", scroll: true)

  /// Kur'an turunu önceki sürümde görmüş kullanıcıya: ezber (indirmeler okuma ayarlarına taşındı).
  static let quranNew = Tour(id: "quranNew", steps: [hifzStep])

  static let tracker = Tour(id: "tracker", steps: [
    .init(anchor: "tracker.hero", icon: "today-outline"),
    .init(anchor: "tracker.activities", icon: "add-circle-outline", scroll: true),
    yearStep,
    .init(anchor: "tracker.insights", icon: "stats-chart-outline", scroll: true),
    heatmapStep, hatimStep,
  ], covers: ["trackerNew", "trackerNew2"])

  private static let heatmapStep = Step(anchor: "tracker.heatmap", icon: "grid-outline", scroll: true)
  private static let hatimStep = Step(anchor: "tracker.hatim", icon: "book-outline", scroll: true)

  private static let yearStep = Step(anchor: "tracker.year", icon: "calendar-outline", scroll: true)

  /// İbadet turunu önceki sürümde görmüş kullanıcıya: yıl özeti.
  static let trackerNew = Tour(id: "trackerNew", steps: [yearStep])

  /// İbadet turunu önceki sürümlerde görmüş kullanıcıya: ibadet haritası ve hatim ilerlemesi.
  static let trackerNew2 = Tour(id: "trackerNew2", steps: [heatmapStep, hatimStep])

  static let assistant = Tour(id: "assistant", steps: [
    .init(anchor: "assistant.intro", icon: "sparkles-outline"),
    .init(anchor: "assistant.suggestions", icon: "chatbubbles-outline"),
    .init(anchor: "assistant.composer", icon: "create-outline"),
  ])

  /// Mushaf ilk açıldığında: sayfa hareketleri, kelime anlamı, dinleme, görünüm ve sure seçimi.
  static let mushaf = Tour(id: "mushaf", steps: [
    .init(anchor: "mushaf.page", icon: "swap-horizontal-outline"),
    mushafWordStep, mushafListenStep, mushafThemeStep,
    .init(anchor: "mushaf.surahs", icon: "list-outline"),
  ], covers: ["mushafNew"], inline: true)

  private static let mushafWordStep = Step(anchor: "mushaf.page", icon: "text-outline", key: "mushaf.word")
  private static let mushafListenStep = Step(anchor: "mushaf.listen", icon: "headset-outline")
  private static let mushafThemeStep = Step(anchor: "mushaf.theme", icon: "contrast-outline")

  /// Mushaf turunu önceki sürümde görmüş kullanıcıya: kelime anlamı, dinleme, görünüm.
  static let mushafNew = Tour(id: "mushafNew", steps: [mushafWordStep, mushafListenStep, mushafThemeStep], inline: true)

  /// Zikirmatik ilk açıldığında.
  static let dhikr = Tour(id: "dhikr", steps: [
    .init(anchor: "dhikr.mode", icon: "repeat-outline"),
    .init(anchor: "dhikr.counter", icon: "finger-print-outline"),
    .init(anchor: "dhikr.controls", icon: "refresh-outline", scroll: true),
  ])

  /// Kaza borcu ilk açıldığında.
  static let kaza = Tour(id: "kaza", steps: [
    .init(anchor: "kaza.counters", icon: "hourglass-outline"),
    .init(anchor: "kaza.calculate", icon: "calculator-outline", scroll: true),
  ])

  /// Ezber ilk açıldığında.
  static let hifz = Tour(id: "hifz", steps: [
    .init(anchor: "hifz.hero", icon: "school-outline"),
    .init(anchor: "hifz.add", icon: "add-circle-outline", scroll: true),
  ])

  /// Sor'da ilk cevap gelince: basılı tutup kopyalama.
  static let assistantChat = Tour(id: "assistantChat", steps: [
    .init(anchor: "assistant.copy", icon: "copy-outline", scroll: true),
  ])

  /// Alarmlar'da ilk özel alarm olunca: düzenleme ve silme.
  static let alarms = Tour(id: "alarms", steps: [
    .init(anchor: "alarms.custom", icon: "alarm-outline", scroll: true),
  ])

  /// Ayarlar ana menüsü ilk açıldığında.
  static let settings = Tour(id: "settings", steps: [
    .init(anchor: "settings.general", icon: "location-outline", scroll: true),
    .init(anchor: "settings.notifications", icon: "notifications-outline", scroll: true),
    .init(anchor: "settings.appearance", icon: "color-palette-outline", scroll: true),
    .init(anchor: "settings.about", icon: "map-outline", scroll: true),
  ])

  /// Kıble ekranı ilk açıldığında: kadran, kamera, pusula teması.
  static let qibla = Tour(id: "qibla", steps: [
    .init(anchor: "qibla.dial", icon: "compass-outline"),
    .init(anchor: "qibla.camera", icon: "camera-outline"),
    .init(anchor: "qibla.themes", icon: "color-palette-outline", scroll: true),
  ])

  /// Profil ilk açıldığında: rozetler, tema, ayarlar.
  static let profile = Tour(id: "profile", steps: [
    .init(anchor: "profile.badges", icon: "ribbon-outline"),
    .init(anchor: "profile.theme", icon: "contrast-outline", scroll: true),
    .init(anchor: "profile.menu", icon: "settings-outline", scroll: true),
  ])

  /// Dernek sayfası ilk açıldığında (hatimler gizli, anlatılmaz).
  static let org = Tour(id: "org", steps: [
    .init(anchor: "org.contact", icon: "call-outline", scroll: true),
    .init(anchor: "org.announcements", icon: "megaphone-outline", scroll: true),
    .init(anchor: "org.appearance", icon: "color-palette-outline", scroll: true),
  ])

  /// Alarmlar ilk açıldığında (izin verilmişse): sıradaki alarm ve vakit alarmları.
  static let alarmsIntro = Tour(id: "alarmsIntro", steps: [
    .init(anchor: "alarms.next", icon: "alarm"),
    .init(anchor: "alarms.prayers", icon: "time-outline", scroll: true),
  ])

  /// Hicri takvim ilk açıldığında.
  static let calendar = Tour(id: "calendar", steps: [
    .init(anchor: "calendar.grid", icon: "moon-outline"),
    .init(anchor: "calendar.upcoming", icon: "calendar-outline", scroll: true),
  ])

  /// Namaz geçmişi düzenleme ilk açıldığında.
  static let history = Tour(id: "history", steps: [
    .init(anchor: "history.days", icon: "calendar-outline"),
    .init(anchor: "history.kaza", icon: "hourglass-outline", scroll: true),
  ])

  /// "Tekrar izle" ile sıfırlanan tüm tur kimlikleri; yeni tur eklenince buraya da eklenmeli (birim testi denetler).
  static let allIds = ["home", "homeAccount", "homeNew", "homeNew2", "quran", "quranNew", "tracker", "trackerNew", "trackerNew2", "assistant",
    "mushaf", "mushafNew", "assistantChat", "alarms", "alarmsIntro", "dhikr", "kaza", "hifz", "homePrayerLock", "prayerLock", "prayerLockSetup",
    "settings", "qibla", "profile", "org", "calendar", "history"]

  /// Tüm tur tanımları (ana sayfa iki varyantıyla); birim testi için.
  static var all: [Tour] {
    [home(signedIn: false), home(signedIn: true), homeAccount, homeNew, homeNew2, homePrayerLock, prayerLock, prayerLockSetup, quran, quranNew,
     tracker, trackerNew, trackerNew2, assistant, assistantChat, mushaf, mushafNew, dhikr, kaza, hifz, alarms, alarmsIntro, settings, qibla,
     profile, org, calendar, history]
  }
  static let tabBarAnchor = "tabBar"
}

@Observable
final class TourStore {
  static let shared = TourStore()

  private(set) var tour: Tour?
  /// Turun gösterilecek adımları (başlarken görünür olanlar).
  private(set) var steps: [Tour.Step] = []
  private(set) var index = 0
  /// Öğelerin pencere koordinatlarındaki yerleri.
  private(set) var anchors: [String: CGRect] = [:]

  var current: Tour.Step? { steps.indices.contains(index) ? steps[index] : nil }

  static func doneKey(_ id: String) -> String { "@salah_tour_\(id)_done" }

  func isDone(_ id: String) -> Bool {
    #if DEBUG
    // -SalahDebugTour YES: görülmüş olsa da her tur açılır (doğrulama).
    if UserDefaults.standard.bool(forKey: "SalahDebugTour") { return false }
    #endif
    return LocalStore.string(Self.doneKey(id)) == "true"
  }

  func setAnchor(_ id: String, _ rect: CGRect?) {
    guard anchors[id] != rect else { return }
    anchors[id] = rect
  }

  /// Tur daha önce görülmediyse ekran yerleşince başlatır. Başka bir pencere (giriş, uyarı)
  /// açıksa ya da kullanıcı ekrandan ayrıldıysa bu sefer açılmaz, bir sonraki gelişte denenir.
  /// Tam ekran yüzey (açılış animasyonu, bakım, yıl özeti...) açıkken beklenir; kapanınca ekran kararlı olana kadar kısa süre sonra başlar.
  func startIfNeeded(_ tour: Tour, when ready: @escaping () -> Bool) async {
    #if DEBUG
    let forced = UserDefaults.standard.bool(forKey: "SalahDebugTour")
    #else
    let forced = false
    #endif
    guard self.tour == nil, !isDone(tour.id), forced || !DebugLaunch.isIsolated else { return }
    // Öğeler yerleşsin, açılış geçişleri bitsin; veriyle gelen öğeler (konum) için en fazla ~15 sn beklenir.
    try? await Task.sleep(for: .milliseconds(900))
    var attempts = 0
    var blockedTicks = 0
    var sawBlocker = false
    func allowed() -> Bool { ready() && AlertCenter.shared.current == nil && Self.canPresent(tour) }
    while true {
      // Engelleyici yüzey varken bekleme süresi sayılmaz (en çok ~2 dk).
      while !allowed() {
        if Self.isBlockedGlobally(blockers: blockers) {
          sawBlocker = true
          blockedTicks += 1
          guard blockedTicks < 480 else { return }
        } else {
          attempts += 1
          guard attempts < 60 else { return }
        }
        guard !Task.isCancelled else { return }
        try? await Task.sleep(for: .milliseconds(250))
      }
      // Yüzey yeni kapandıysa ekran (geçiş, yerleşim) kararlı olana kadar biraz daha beklenir.
      if sawBlocker { try? await Task.sleep(for: .milliseconds(600)); sawBlocker = false }
      // Çapalar kararlı olana kadar (250 ms aralıkla 2 ardışık aynı ölçüm, en çok 3 sn) beklenir.
      var last = tour.steps.map { anchors[$0.anchor]?.integral }
      var stable = 0
      for _ in 0..<12 where stable < 2 {
        try? await Task.sleep(for: .milliseconds(250))
        let now = tour.steps.map { anchors[$0.anchor]?.integral }
        stable = now == last ? stable + 1 : 0
        last = now
      }
      guard !Task.isCancelled else { return }
      // Bekleme sırasında "Tümünü atla" basılmış ya da başka bir pencere / yüzey açılmış olabilir: yeniden denetle.
      guard self.tour == nil, !isDone(tour.id) else { return }
      if allowed() { break }
    }
    start(tour)
    #if DEBUG
    // -SalahDebugTourStep N: doğrulama için N. adımdan (0'dan) açar.
    if UserDefaults.standard.object(forKey: "SalahDebugTourStep") != nil, !steps.isEmpty {
      let step = UserDefaults.standard.integer(forKey: "SalahDebugTourStep")
      index = min(max(step, 0), steps.count - 1)
    }
    #endif
  }

  // MARK: Tur engelleyen yüzeyler

  /// Turun üstüne ya da altına binmemesi gereken tam ekran yüzeyler ("splash", "yearStory", "iftar", "celebration"...).
  /// Yüzey kendini `block`/`unblock` ile bildirir; tek kaynak burası.
  private(set) var blockers: Set<String> = []

  /// Yüzey göründü. Tur sürüyorsa done yazılmadan iptal edilir; yüzey kapanınca ekran bir sonraki denemede turu yeniden başlatır.
  func block(_ id: String) {
    blockers.insert(id)
    cancel()
  }

  func unblock(_ id: String) { blockers.remove(id) }

  /// Dışarıdan izlenen yüzeyler (bakım, zorunlu güncelleme, ezan katmanı, giriş akışı).
  static var externalBlocked: Bool {
    AppControlStore.shared.showsMaintenance || UpdateGate.shared.requiredStoreURL != nil
      || AdhanPlayer.shared.activePrayer != nil || AuthFlow.shared.isPresented
  }

  /// Saf mantık: kayıtlı yüzey ya da dış engel var mı.
  static func isBlockedGlobally(blockers: Set<String>, external: Bool = TourStore.externalBlocked) -> Bool {
    !blockers.isEmpty || external
  }

  /// Herhangi bir engelleyici yüzey var mı (`ignoring`: çağıranın kendi kaydı sayılmaz).
  func isBlocked(ignoring: Set<String> = []) -> Bool {
    Self.isBlockedGlobally(blockers: blockers.subtracting(ignoring))
  }

  /// Turu görüldü yazmadan kapatır (ekran değişti, engelleyici yüzey açıldı); ekran sonraki gelişte yeniden dener.
  func cancel() {
    guard tour != nil else { return }
    tour = nil
    steps = []
    index = 0
  }

  /// Tur katmanı RootView'un tam ekran penceresi: üstte başka bir pencere (sheet, tam ekran, kapanmakta olan tur)
  /// açıkken sunulamaz ve tur "aktif ama görünmez" kalırdı. Mushaf gibi kendi penceresinde çizilen turlar için gerekmez.
  static func canPresent(_ tour: Tour) -> Bool {
    let state = UIApplication.shared.applicationState
    return canPresent(
      inline: tour.inline, blockers: shared.blockers, external: externalBlocked, appActive: state == .active,
      modalOpen: keyWindow()?.rootViewController?.presentedViewController != nil)
  }

  /// Saf mantık (birim testi için): engelleyici yüzey, sistem izin penceresi (uygulama aktif değil) ya da üstte sunulu pencere yoksa true.
  static func canPresent(inline: Bool, blockers: Set<String>, external: Bool, appActive: Bool, modalOpen: Bool) -> Bool {
    if isBlockedGlobally(blockers: blockers, external: external) || !appActive { return false }
    return inline || !modalOpen
  }

  /// Başlarken görünür adımlar: çapası olmayanlar ve (kaydırılmayan adımda) ekrana sığmayanlar elenir;
  /// ardışık kaydırılan adımlar öğenin ekrandaki konumuna göre (yukarıdan aşağı) dizilir, kaydırma gidip gelmez.
  static func visibleSteps(_ steps: [Tour.Step], anchors: [String: CGRect], screen: CGRect) -> [Tour.Step] {
    let kept = steps.filter { step in
      guard let rect = anchors[step.anchor], !rect.isEmpty else { return false }
      return step.scroll || screen.contains(rect)
    }
    var result: [Tour.Step] = []
    var run: [Tour.Step] = []
    func flush() {
      result += run.enumerated().sorted { a, b in
        let ay = anchors[a.element.anchor]?.minY ?? 0, by = anchors[b.element.anchor]?.minY ?? 0
        return ay == by ? a.offset < b.offset : ay < by
      }.map(\.element)
      run = []
    }
    for step in kept {
      if step.scroll { run.append(step) } else { flush(); result.append(step) }
    }
    flush()
    return result
  }

  func start(_ tour: Tour) {
    anchors[Tour.tabBarAnchor] = Self.tabBarFrame()
    steps = Self.visibleSteps(tour.steps, anchors: anchors, screen: Self.windowBounds())
    guard !steps.isEmpty else { return }
    index = 0
    self.tour = tour
  }

  func next() {
    Haptics.impact(.light)
    if index + 1 < steps.count {
      index += 1
    } else {
      finish()
      Haptics.notify(.success)
    }
  }

  func skip() {
    Haptics.impact(.medium)
    finish()
  }

  /// "Tümünü atla": tüm turlar (açık olan dahil) görüldü sayılır ve tur kapanır; hiçbir yerde kendiliğinden tur açılmaz.
  /// Ayarlar'dan "tekrar izle" geri alır.
  func skipAll() {
    Haptics.impact(.medium)
    Self.markAllDone()
    finish()
  }

  /// Tüm turların görüldü bayrağını yazar (saf mantık; birim testi için ayrı).
  static func markAllDone() {
    for id in Tour.allIds { LocalStore.set("true", for: doneKey(id)) }
  }

  /// Artınca turu başlatan ekran yeniden dener (Ayarlar'dan "tekrar izle").
  private(set) var replayNonce = 0

  /// Ayarlar'dan "tekrar izle": tüm turların görüldü bilgisini siler; ana sayfa turu hemen,
  /// sekmelerinki o sekmeye ilk girişte yeniden açılır.
  func replayAll() {
    for id in Tour.allIds { LocalStore.set(nil, for: Self.doneKey(id)) }
    replayNonce += 1
  }

  private func finish() {
    if let tour { for id in [tour.id] + tour.covers { LocalStore.set("true", for: Self.doneKey(id)) } }
    tour = nil
    steps = []
    index = 0
  }

  private static func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)
  }

  private static func windowBounds() -> CGRect { keyWindow()?.bounds ?? .zero }

  /// Balonun durum çubuğu ve ana ekran çizgisine taşmaması için.
  static func safeInsets() -> UIEdgeInsets { keyWindow()?.safeAreaInsets ?? .zero }

  /// Sistem sekme çubuğunun penceredeki yeri (SwiftUI `TabView` → `UITabBarController`).
  private static func tabBarFrame() -> CGRect? {
    func find(_ vc: UIViewController?) -> UITabBarController? {
      guard let vc else { return nil }
      if let tab = vc as? UITabBarController { return tab }
      for child in vc.children { if let found = find(child) { return found } }
      return nil
    }
    guard let tabBar = find(keyWindow()?.rootViewController)?.tabBar, !tabBar.isHidden else { return nil }
    return tabBar.convert(tabBar.bounds, to: nil)
  }
}

extension View {
  /// Öğeyi tur adımı için işaretler (yeri pencere koordinatlarında kaydedilir; `scrollTo` kimliği de olur).
  /// `nil`: hiçbir şey eklenmez (listede yalnız ilk satır gibi). Tembel listede satırlara ortak `.id(nil)`
  /// verilirse kimlikler çakışır ve satırlar boş çizilir.
  @ViewBuilder
  func tourAnchor(_ id: String?) -> some View {
    if let id {
      onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { TourStore.shared.setAnchor(id, $0) }
        .onDisappear { TourStore.shared.setAnchor(id, nil) }
        .id(id)
    } else {
      self
    }
  }

  /// Kaydırılan adımda içeriği öğeye kaydırır; tur bitince `top` kimliğine döner (`nil`: yerinde kalır).
  func tourScroll(_ proxy: ScrollViewProxy, top: String?) -> some View {
    task {
      #if DEBUG
      guard let id = DebugLaunch.scroll else { return }
      try? await Task.sleep(for: .milliseconds(900))
      proxy.scrollTo(id, anchor: .top)
      #endif
    }
    .onChange(of: TourStore.shared.current?.anchor) { _, anchor in
      if anchor == nil {
        guard let top else { return }
        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(top, anchor: .top) }
      } else if let step = TourStore.shared.current, step.scroll {
        // Üste hizalanır: uzun kartlarda balona altta yer kalır.
        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(step.anchor, anchor: .top) }
      }
    }
  }
}
