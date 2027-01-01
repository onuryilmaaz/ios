import Foundation
import Observation

/// Kur'an Öğren aralıklı tekrar kuralları: ezberdeki Leitner ile aynı aralıklar (1, 2, 4, 7, 15, 30 gün; zorlanınca yarı,
/// unutunca baştan). Ezber modülüne bağlı değil; kural fonksiyonu kopyadır, davranış `HifzPlan` ile aynı olmalı (test denetler).
/// Kart içeriğini bölümler sağlar (`LearnSectionProvider.reviewCard`); burada yalnız kimlik ve zamanlama var.
enum LearnReview {
  static let intervals = [1, 2, 4, 7, 15, 30]
  static let defaultNewPerDay = 10

  struct Card: Codable, Equatable, Sendable, Identifiable {
    /// Bölüm önekli kimlik: `tj:ghunnah:112:3`, `w:lemma:<id>`, `eb:s.be.a`.
    var id: String
    var box = 0
    /// Tekrar günü, yyyy-MM-dd.
    var due: String
    /// Kartın desteye eklendiği gün (günlük yeni kart sınırı için).
    var added: String
    var reviews = 0
    var lapses = 0
  }

  enum Rating: Sendable { case remembered, hard, forgot }

  static func day(_ d: Date, plus days: Int = 0) -> String {
    localDateString(Calendar.current.date(byAdding: .day, value: days, to: d) ?? d)
  }

  static func rate(_ card: Card, _ rating: Rating, today: Date) -> Card {
    var c = card
    c.reviews += 1
    switch rating {
    case .remembered:
      c.box = min(c.box + 1, intervals.count - 1)
      c.due = day(today, plus: intervals[c.box])
    case .hard:
      c.due = day(today, plus: max(1, intervals[c.box] / 2))
    case .forgot:
      c.box = 0
      c.lapses += 1
      c.due = day(today, plus: 1)
    }
    return c
  }

  /// Bugün (ve gecikmiş) tekrar edilecekler: önce en çok gecikmiş, eşitlikte kimlik sırası.
  static func due(_ cards: [Card], today: Date) -> [Card] {
    let t = day(today)
    return cards.filter { $0.due <= t }.sorted { ($0.due, $0.id) < ($1.due, $1.id) }
  }

  /// Bugün desteye eklenen kart sayısı.
  static func addedToday(_ cards: [Card], today: Date) -> Int {
    let t = day(today)
    return cards.filter { $0.added == t }.count
  }

  /// Yeni kartlar: zaten destede olanlar atlanır, günlük sınırı aşan kısım eklenmez (sonra eklenir).
  static func add(_ cards: [Card], ids: [String], today: Date, limit: Int = defaultNewPerDay) -> [Card] {
    var existing = Set(cards.map(\.id))
    var room = max(0, limit - addedToday(cards, today: today))
    var out = cards
    for id in ids where room > 0 && existing.insert(id).inserted {
      out.append(Card(id: id, due: day(today), added: day(today)))
      room -= 1
    }
    return out
  }
}

/// Tekrar destesi: cihazda (`@salah_learn_review_v1`).
@MainActor
@Observable
final class LearnReviewStore {
  static let shared = LearnReviewStore()
  static let key = "@salah_learn_review_v1"

  private(set) var cards: [LearnReview.Card]
  @ObservationIgnored private let persists: Bool
  @ObservationIgnored private let now: () -> Date

  init(persists: Bool = true, now: @escaping () -> Date = Date.init) {
    self.persists = persists
    self.now = now
    cards = persists ? (LocalStore.decode([LearnReview.Card].self, Self.key) ?? []) : []
  }

  func due() -> [LearnReview.Card] { LearnReview.due(cards, today: now()) }
  var dueCount: Int { due().count }

  /// Eklenen kart sayısını döndürür; günlük sınır `limit`.
  @discardableResult
  func add(_ ids: [String], limit: Int? = nil) -> Int {
    let before = cards.count
    let cap = limit ?? LearnProgressStore.shared.settings.newCardsPerDay
    save(LearnReview.add(cards, ids: ids, today: now(), limit: cap))
    return cards.count - before
  }

  func rate(_ id: String, _ rating: LearnReview.Rating) {
    save(cards.map { $0.id == id ? LearnReview.rate($0, rating, today: now()) : $0 })
  }

  /// Yalnız vakti gelmiş kart değerlendirilir (ders yeniden oynanınca ikinci kez işlenmez).
  func rateIfDue(_ id: String, _ rating: LearnReview.Rating) {
    if due().contains(where: { $0.id == id }) { rate(id, rating) }
  }

  /// Sunucudan gelen birleşmiş deste yerelin yerine geçer.
  func replace(_ list: [LearnReview.Card]) {
    cards = list
    if persists { LocalStore.encode(list, for: Self.key) }
  }

  func reset() {
    cards = []
    if persists { LocalStore.remove(Self.key) }
  }

  private func save(_ list: [LearnReview.Card]) {
    cards = list
    if persists {
      LocalStore.encode(list, for: Self.key)
      LearnSync.shared.changed()
    }
  }
}

/// Tekrar kartının ekrana hazır hali (önce soru, sonra cevap).
struct LearnReviewCard: Equatable, Sendable {
  var id: String
  var prompt: String?
  var arabic: String?
  var audio: LearnAudio?
  var answer: String
  var answerArabic: String?
  /// Ayet kartı (tecvid): hedef sınıf vurgulu ayet ve ayet sesi.
  var verse: LearnVerse? = nil
  /// Okunuş kartı: cevap Latin okunuş (soldan sağa); ses yalnız cevap açılınca gösterilir.
  var isReading = false
}
