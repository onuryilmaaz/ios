import Foundation

/// Bildirim ana anahtarı sistem iznini izler: izin nereden verilirse verilsin (tanıtım, telefon ayarları) vakit
/// bildirimleri açılır. Kullanıcı anahtarı kendisi kapattıysa bir daha kendiliğinden açılmaz. Bu sürümden önce
/// anahtarı kapalı olanlarda kimin kapattığı bilinmez; onlara bir kez sorulur. Android `NotificationOptIn`.
@Observable
final class NotificationOptIn {
  static let shared = NotificationOptIn()

  enum Choice: String { case auto, ask, off }
  enum Action { case none, enable, ask }
  enum Prompt { case enable, adhan }

  nonisolated static let choiceKey = "@salah_notification_choice_v1"
  /// "pending": sorulacak, "done": soruldu.
  nonisolated static let adhanKey = "@salah_adhan_prompt_v1"

  /// Ana sayfa boşken gösterilecek soru.
  private(set) var prompt: Prompt?

  static func initialChoice(onboarded: Bool, enabled: Bool) -> Choice { onboarded && !enabled ? .ask : .auto }

  static func decide(_ choice: Choice, onboarded: Bool, enabled: Bool, granted: Bool) -> Action {
    guard onboarded, !enabled, granted else { return .none }
    return switch choice {
    case .auto: .enable
    case .ask: .ask
    case .off: .none
    }
  }

  /// Ezan sesi sorusu: bildirimler açık, henüz ezan seçilmemiş ve "yalnız titreşim" kapalıyken bir kez.
  static func asksAdhan(_ state: String?, _ p: NotificationPreferences) -> Bool {
    state != "done" && p.enabled && !p.vibrateOnly && !p.adhanEnabled.values.contains(true)
  }

  /// Eski varsayılanla (2 saatte bir) bildirim alanların sıklığı yeni varsayılana düşmesin.
  static func keepLegacyFrequency(get: (String) -> String? = { LocalStore.string($0) },
                                  set: (String?, String) -> Void = { LocalStore.set($0, for: $1) }) {
    guard get(choiceKey) == nil, get("PRAYER_NOTIFICATIONS_ENABLED") == "true", get("INSPIRATION_FREQUENCY") == nil else { return }
    set(InspirationFrequency.every2h.rawValue, "INSPIRATION_FREQUENCY")
  }

  /// Kullanıcının anahtardaki seçimi.
  static func remember(_ enabled: Bool) {
    guard !DebugLaunch.isIsolated else { return }
    LocalStore.set((enabled ? Choice.auto : .off).rawValue, for: choiceKey)
  }

  /// Her öne gelişte çağrılır.
  func refresh() async {
    guard !DebugLaunch.isIsolated else { return }
    let store = NotificationStore.shared
    if LocalStore.string(Self.choiceKey) == nil {
      LocalStore.set(Self.initialChoice(onboarded: OnboardingStore.shared.done, enabled: store.preferences.enabled).rawValue, for: Self.choiceKey)
    }
    let granted = await SystemNotificationDelivery().permission() == .allowed
    // İzin okunurken anahtar değişmiş olabilir: seçim beklemeden sonra okunur.
    let choice = LocalStore.string(Self.choiceKey).flatMap(Choice.init(rawValue:)) ?? .off
    switch Self.decide(choice, onboarded: OnboardingStore.shared.done, enabled: store.preferences.enabled, granted: granted) {
    case .enable:
      store.update { $0.enabled = true }
      if LocalStore.string(Self.adhanKey) == nil { LocalStore.set("pending", for: Self.adhanKey) }
      prompt = pendingAdhan
    case .ask: prompt = .enable
    case .none: prompt = pendingAdhan
    }
  }

  private var pendingAdhan: Prompt? {
    let state = LocalStore.string(Self.adhanKey)
    return state == "pending" && Self.asksAdhan(state, NotificationStore.shared.preferences) ? .adhan : nil
  }

  /// Bekleyen soruyu gösterir (ana sayfa boşken).
  func present() {
    guard let next = prompt else { return }
    prompt = nil
    switch next {
    case .adhan: askAdhan()
    case .enable:
      guard !NotificationStore.shared.preferences.enabled else { return }
      // Yanıt vermeden kapatmak da "hayır" sayılır: soru bir kez gelir.
      Self.remember(false)
      AppAlert.confirm(t("notifPrompt.enableTitle"), t("notifPrompt.enableMessage"),
                       confirmText: t("settings.notifications.turnOn"), cancelText: t("settings.notifications.notNow")) {
        if await NotificationStore.shared.setEnabled(true) { self.askAdhan() }
      }
    }
  }

  /// "Ezan sesi mi, normal bildirim mi?" Seçilmezse bildirim normal sesle gelir.
  func askAdhan() {
    guard !DebugLaunch.isIsolated, Self.asksAdhan(LocalStore.string(Self.adhanKey), NotificationStore.shared.preferences) else { return }
    LocalStore.set("done", for: Self.adhanKey)
    AppAlert.show(.confirm, t("notifPrompt.adhanTitle"), t("notifPrompt.adhanMessage"), buttons: [
      .init(text: t("notifPrompt.adhanNo"), style: .cancel),
      .init(text: t("notifPrompt.adhanYes")) {
        NotificationStore.shared.update { $0.adhanEnabled = NotificationPreferences.defaultPrayers }
      },
    ])
  }
}
