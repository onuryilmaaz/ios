import Foundation

/// İbadet sekmesindeki istatistikler (ısı haritası, haftalık/aylık özet, hatim).
/// Son veri cihazda saklanır (`@salah_insights_cache`). Sunucuda uç yoksa (404)
/// bölüm gizlenir. RN: modules/insights/insights.store.ts
///
/// Premium şu an kapalı (`PREMIUM_ENABLED=false`); tüm uçlar herkese açık.
@Observable
final class InsightsStore {
  static let shared = InsightsStore()

  struct HistoryDay: Codable, Equatable, Sendable {
    var date: String
    var count: Int
    var kaza: Int?
  }

  /// İbadet Defteri'ne girilen nafile namazlar (gün başına kayıt ve toplam rekat).
  struct NafileDay: Codable, Equatable, Sendable {
    var date: String
    var count: Int
    var rakaat: Int
  }

  struct History: Codable, Equatable, Sendable {
    var from: String
    var to: String
    var days: [HistoryDay]
    var ozelGun: [String]
    /// Eski sunucuda yok.
    var nafile: [NafileDay]?
  }

  struct Recap: Codable, Equatable, Sendable {
    var period: String
    var from: String
    var to: String
    var days: Int
    var prayers: Int
    var possiblePrayers: Int
    var kaza: Int
    var perfectDays: Int
    var byPrayerTime: [String: Int]
    var quranPages: Int
    var activities: [String: Int]
    var currentStreak: Int?
    var highestStreak: Int?
  }

  struct QuranProgress: Codable, Equatable, Sendable {
    var totalPages: Int
    var completedHatims: Int
    var currentPages: Int
    var pagesPerHatim: Int
  }

  enum Period: String, Sendable { case week, month }

  private struct Persisted: Codable {
    var history: History?
    var recaps: [String: Recap]?
    var quran: QuranProgress?
  }

  private struct Envelope: Codable {
    var state: Persisted
    var version: Int = 0
  }

  private static let cacheKey = "@salah_insights_cache"

  private var savedHistory: History?
  private(set) var history: History? {
    get { PlusFeature.insights.locked ? nil : savedHistory }
    set { savedHistory = newValue }
  }
  private(set) var recaps: [String: Recap] = [:]
  private var savedQuran: QuranProgress?
  private(set) var quran: QuranProgress? {
    get { PlusFeature.insights.locked ? nil : savedQuran }
    set { savedQuran = newValue }
  }
  private(set) var unavailable = false

  private init() {
    if let env = LocalStore.decode(Envelope.self, Self.cacheKey) {
      history = env.state.history
      recaps = env.state.recaps ?? [:]
      quran = env.state.quran
    }
  }

  /// Çıkışta önceki kullanıcının özet ve geçmiş verisi temizlenir.
  func reset() {
    history = nil
    recaps = [:]
    quran = nil
    unavailable = false
    LocalStore.remove(Self.cacheKey)
  }

  func recap(_ period: Period) -> Recap? { period == .month && PlusFeature.insights.locked ? nil : recaps[period.rawValue] }

  func fetchAll() async {
    guard AuthStore.shared.isAuthenticated else { return }
    let owner = AuthStore.shared.user?.id
    // Dört uç paralel; Task'lar ana aktörde kalır (sonuçlar doğrudan store'a yazılır).
    let tasks = [
      Task { await load("/gamification/recap?period=week", Recap.self, owner: owner) { self.recaps["week"] = $0 } },
      Task { await load("/gamification/recap?period=month", Recap.self, owner: owner) { self.recaps["month"] = $0 } },
      Task { await load("/gamification/history?days=371", History.self, owner: owner) { self.history = $0 } },
      Task { await load("/gamification/quran-progress", QuranProgress.self, owner: owner) { self.quran = $0 } },
    ]
    for task in tasks { await task.value }
    guard AuthStore.shared.user?.id == owner else { return }
    LocalStore.encode(Envelope(state: Persisted(history: history, recaps: recaps, quran: quran)), for: Self.cacheKey)
    // Hatim tamamlandıysa olumlu an: değerlendirme penceresi (kendi sınırları var).
    if let quran, AuthStore.shared.isAuthenticated { StoreReview.hatimsChanged(quran.completedHatims) }
  }

  private struct Response<D: Decodable>: Decodable {
    var success: Bool?
    var data: D?
  }

  private func load<T: Decodable>(_ path: String, _ type: T.Type, owner: String?, apply: (T) -> Void) async {
    do {
      let res = try await APIClient.shared.get(path, as: Response<T>.self)
      guard AuthStore.shared.user?.id == owner else { return }
      if res.success == true, let data = res.data {
        apply(data)
        unavailable = false
      }
    } catch {
      if AuthStore.shared.user?.id == owner, (error as? APIError)?.status == 404 { unavailable = true }
    }
  }

  #if DEBUG
  /// Mağaza görseli fikstürü: 12 aylık geçmiş, haftalık/aylık özet ve hatim ilerlemesi (yalnız bellek).
  func preview(history: History, recaps: [String: Recap], quran: QuranProgress) {
    self.history = history
    self.recaps = recaps
    self.quran = quran
    unavailable = false
  }
  #endif
}

/// Isı haritası hesapları. RN: modules/insights/heatmap.ts
enum Heatmap {
  struct Cell: Equatable {
    let date: String
    let count: Int
    let ozelGun: Bool
    /// Bugünden sonraki (son sütunun boş kalan) günler.
    let future: Bool
    /// O gün kaydedilen nafile namaz sayısı.
    var nafile: Int = 0
  }

  struct Column: Equatable {
    /// Pazartesi … Pazar
    let cells: [Cell]
    /// Bu sütunda yeni bir ay başlıyorsa ayın indeksi (0-11).
    let monthStart: Int?
  }

  /// `weeks` sütun; son sütun bugünün haftası.
  static func build(_ history: InsightsStore.History, weeks: Int = 53) -> [Column] {
    let cal = PrayerZone.deviceCalendar
    let counts = Dictionary(history.days.map { ($0.date, $0.count) }, uniquingKeysWith: { a, _ in a })
    let ozel = Set(history.ozelGun)
    let nafile = Dictionary((history.nafile ?? []).map { ($0.date, $0.count) }, uniquingKeysWith: { a, _ in a })
    guard let today = parse(history.to) else { return [] }
    let mondayOffset = (cal.component(.weekday, from: today) + 5) % 7
    let start = cal.date(byAdding: .day, value: -mondayOffset - (weeks - 1) * 7, to: today)!

    var columns: [Column] = []
    var prevMonth = -1
    for w in 0..<weeks {
      let cells = (0..<7).map { r -> Cell in
        let d = cal.date(byAdding: .day, value: w * 7 + r, to: start)!
        let key = localDateString(d)
        return Cell(date: key, count: counts[key] ?? 0, ozelGun: ozel.contains(key), future: d > today, nafile: nafile[key] ?? 0)
      }
      let month = cal.component(.month, from: parse(cells[0].date)!) - 1
      columns.append(Column(cells: cells, monthStart: month != prevMonth && w > 0 ? month : nil))
      prevMonth = month
    }
    return columns
  }

  /// 0 boş, 1: 1-2 vakit, 2: 3-4 vakit, 3: beş vakit.
  static func level(_ count: Int) -> Int {
    count >= 5 ? 3 : count >= 3 ? 2 : count >= 1 ? 1 : 0
  }

  static func summarize(_ history: InsightsStore.History) -> (prayers: Int, perfectDays: Int, nafileRakaat: Int) {
    (history.days.reduce(0) { $0 + $1.count }, history.days.filter { $0.count >= 5 }.count,
     (history.nafile ?? []).reduce(0) { $0 + $1.rakaat })
  }

  /// "YYYY-MM-DD" → yerel gün.
  static func parse(_ ymd: String) -> Date? {
    let p = ymd.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3 else { return nil }
    return PrayerZone.deviceCalendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
  }
}


struct WorshipGoal {
  var type: ActivityType = .quran
  var days = 7
  var target = 7

  var encoded: String { [type.rawValue, String(days), String(target)].joined(separator: "|") }

  static func decode(_ value: String?) -> Self? {
    guard let parts = value?.components(separatedBy: "|"), parts.count == 3,
          let type = ActivityType(rawValue: parts[0]), let days = Int(parts[1]), [7, 30].contains(days),
          let target = Int(parts[2]), (1...9999).contains(target) else { return nil }
    return Self(type: type, days: days, target: target)
  }

  func count(_ recap: InsightsStore.Recap) -> Int {
    type == .quran ? recap.quranPages : recap.activities[type.rawValue] ?? 0
  }

  func suggestion(done: Int, monthly: Int, loggedToday: Bool) -> Int? {
    guard !loggedToday, done < target else { return nil }
    return min(target - done, max(1, (monthly + 29) / 30))
  }

  static func daysLeft(remaining: Int, monthly: Int) -> Int? {
    guard remaining > 0, monthly > 0 else { return nil }
    return (remaining * 30 + monthly - 1) / monthly
  }
}
