import Foundation
import Observation

// MARK: - Ders durumu

enum LearnLessonStatus: String, Codable, Sendable { case notStarted, inProgress, passed }

struct LearnLessonRecord: Codable, Equatable, Sendable {
  var status = LearnLessonStatus.notStarted
  /// En iyi ilk deneme oranı (0...1).
  var bestScore = 0.0
  /// Son çalışılan gün, yyyy-MM-dd.
  var lastDate = ""
}

/// Başlangıç sorusunun cevabı.
enum LearnLevel: String, Codable, CaseIterable, Sendable {
  case none, some, fluent

  /// Hayır ve Biraz: Okumayı öğren; Evet: Tecvid.
  var startSection: LearnSection { self == .fluent ? .tajweed : .elifba }
}

struct LearnSettings: Codable, Equatable, Sendable {
  static let goalChoices = [5, 10, 15]
  var onboarded = false
  var level: LearnLevel?
  var goalMinutes = 10
  var newCardsPerDay = LearnReview.defaultNewPerDay
  /// Ayarın son değiştiği an (ms, epoch); sunucu eşitlemesinde büyük olan kazanır.
  var updatedAt: Int64 = 0

  init() {}

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    onboarded = (try? c.decodeIfPresent(Bool.self, forKey: .onboarded)) ?? false
    level = try? c.decodeIfPresent(LearnLevel.self, forKey: .level)
    goalMinutes = (try? c.decodeIfPresent(Int.self, forKey: .goalMinutes)).flatMap { $0 > 0 ? $0 : nil } ?? 10
    newCardsPerDay = (try? c.decodeIfPresent(Int.self, forKey: .newCardsPerDay)).flatMap { $0 > 0 ? $0 : nil } ?? LearnReview.defaultNewPerDay
    updatedAt = (try? c.decodeIfPresent(Int64.self, forKey: .updatedAt)).flatMap { $0 > 0 ? $0 : nil } ?? 0
  }
}

/// Günlük hatırlatma (bildirim ayarlarındaki ile onboarding'deki aynı ayar). `NotificationPreferences.learn` içinde durur.
struct LearnReminder: Codable, Equatable, Sendable {
  static let key = "@salah_learn_reminder_v1"
  var enabled = false
  var hour = 20
  var minute = 0
}

/// Gün gün aktif saniye ve hedefe ulaşılan günler.
struct LearnActivityLog: Codable, Equatable, Sendable {
  var seconds: [String: Double] = [:]
  var completed: [String] = []
}

// MARK: - Aktif süre

enum LearnActiveTime {
  /// Etkileşimsiz bu kadar saniye sonra sayaç durur.
  static let idleLimit: TimeInterval = 60

  /// `from`...`to` aralığında sayılan süre: son etkileşimden `idleLimit` sonrası sayılmaz.
  static func counted(from: Date, to: Date, lastInteraction: Date) -> TimeInterval {
    max(0, min(to, lastInteraction.addingTimeInterval(idleLimit)).timeIntervalSince(from))
  }

  /// Sayılan süreyi gece yarısında bölerek günlere dağıtır.
  static func segments(from: Date, to: Date, lastInteraction: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> [(day: String, seconds: TimeInterval)] {
    let end = from.addingTimeInterval(counted(from: from, to: to, lastInteraction: lastInteraction))
    var out: [(String, TimeInterval)] = []
    var cursor = from
    while cursor < end {
      let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) ?? end
      let stop = min(end, midnight)
      let c = calendar.dateComponents([.year, .month, .day], from: cursor)
      out.append((String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0), stop.timeIntervalSince(cursor)))
      cursor = stop
    }
    return out
  }
}

// MARK: - Seri

/// Art arda tamamlanan günler. Haftada (Pazartesi başlar) 1 dondurma otomatik uygulanır: kaçırılan TEK gün seriyi bozmaz,
/// o haftanın hakkı biter. Dondurma kayıtlı değil, her seferinde tamamlanan günlerden yeniden hesaplanır.
enum LearnStreak {
  struct Result: Equatable {
    var count: Int
    /// Dondurmayla korunan günler.
    var frozen: [String]
    /// İçinde bulunulan haftanın dondurma hakkı henüz kullanılmadı.
    var freezeAvailable: Bool
    var completedToday: Bool
  }

  static func evaluate(completed: Set<String>, today: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> Result {
    var cal = calendar
    cal.firstWeekday = 2
    cal.minimumDaysInFirstWeek = 4
    func key(_ d: Date) -> String {
      let c = cal.dateComponents([.year, .month, .day], from: d)
      return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    func parse(_ s: String) -> Date? {
      let p = s.split(separator: "-").compactMap { Int($0) }
      guard p.count == 3 else { return nil }
      return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    func week(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d }

    let todayStart = cal.startOfDay(for: today)
    let days = Set(completed.compactMap(parse).filter { $0 <= todayStart })
    let doneToday = days.contains(todayStart)
    guard let first = days.min() else { return Result(count: 0, frozen: [], freezeAvailable: true, completedToday: false) }

    var run = 0, previousReal = false
    var usedWeeks = Set<Date>()
    var frozen: [String] = []
    var day = first
    while day <= todayStart {
      let next = cal.date(byAdding: .day, value: 1, to: day) ?? todayStart.addingTimeInterval(86400)
      if days.contains(day) {
        run += 1
        previousReal = true
      } else if day != todayStart {
        // Bugün henüz bitmedi; geçmiş boş gün yalnız tek ve ardından devam edilmişse dondurulur.
        let continued = days.contains(next) || next == todayStart
        if previousReal, continued, !usedWeeks.contains(week(day)) {
          usedWeeks.insert(week(day))
          frozen.append(key(day))
          previousReal = false
        } else {
          run = 0
          previousReal = false
        }
      }
      day = next
    }
    return Result(count: run, frozen: frozen, freezeAvailable: !usedWeeks.contains(week(todayStart)), completedToday: doneToday)
  }
}

// MARK: - Depo

/// Ders durumları, ayarlar ve hedef/seri günlüğü: cihazda, sunucu yok. Anahtarlar `@salah_learn_*_v1`.
/// Genel seriye ve gamification'a dokunmaz (ayrı sayaç).
@MainActor
@Observable
final class LearnProgressStore {
  static let shared = LearnProgressStore(onDayCompleted: {
    guard NotificationStore.shared.preferences.learn.enabled else { return }
    Task { await NotificationStore.shared.reschedule() }
  })

  static let lessonsKey = "@salah_learn_lessons_v1"
  static let settingsKey = "@salah_learn_settings_v1"
  static let activityKey = "@salah_learn_activity_v1"
  /// Silinecek tüm learn anahtarları.
  static var allKeys: [String] { [lessonsKey, settingsKey, activityKey, LearnReviewStore.key, LearnReminder.key] }

  private(set) var lessons: [String: LearnLessonRecord]
  private(set) var settings: LearnSettings
  private(set) var activity: LearnActivityLog
  /// Bu oturumda "Bugün tamam" anı yaşandı mı (hub kutlaması için).
  private(set) var justCompletedToday = false
  @ObservationIgnored private let persists: Bool
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private let onDayCompleted: (() -> Void)?

  init(persists: Bool = true, now: @escaping () -> Date = Date.init, onDayCompleted: (() -> Void)? = nil) {
    self.persists = persists
    self.now = now
    self.onDayCompleted = onDayCompleted
    lessons = persists ? (LocalStore.decode([String: LearnLessonRecord].self, Self.lessonsKey) ?? [:]) : [:]
    settings = persists ? (LocalStore.decode(LearnSettings.self, Self.settingsKey) ?? LearnSettings()) : LearnSettings()
    activity = persists ? (LocalStore.decode(LearnActivityLog.self, Self.activityKey) ?? LearnActivityLog()) : LearnActivityLog()
  }

  // Ders durumu

  static func lessonKey(_ section: LearnSection, _ lessonID: String) -> String { "\(section.rawValue):\(lessonID)" }

  func record(_ section: LearnSection, _ lessonID: String) -> LearnLessonRecord {
    lessons[Self.lessonKey(section, lessonID)] ?? LearnLessonRecord()
  }

  func status(_ section: LearnSection, _ lessonID: String) -> LearnLessonStatus { record(section, lessonID).status }

  func isUnlocked(_ section: LearnSection, _ lessonID: String, order: [String]) -> Bool {
    LearnLessonRules.isUnlocked(lessonID, order: order) { status(section, $0) }
  }

  /// Geçilen ders sayısı; `order` verilirse yalnız o listedeki dersler sayılır (eski sürümün ders kimlikleri hariç).
  func passedCount(_ section: LearnSection, among order: [String]? = nil) -> Int {
    let known = order.map(Set.init)
    return lessons.filter { entry in
      guard entry.key.hasPrefix(section.rawValue + ":"), entry.value.status == .passed else { return false }
      return known?.contains(String(entry.key.dropFirst(section.rawValue.count + 1))) ?? true
    }.count
  }

  func start(_ section: LearnSection, _ lessonID: String) {
    var r = record(section, lessonID)
    guard r.status == .notStarted else { return }
    r.status = .inProgress
    r.lastDate = localDateString(now())
    saveLessons(Self.lessonKey(section, lessonID), r)
    notifyChanged()
  }

  /// Ders bitince: oran >= %80 ise geçildi, değilse "tekrar et" (inProgress). Geçilen ders geri alınmaz.
  func complete(_ section: LearnSection, _ lessonID: String, result: LearnLessonResult) {
    var r = record(section, lessonID)
    r.bestScore = max(r.bestScore, result.ratio)
    r.lastDate = localDateString(now())
    if result.passed { r.status = .passed } else if r.status != .passed { r.status = .inProgress }
    saveLessons(Self.lessonKey(section, lessonID), r)
    notifyChanged()
  }

  // Ayarlar

  var recommendedSection: LearnSection? { settings.level?.startSection }

  func updateSettings(_ change: (inout LearnSettings) -> Void) {
    change(&settings)
    settings.updatedAt = nowMs()
    if persists { LocalStore.encode(settings, for: Self.settingsKey) }
    reevaluateToday()
    notifyChanged()
  }

  /// Ayar zamanını günceller (hatırlatma gibi başka yerde tutulan ayar değişince).
  func touchSettings() {
    settings.updatedAt = nowMs()
    if persists { LocalStore.encode(settings, for: Self.settingsKey) }
  }

  /// Sunucudan gelen birleşmiş durum yerelin yerine geçer (ayar nil ise yerel ayar kalır).
  func replace(lessons: [String: LearnLessonRecord], settings newSettings: LearnSettings?, activity: LearnActivityLog) {
    self.lessons = lessons
    if let newSettings { settings = newSettings }
    self.activity = activity
    guard persists else { return }
    LocalStore.encode(lessons, for: Self.lessonsKey)
    if newSettings != nil { LocalStore.encode(settings, for: Self.settingsKey) }
    saveActivity()
  }

  private func nowMs() -> Int64 { Int64((now().timeIntervalSince1970 * 1000).rounded()) }

  private func notifyChanged() {
    if persists { LearnSync.shared.changed() }
  }

  func finishOnboarding(level: LearnLevel, goalMinutes: Int) {
    updateSettings {
      $0.onboarded = true
      $0.level = level
      $0.goalMinutes = goalMinutes
    }
  }

  // Hedef ve seri

  private var todayKey: String { localDateString(now()) }
  var todaySeconds: Double { activity.seconds[todayKey] ?? 0 }
  var todayMinutes: Int { Int(todaySeconds / 60) }
  var goalSeconds: Double { Double(settings.goalMinutes) * 60 }
  var completedToday: Bool { activity.completed.contains(todayKey) }
  var goalFraction: Double { goalSeconds > 0 ? min(1, todaySeconds / goalSeconds) : 0 }
  var streak: LearnStreak.Result { LearnStreak.evaluate(completed: Set(activity.completed), today: now()) }
  /// Plan imzasına girer: gün tamamlanınca bildirim planı yenilenir.
  var signature: String { "\(completedToday)" }

  /// Aktif süreyi günlüğe ekler (gece yarısında bölünür) ve hedefe ulaşıldıysa günü tamamlar.
  func addActive(from: Date, to: Date, lastInteraction: Date) {
    let parts = LearnActiveTime.segments(from: from, to: to, lastInteraction: lastInteraction)
    guard !parts.isEmpty else { return }
    for part in parts { activity.seconds[part.day, default: 0] += part.seconds }
    // Çok eski günlerin saniye kayıtları atılır (tamamlanan günler seri için kalır).
    if activity.seconds.count > 400 {
      for key in activity.seconds.keys.sorted().dropLast(400) { activity.seconds[key] = nil }
    }
    reevaluateToday()
    saveActivity()
  }

  private func reevaluateToday() {
    guard goalSeconds > 0, todaySeconds >= goalSeconds, !completedToday else { return }
    activity.completed.append(todayKey)
    justCompletedToday = true
    saveActivity()
    onDayCompleted?()
  }

  func acknowledgeCompletion() { justCompletedToday = false }

  // Sıfırlama

  /// Tüm learn anahtarları silinir (ayarlar, dersler, günlük, tekrar destesi, hatırlatma).
  func resetAll() {
    lessons = [:]
    settings = LearnSettings()
    activity = LearnActivityLog()
    justCompletedToday = false
    guard persists else { return }
    LocalStore.remove(Self.lessonsKey, Self.settingsKey, Self.activityKey)
    LocalStore.remove(LearnReviewStore.key, LearnReminder.key)
    // Yol kayıtları da sıfırlanır (Android LearnStore.resetAll ile aynı): Dinlet ilerlemesi ve kutlama işaretleri.
    ReciteProgressStore.shared.reset()
    LocalStore.remove(LearnWeekly.key, LearnUnitCelebration.key)
  }

  private func saveLessons(_ key: String, _ record: LearnLessonRecord) {
    lessons[key] = record
    if persists { LocalStore.encode(lessons, for: Self.lessonsKey) }
  }

  private func saveActivity() {
    if persists { LocalStore.encode(activity, for: Self.activityKey) }
  }
}

/// Ders ve tekrar ekranlarının aktif süre sayacı: ekran önde ve kullanıcı etkileşimdeyken saniye sayar.
@MainActor
final class LearnActiveClock {
  private let store: LearnProgressStore
  private let now: () -> Date
  private var lastTick: Date?
  private(set) var lastInteraction: Date
  private var task: Task<Void, Never>?

  init(store: LearnProgressStore = .shared, now: @escaping () -> Date = Date.init) {
    self.store = store
    self.now = now
    lastInteraction = now()
  }

  var isRunning: Bool { lastTick != nil }

  func start() {
    guard lastTick == nil else { return }
    lastTick = now()
    lastInteraction = now()
    task = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        self?.tick()
      }
    }
  }

  func touch() {
    lastInteraction = now()
  }

  func tick() {
    guard let last = lastTick else { return }
    let n = now()
    store.addActive(from: last, to: n, lastInteraction: lastInteraction)
    lastTick = n
  }

  func stop() {
    tick()
    task?.cancel()
    task = nil
    lastTick = nil
  }
}
