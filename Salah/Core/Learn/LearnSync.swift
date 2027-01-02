import Foundation
import Observation
import UIKit

// MARK: - Sunucu biçimi

/// `/learn/progress` durum biçimi (sunucu `learn.schema.ts` ile aynı, Zod katı). Gönderim ve yanıt aynı yapıyı kullanır;
/// yanıtta eksik/bozuk alanlar varsayılana düşer (sunucu zaten normalize eder).
struct LearnSyncState: Codable, Equatable, Sendable {
  struct Lesson: Codable, Equatable, Sendable {
    var status = "notStarted"
    var bestRatio = 0.0
    var lastDate = ""

    init(status: String = "notStarted", bestRatio: Double = 0, lastDate: String = "") {
      self.status = status
      self.bestRatio = bestRatio
      self.lastDate = lastDate
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      status = c.lenient(String.self, .status) ?? "notStarted"
      bestRatio = c.lenient(Double.self, .bestRatio) ?? 0
      lastDate = c.lenient(String.self, .lastDate) ?? ""
    }
  }

  struct Card: Codable, Equatable, Sendable {
    var box = 0
    var due = ""
    var added: String?
    var reviews = 0
    var lapses = 0

    init(box: Int = 0, due: String = "", added: String? = nil, reviews: Int = 0, lapses: Int = 0) {
      self.box = box
      self.due = due
      self.added = added
      self.reviews = reviews
      self.lapses = lapses
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      box = c.lenient(Int.self, .box) ?? 0
      due = c.lenient(String.self, .due) ?? ""
      added = c.lenient(String.self, .added).flatMap { $0.isEmpty ? nil : $0 }
      reviews = c.lenient(Int.self, .reviews) ?? 0
      lapses = c.lenient(Int.self, .lapses) ?? 0
    }
  }

  struct Activity: Codable, Equatable, Sendable {
    var seconds: [String: Double] = [:]
    var completed: [String] = []

    init(seconds: [String: Double] = [:], completed: [String] = []) {
      self.seconds = seconds
      self.completed = completed
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      seconds = c.lenient([String: Double].self, .seconds) ?? [:]
      completed = c.lenient([String].self, .completed) ?? []
    }
  }

  struct Reminder: Codable, Equatable, Sendable {
    var enabled = false
    var hour = 20
    var minute = 0
  }

  struct Settings: Codable, Equatable, Sendable {
    var onboarded = false
    var start: String?
    var goalMinutes = 10
    var newCardsPerDay = LearnReview.defaultNewPerDay
    var reminder = Reminder()
    /// Ayarın son değiştiği an (ms, epoch); büyük olan kazanır.
    var settingsUpdatedAt: Int64 = 0

    init() {}

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      onboarded = c.lenient(Bool.self, .onboarded) ?? false
      start = c.lenient(String.self, .start)
      goalMinutes = c.lenient(Int.self, .goalMinutes) ?? 10
      newCardsPerDay = c.lenient(Int.self, .newCardsPerDay) ?? LearnReview.defaultNewPerDay
      reminder = c.lenient(Reminder.self, .reminder) ?? Reminder()
      settingsUpdatedAt = c.lenient(Int64.self, .settingsUpdatedAt) ?? 0
    }
  }

  struct Path: Codable, Equatable, Sendable {
    var recite: [String: Double] = [:]
    var unitsCelebrated: [String] = []
    var weekCelebrated = ""

    init(recite: [String: Double] = [:], unitsCelebrated: [String] = [], weekCelebrated: String = "") {
      self.recite = recite
      self.unitsCelebrated = unitsCelebrated
      self.weekCelebrated = weekCelebrated
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      recite = c.lenient([String: Double].self, .recite) ?? [:]
      unitsCelebrated = c.lenient([String].self, .unitsCelebrated) ?? []
      weekCelebrated = c.lenient(String.self, .weekCelebrated) ?? ""
    }
  }

  var lessons: [String: Lesson] = [:]
  var cards: [String: Card] = [:]
  var activity = Activity()
  var settings: Settings?
  var path = Path()

  init() {}

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    lessons = c.lenient([String: Lesson].self, .lessons) ?? [:]
    cards = c.lenient([String: Card].self, .cards) ?? [:]
    activity = c.lenient(Activity.self, .activity) ?? Activity()
    settings = c.lenient(Settings.self, .settings)
    path = c.lenient(Path.self, .path) ?? Path()
  }
}

private extension KeyedDecodingContainer {
  func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
    (try? decodeIfPresent(type, forKey: key)) ?? nil
  }
}

// MARK: - Eşleme (yerel <-> sunucu)

/// Yerel depolardan sunucu biçimine ve geri. Saf fonksiyonlar; çıktı sunucunun Zod sınırlarına uyar (sınırı aşan kayıt atılır).
enum LearnSyncMapper {
  static let limits = (cards: 5000, days: 800, lessons: 2000, recite: 2000, units: 500)

  /// Sunucudaki `^\d{4}-\d{2}-\d{2}$`.
  static func isDay(_ s: String) -> Bool {
    let u = Array(s.utf8)
    guard u.count == 10 else { return false }
    for (i, b) in u.enumerated() {
      if i == 4 || i == 7 { if b != UInt8(ascii: "-") { return false } } else if !(48...57).contains(b) { return false }
    }
    return true
  }

  private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v.isFinite ? min(hi, max(lo, v)) : lo }
  private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(hi, max(lo, v)) }

  /// Yerel durumdan sunucu biçimi. `settings` yalnız kullanıcı onboarding'i bitirdiyse ya da ayar zamanı varsa gönderilir.
  static func state(
    lessons: [String: LearnLessonRecord], settings: LearnSettings, reminder: LearnReminder, activity: LearnActivityLog,
    cards: [LearnReview.Card], recite: [String: Double], unitsCelebrated: [String], weekCelebrated: String?
  ) -> LearnSyncState {
    var out = LearnSyncState()

    for key in lessons.keys.sorted() where !key.isEmpty && key.count <= 120 && out.lessons.count < limits.lessons {
      guard let r = lessons[key] else { continue }
      out.lessons[key] = .init(status: r.status.rawValue, bestRatio: clamp(r.bestScore, 0, 1), lastDate: isDay(r.lastDate) ? r.lastDate : "")
    }

    for card in cards.sorted(by: { $0.id < $1.id }) where !card.id.isEmpty && card.id.count <= 160 && isDay(card.due) && out.cards.count < limits.cards {
      out.cards[card.id] = .init(
        box: clamp(card.box, 0, 10), due: card.due, added: isDay(card.added) ? card.added : nil,
        reviews: clamp(card.reviews, 0, 1_000_000), lapses: clamp(card.lapses, 0, 1_000_000))
    }

    for day in activity.seconds.keys.filter(isDay).sorted().suffix(limits.days) {
      out.activity.seconds[day] = clamp(activity.seconds[day] ?? 0, 0, 86_400)
    }
    out.activity.completed = Array(Set(activity.completed.filter(isDay))).sorted().suffix(limits.days).map { $0 }

    if settings.onboarded || settings.updatedAt > 0 {
      var s = LearnSyncState.Settings()
      s.onboarded = settings.onboarded
      // Ortak değer bölüm kimliği (Android ile aynı): elifba | tajweed.
      s.start = settings.level?.startSection.rawValue
      s.goalMinutes = clamp(settings.goalMinutes, 1, 600)
      s.newCardsPerDay = clamp(settings.newCardsPerDay, 1, 500)
      s.reminder = .init(enabled: reminder.enabled, hour: clamp(reminder.hour, 0, 23), minute: clamp(reminder.minute, 0, 59))
      s.settingsUpdatedAt = max(0, settings.updatedAt)
      out.settings = s
    }

    for key in recite.keys.sorted() where !key.isEmpty && key.count <= 120 && out.path.recite.count < limits.recite {
      out.path.recite[key] = clamp(recite[key] ?? 0, 0, 1)
    }
    out.path.unitsCelebrated = Array(Set(unitsCelebrated.filter { !$0.isEmpty && $0.count <= 120 })).sorted().prefix(limits.units).map { $0 }
    if let week = weekCelebrated, isDay(week) { out.path.weekCelebrated = week }
    return out
  }

  /// PUT gövdesi.
  static func payload(_ state: LearnSyncState, baseRevision: Int) -> JSONValue {
    let data = (try? JSONEncoder().encode(state)).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } ?? .object([:])
    return .object(["data": data, "baseRevision": .number(Double(max(0, baseRevision)))])
  }

  /// Zod kurallarına göre sorunlar (boşsa gönderilebilir). Test ve savunma için.
  static func problems(_ s: LearnSyncState) -> [String] {
    var out: [String] = []
    func check(_ ok: Bool, _ what: @autoclosure () -> String) { if !ok { out.append(what()) } }
    let statuses: Set<String> = ["notStarted", "inProgress", "passed"]
    for (k, v) in s.lessons {
      check(k.count <= 120 && !k.isEmpty, "lesson key \(k)")
      check(statuses.contains(v.status), "status \(v.status)")
      check((0...1).contains(v.bestRatio), "bestRatio \(k)")
      check(v.lastDate.isEmpty || isDay(v.lastDate), "lastDate \(k)")
    }
    for (k, v) in s.cards {
      check(k.count <= 160 && !k.isEmpty, "card key \(k)")
      check((0...10).contains(v.box), "box \(k)")
      check(isDay(v.due), "due \(k)")
      check(v.added.map(isDay) ?? true, "added \(k)")
      check((0...1_000_000).contains(v.reviews) && (0...1_000_000).contains(v.lapses), "counts \(k)")
    }
    for (k, v) in s.activity.seconds {
      check(isDay(k) && (0...86_400).contains(v), "seconds \(k)")
    }
    check(s.activity.completed.allSatisfy(isDay), "completed")
    check(s.cards.count <= limits.cards && s.lessons.count <= limits.lessons, "limits")
    check(s.activity.seconds.count <= limits.days && s.activity.completed.count <= limits.days, "day limits")
    if let st = s.settings {
      check((st.start?.count ?? 0) <= 40, "start")
      check((1...600).contains(st.goalMinutes) && (1...500).contains(st.newCardsPerDay), "goal")
      check((0...23).contains(st.reminder.hour) && (0...59).contains(st.reminder.minute), "reminder")
      check(st.settingsUpdatedAt >= 0, "settingsUpdatedAt")
    }
    for (k, v) in s.path.recite { check(k.count <= 120 && (0...1).contains(v), "recite \(k)") }
    check(s.path.recite.count <= limits.recite && s.path.unitsCelebrated.count <= limits.units, "path limits")
    check(s.path.unitsCelebrated.allSatisfy { $0.count <= 120 }, "unit id")
    check(s.path.weekCelebrated.count <= 20, "week")
    return out
  }

  // Geri eşleme

  static func lessons(_ s: LearnSyncState) -> [String: LearnLessonRecord] {
    s.lessons.mapValues {
      LearnLessonRecord(status: LearnLessonStatus(rawValue: $0.status) ?? .notStarted, bestScore: clamp($0.bestRatio, 0, 1), lastDate: $0.lastDate)
    }
  }

  static func cards(_ s: LearnSyncState) -> [LearnReview.Card] {
    s.cards.compactMap { id, c -> LearnReview.Card? in
      guard isDay(c.due) else { return nil }
      return LearnReview.Card(id: id, box: c.box, due: c.due, added: c.added ?? "", reviews: c.reviews, lapses: c.lapses)
    }.sorted { $0.id < $1.id }
  }

  static func activity(_ s: LearnSyncState) -> LearnActivityLog {
    LearnActivityLog(seconds: s.activity.seconds, completed: s.activity.completed.sorted())
  }

  /// Sunucudaki `start` bölüm kimliğidir; iOS seviyesine çevrilir (Okumayı öğren: Hayır, Tecvid: Evet).
  static func level(forSection id: String) -> LearnLevel? {
    switch LearnSection(rawValue: id) {
    case .tajweed: return .fluent
    case .elifba: return LearnLevel.none
    default: return nil
    }
  }

  static func settings(_ s: LearnSyncState.Settings) -> LearnSettings {
    var out = LearnSettings()
    out.onboarded = s.onboarded
    out.level = s.start.flatMap { LearnLevel(rawValue: $0) ?? LearnSyncMapper.level(forSection: $0) }
    out.goalMinutes = clamp(s.goalMinutes, 1, 600)
    out.newCardsPerDay = clamp(s.newCardsPerDay, 1, 500)
    out.updatedAt = s.settingsUpdatedAt
    return out
  }

  static func reminder(_ s: LearnSyncState.Settings) -> LearnReminder {
    LearnReminder(enabled: s.reminder.enabled, hour: clamp(s.reminder.hour, 0, 23), minute: clamp(s.reminder.minute, 0, 59))
  }
}

// MARK: - Taşıma

struct LearnSyncResponse: Equatable, Sendable {
  var state: LearnSyncState
  var revision: Int
  var ignored = false
}

protocol LearnSyncTransport {
  func get() async throws -> LearnSyncResponse
  func put(_ body: JSONValue) async throws -> LearnSyncResponse
  func delete() async throws -> LearnSyncResponse
}

/// Gerçek uçlar (`GET/PUT/DELETE /learn/progress`).
struct LearnSyncAPI: LearnSyncTransport {
  private struct Envelope: Decodable {
    struct Payload: Decodable {
      var data: LearnSyncState
      var revision: Int
      var ignored: Bool?
    }
    var data: Payload
  }

  private func response(_ data: Data) throws -> LearnSyncResponse {
    do {
      let p = try JSONDecoder().decode(Envelope.self, from: data).data
      return LearnSyncResponse(state: p.data, revision: p.revision, ignored: p.ignored == true)
    } catch {
      throw APIError.decoding(error)
    }
  }

  func get() async throws -> LearnSyncResponse {
    try response(try await APIClient.shared.send("GET", "/learn/progress", timeout: 15))
  }

  func put(_ body: JSONValue) async throws -> LearnSyncResponse {
    try response(try await APIClient.shared.send("PUT", "/learn/progress", body: body, timeout: 20))
  }

  func delete() async throws -> LearnSyncResponse {
    try response(try await APIClient.shared.send("DELETE", "/learn/progress", timeout: 15))
  }
}

// MARK: - Ortam

/// Dış bağımlılıklar (oturum, uzak ayar, bildirim ayarı, kutlama işaretleri); testte değiştirilir.
struct LearnSyncEnvironment {
  var available: () -> Bool
  var userID: () -> String?
  var reminder: () -> LearnReminder
  var setReminder: (LearnReminder) -> Void
  var marks: () -> (units: [String], week: String?)
  var setMarks: (_ units: [String], _ week: String) -> Void
  var showResetError: () -> Void
  /// Ezber ve namaz rehberi kayıtları (ek -> değer); testte boş.
  var focus: () -> [String: String] = { [:] }
  var setFocus: ([String: String]) -> Void = { _ in }
  var clearFocus: () -> Void = {}
  /// Son çalışılan kurs hesaptan gelir; nil: seçim silinir.
  var setCourse: (LearnSection?) -> Void = { _ in }

  static let live = LearnSyncEnvironment(
    available: { !DebugLaunch.isIsolated && AuthStore.shared.isAuthenticated && AppControlStore.shared.supports("learnSync") },
    userID: { AuthStore.shared.user?.id },
    reminder: { NotificationStore.shared.preferences.learn },
    setReminder: { r in
      NotificationStore.shared.update { $0.learn = r }
      LocalStore.encode(r, for: LearnReminder.key)
    },
    marks: { (Array(LearnUnitCelebration.celebrated()), LocalStore.string(LearnWeekly.key)) },
    setMarks: { units, week in
      LocalStore.encode(units, for: LearnUnitCelebration.key)
      LocalStore.set(week.isEmpty ? nil : week, for: LearnWeekly.key)
    },
    showResetError: { AppAlert.error(t("common.error"), t("learn.resetFailed")) },
    focus: {
      AuthStore.shared.user.map {
        LearnPlanStore.adopt(user: $0.id)
        return LearnFocusSync.read($0.id)
      } ?? [:]
    },
    setFocus: { values in
      if let user = AuthStore.shared.user {
        LearnFocusSync.write(values, user: user.id)
        LearnPlanStore.shared.changed()
      }
    },
    clearFocus: {
      if let user = AuthStore.shared.user {
        LearnFocusSync.clear(user.id)
        LearnPlanStore.shared.changed()
      }
    },
    setCourse: { if LearnPathPrefs.shared.section != $0 { LearnPathPrefs.shared.section = $0 } })
}

// MARK: - Senkron

/// Kur'an Öğren ilerlemesi sunucu eşitlemesi. Durum tabanlı: yerel tam durum PUT edilir, yanıttaki birleşmiş durum yerelin yerine geçer.
/// Kuyruk yok; ağ yoksa sonraki fırsata kalır. Yalnız oturum açıkken ve sunucu `learnSync` destekliyorsa çalışır.
@MainActor
@Observable
final class LearnSync {
  static let shared = LearnSync()
  static let metaKey = "@salah_learn_sync_v1"
  /// Açılış/öne gelişte en çok bu sıklıkta (saniye).
  nonisolated static let minInterval: TimeInterval = 60

  enum Trigger { case open, foreground, change, background }

  struct Meta: Codable, Equatable {
    var owner: String?
    var revision: Int?
    /// Son başarılı eşitleme (ms, epoch).
    var lastSyncAt: Double?
    /// Hatırlatma en son görülen değer: değişince `settingsUpdatedAt` güncellenir.
    var reminder: LearnReminder?
  }

  private(set) var meta: Meta
  private(set) var failed = false
  private(set) var halted = false
  private(set) var dirty = false

  @ObservationIgnored private let transport: LearnSyncTransport
  @ObservationIgnored private let env: LearnSyncEnvironment
  @ObservationIgnored private let persists: Bool
  @ObservationIgnored private let debounce: Duration
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private let progressOverride: LearnProgressStore?
  @ObservationIgnored private let reviewOverride: LearnReviewStore?
  @ObservationIgnored private let reciteOverride: ReciteProgressStore?
  @ObservationIgnored private var running = false
  @ObservationIgnored private var rerun = false
  @ObservationIgnored private var lastAttempt: Date?
  @ObservationIgnored private var debounceTask: Task<Void, Never>?

  init(
    transport: LearnSyncTransport = LearnSyncAPI(), env: LearnSyncEnvironment = .live, persists: Bool = true,
    debounce: Duration = .seconds(5), now: @escaping () -> Date = Date.init,
    progress: LearnProgressStore? = nil, review: LearnReviewStore? = nil, recite: ReciteProgressStore? = nil
  ) {
    self.transport = transport
    self.env = env
    self.persists = persists
    self.debounce = debounce
    self.now = now
    progressOverride = progress
    reviewOverride = review
    reciteOverride = recite
    meta = persists ? (LocalStore.decode(Meta.self, Self.metaKey) ?? Meta()) : Meta()
  }

  private var progress: LearnProgressStore { progressOverride ?? .shared }
  private var review: LearnReviewStore { reviewOverride ?? .shared }
  private var recite: ReciteProgressStore { reciteOverride ?? .shared }

  var available: Bool { env.available() }

  // MARK: Arayüz metni

  /// Menü satırı: "Son eşitleme: ..." ya da hata; kapalıyken ve hiç eşitlenmediyse nil.
  var statusText: String? {
    guard available else { return nil }
    if failed { return t("learn.syncFailed") }
    guard let ms = meta.lastSyncAt else { return nil }
    let formatter = RelativeDateTimeFormatter()
    formatter.locale = Locale(identifier: Localizer.shared.language.rawValue)
    formatter.unitsStyle = .full
    let date = Date(timeIntervalSince1970: ms / 1000)
    let text = abs(date.timeIntervalSinceNow) < 60 ? t("learn.syncNow") : formatter.localizedString(for: date, relativeTo: now())
    return t("learn.syncLast", ["time": text])
  }

  // MARK: Tetikleyiciler

  /// Açılış/öne gelişte son denemeden en az `minInterval` geçmeli (bekleyen değişiklik varsa hemen); arka planda yalnız değişiklik varsa.
  nonisolated static func shouldRun(_ trigger: Trigger, dirty: Bool, lastAttempt: Date?, now: Date) -> Bool {
    switch trigger {
    case .change: return true
    case .background: return dirty
    case .open, .foreground:
      guard let lastAttempt else { return true }
      return dirty || now.timeIntervalSince(lastAttempt) >= minInterval
    }
  }

  /// Ders/tekrar/okuma/ayar değişti: 5 sn gecikmeyle eşitle.
  func changed() {
    guard available, !halted else { return }
    dirty = true
    debounceTask?.cancel()
    debounceTask = Task { [weak self, debounce] in
      try? await Task.sleep(for: debounce)
      guard !Task.isCancelled else { return }
      await self?.sync(.change)
    }
  }

  /// Uygulama arka plana geçerken: bekleyen değişiklik varsa kısa bir arka plan görevi içinde gönderir.
  func flushForBackground() async {
    guard available, dirty else { return }
    debounceTask?.cancel()
    let task = BackgroundTask(name: "learn-sync")
    await sync(.background)
    task.end()
  }

  func sync(_ trigger: Trigger) async {
    guard available, !halted else { return }
    guard Self.shouldRun(trigger, dirty: dirty, lastAttempt: lastAttempt, now: now()) else { return }
    if running {
      rerun = true
      return
    }
    running = true
    defer { running = false }
    var rounds = 0
    repeat {
      rerun = false
      rounds += 1
      await cycle()
    } while rerun && !halted && rounds < 3
  }

  // MARK: Döngü

  private func nowMs() -> Double { (now().timeIntervalSince1970 * 1000).rounded() }

  private func saveMeta() {
    if persists { LocalStore.encode(meta, for: Self.metaKey) }
  }

  /// Yerel veri başka bir hesabınsa temizlenir; sahipsizse (eski veri) bu hesaba yazılır.
  func ensureOwner() {
    guard let current = env.userID() else { return }
    if let owner = meta.owner, owner != current {
      resetLocal()
      meta = Meta(owner: current)
      dirty = false
      failed = false
    } else if meta.owner == nil {
      meta.owner = current
    }
    saveMeta()
  }

  private func snapshot() -> LearnSyncState {
    let marks = env.marks()
    return LearnSyncMapper.state(
      lessons: LearnFocusSync.merge(env.focus(), into: progress.lessons, today: localDateString(now())), settings: progress.settings, reminder: env.reminder(), activity: progress.activity,
      cards: review.cards, recite: recite.best, unitsCelebrated: marks.units, weekCelebrated: marks.week)
  }

  private func cycle() async {
    lastAttempt = now()
    ensureOwner()
    let owner = env.userID()
    do {
      if meta.revision == nil {
        let revision = try await transport.get().revision
        guard env.userID() == owner else { return }
        meta.revision = revision
      }
      // Hatırlatma ayarı bu dosyanın dışında değişir; farkı görünce ayar zamanı güncellenir.
      let reminder = env.reminder()
      if let seen = meta.reminder, seen != reminder { progress.touchSettings() }
      meta.reminder = reminder

      let sent = snapshot()
      let problems = LearnSyncMapper.problems(sent)
      if !problems.isEmpty {
        halted = true
        failed = true
        NSLog("LearnSync: gönderilecek durum geçersiz: %@", problems.prefix(5).joined(separator: ", "))
        return
      }
      let res = try await transport.put(LearnSyncMapper.payload(sent, baseRevision: meta.revision ?? 0))
      guard env.userID() == owner else { return }
      meta.revision = res.revision
      meta.lastSyncAt = nowMs()
      failed = false
      // Gönderim sürerken yerel veri değiştiyse yanıt uygulanmaz (yeni işi ezmesin); sonraki turda birleşir. Sıfırlanmış hesapta (ignored) uygulanır.
      if res.ignored || snapshot() == sent {
        // Hesap başka cihazda sıfırlanmış: buradaki kayıtların yanında hedef ve hatırlatma da sıfırlanır (yoksa hesaba geri yazılırdı).
        if res.ignored {
          env.clearFocus()
          resetLocal()
        }
        apply(res.state)
        dirty = false
      } else {
        dirty = true
        rerun = true
      }
      saveMeta()
    } catch let APIError.http(status, _) where status == 400 && env.userID() == owner {
      // Biçim/limit hatası: bu oturumda yeniden deneme.
      halted = true
      failed = true
      NSLog("LearnSync: sunucu 400 döndü, bu oturumda durduruldu")
    } catch {
      // Ağ yok, 401 (refresh akışı APIClient'ta), 429, 5xx: sonraki fırsatta yeniden denenir.
      failed = true
    }
  }

  /// Sunucunun birleşmiş durumu yerel depoların yerine geçer.
  func apply(_ state: LearnSyncState) {
    progress.replace(
      lessons: LearnSyncMapper.lessons(state), settings: state.settings.map(LearnSyncMapper.settings), activity: LearnSyncMapper.activity(state))
    review.replace(LearnSyncMapper.cards(state))
    recite.replace(state.path.recite)
    env.setMarks(state.path.unitsCelebrated, state.path.weekCelebrated)
    let focus = LearnFocusSync.updates(progress.lessons, local: env.focus())
    if !focus.isEmpty { env.setFocus(focus) }
    // Hesapta kurs kaydı yoksa yalnız bu cihazda kalmış eski seçim de silinir: bütün cihazlar aynı kursu gösterir.
    env.setCourse(LearnFocusSync.latestCourse(env.focus()))
    if let s = state.settings {
      let r = LearnSyncMapper.reminder(s)
      if env.reminder() != r { env.setReminder(r) }
    }
    meta.reminder = env.reminder()
  }

  // MARK: Sıfırlama

  /// Yerel Öğren verisinin tamamı (ayarlar, dersler, günlük, deste, Dinlet, kutlamalar, hatırlatma).
  func resetLocal() {
    progress.resetAll()
    review.reset()
    recite.reset()
    env.setMarks([], "")
    env.setCourse(nil)
    if env.reminder() != LearnReminder() { env.setReminder(LearnReminder()) }
  }

  /// "İlerlemeyi sıfırla": oturum ve özellik varsa önce sunucuda silinir; başarısızsa hata gösterilir ve yerel veri korunur.
  /// Dönüş: yerel sıfırlama yapıldı mı.
  func resetProgress() async -> Bool {
    debounceTask?.cancel()
    guard available else {
      resetLocal()
      env.clearFocus()
      return true
    }
    var waited = 0
    while running, waited < 100 {
      try? await Task.sleep(for: .milliseconds(100))
      waited += 1
    }
    ensureOwner()
    let owner = env.userID()
    do {
      let res = try await transport.delete()
      guard env.userID() == owner else { return false }
      resetLocal()
      env.clearFocus()
      meta.revision = res.revision
      meta.reminder = env.reminder()
      meta.lastSyncAt = nowMs()
      dirty = false
      failed = false
      saveMeta()
      return true
    } catch {
      env.showResetError()
      return false
    }
  }
}

/// Kısa arka plan görevi: süre dolunca ya da iş bitince bir kez kapanır.
@MainActor
final class BackgroundTask {
  private var id = UIBackgroundTaskIdentifier.invalid

  init(name: String) {
    id = UIApplication.shared.beginBackgroundTask(withName: name) { self.end() }
  }

  func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}
