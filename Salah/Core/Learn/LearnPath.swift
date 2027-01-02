import Foundation
import Observation

// Kur'an Öğren yolu (Duolingo tarzı zikzak): ünite gruplama, düğüm durumu, zikzak konumu, ünite tekrarı, haftalık kutlama.
// Saf mantık; görünüm `Features/Learn/LearnPath*.swift`. Ders, tekrar, paket ve tanıma mantığına dokunmaz.

// MARK: - Düğüm ve ünite

enum LearnNodeState: String, Equatable, Sendable { case done, current, open, locked }

/// Düğüm ikonu: harf "Aa", tahta, kelime, mikrofon, tekrar.
enum LearnNodeIcon: Equatable, Sendable { case letter, board, word, mic, review }

struct LearnPathNode: Identifiable, Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    /// Ders kimliği (`LearnSectionProvider.lessonOrder` içinde).
    case lesson(String)
    /// Ünitenin tekrar düğümü.
    case review
    /// Dinlet bölümünün hazır ayet kümesi (Fâtiha 1-7, İhlâs, ...): her ayetin kaydı varsa biter.
    case verses([TopicRef])
    /// Dinlet bölümünün son düğümü: "Başka ayet seç".
    case pick
  }

  var id: String
  var kind: Kind
  var title: String
  var icon: LearnNodeIcon
  /// Premium kilidi (katalog erişimi): kilitliyse açılmaz. İlerleme kilidi (`LearnNodeState.locked`) ayrıdır.
  var isLocked = false

  var lessonID: String? { if case .lesson(let id) = kind { id } else { nil } }
  var isReview: Bool { kind == .review }
}

struct LearnPathUnit: Identifiable, Equatable, Sendable {
  var id: String
  var section: LearnSection
  var title: String
  /// Üniteye ait ders kimlikleri (sıralı).
  var lessonIDs: [String]
  /// Dersler ve (varsa) sondaki tekrar düğümü; Dinlet'te ayetler ve "Başka ayet seç".
  var nodes: [LearnPathNode]
  /// Üniteye ait tekrar kartı öneki ve tek tek kimlikleri.
  var cardPrefixes: [String] = []
  var cardIDs: Set<String> = []
  /// Premium kilidi (katalog erişimi).
  var isLocked = false

  func owns(card id: String) -> Bool { cardIDs.contains(id) || cardPrefixes.contains { id.hasPrefix($0) } }
  var hasReview: Bool { nodes.contains { $0.isReview } }
}

// MARK: - Yol planı

enum LearnPath {
  /// Sık kelime derslerinin ünite başına sayısı.
  static let frequentUnitSize = 5
  /// Tekrar oturumunun kart sınırı.
  static let reviewSessionLimit = 10
  /// Dinlet düğümü: eşleşen kelime oranı bu eşikte biter.
  static let reciteThreshold = 0.8

  /// Bölümün üniteleri; liste, sıra ve erişim katalogdan gelir (`LearnCatalogData`). `surahName`: Kelimeler ünite adları için sure adı.
  static func units(
    _ section: LearnSection, language: String = Localizer.shared.language.rawValue, surahName: (Int) -> String = { "\($0)" },
    catalog: LearnCatalogData = LearnCatalogStore.shared.catalog
  ) -> [LearnPathUnit] {
    func locked(_ unit: String, _ lesson: String? = nil) -> Bool { catalog.isLocked(course: section.rawValue, unit: unit, lesson: lesson) }
    switch section {
    case .elifba, .tajweed:
      let icon: LearnNodeIcon = section == .elifba ? .letter : .board
      let table = LearnDiyanetTajweedMap.table(in: catalog)
      return LearnDiyanetPlan.chapters(section, catalog: catalog).map { entry in
        let unitID = entry.unitID ?? "\(section.rawValue):\(entry.id)"
        let ids = entry.lessons.map(\.id)
        var nodes = entry.lessons.map { ref in
          LearnPathNode(
            id: "\(section.rawValue):\(ref.id)", kind: .lesson(ref.id), title: LearnCatalog.text(ref.lesson.title, language: language) ?? ref.lesson.key, icon: icon,
            isLocked: locked(unitID, ref.id))
        }
        nodes.append(reviewNode(section, unitID, isLocked: locked(unitID)))
        var prefixes: [String] = []
        if section == .elifba {
          prefixes = ["\(section.cardPrefix)\(entry.chapter.key)/"]
        } else {
          prefixes = (table[entry.chapter.key] ?? []).map { "tj:\($0.lesson):" }
        }
        return LearnPathUnit(
          id: unitID, section: section, title: LearnDiyanetPlan.heading(entry, section: section, language: language),
          lessonIDs: ids, nodes: nodes, cardPrefixes: prefixes, isLocked: locked(unitID))
      }
    case .words:
      return wordUnits(surahName: surahName, catalog: catalog, locked: locked)
    case .recite:
      return catalog.units(.recite).compactMap { unit in
        guard case .recite(let presets, let pick) = unit.source else { return nil }
        let unitLocked = locked(unit.id)
        var nodes = reciteSets(presets.map(\.topic)).map { set in
          LearnPathNode(id: "recite:\(set[0].id)", kind: .verses(set), title: "", icon: .mic, isLocked: unitLocked)
        }
        if pick { nodes.append(LearnPathNode(id: "recite:pick", kind: .pick, title: t("learn.path.pickVerse"), icon: .mic, isLocked: unitLocked)) }
        return LearnPathUnit(id: unit.id, section: .recite, title: t("learn.recite.presets"), lessonIDs: [], nodes: nodes, isLocked: unitLocked)
      }
    }
  }

  /// Hazır ayetler düğüm kümeleri: Fâtiha 1-7 tek düğüm, diğer sureler/Âyetü'l-Kürsî birer düğüm (7 düğüm).
  static var reciteSets: [[TopicRef]] { reciteSets(ReciteTargets.presets) }

  static func reciteSets(_ presets: [TopicRef]) -> [[TopicRef]] {
    let fatiha = presets.filter { $0.s == 1 }
    return (fatiha.isEmpty ? [] : [fatiha]) + presets.filter { $0.s != 1 }.map { [$0] }
  }

  /// Dinlet düğümü bitti mi: kümenin her ayeti için eşiği geçen kayıt var.
  static func reciteSetDone(_ set: [TopicRef], done: Set<String>) -> Bool { set.allSatisfy { done.contains($0.id) } }

  private static func wordUnits(surahName: (Int) -> String, catalog: LearnCatalogData, locked: (String, String?) -> Bool) -> [LearnPathUnit] {
    LearnWordsPlan.plan(LearnCatalog.words, catalog: catalog).map { unit in
      var nodes = unit.lessons.map {
        LearnPathNode(id: "words:\($0.id)", kind: .lesson($0.id), title: LearnWordsBuilder.title($0, surahName: surahName), icon: .word, isLocked: locked(unit.id, $0.id))
      }
      nodes.append(reviewNode(.words, unit.id, isLocked: locked(unit.id, nil)))
      let title: String
      switch unit.source {
      case .wordsPrayer(let group, _):
        title = group == "ayat_kursi" ? t("learn.ayatKursi") : LearnWordsPlan.surah(of: group).map(surahName) ?? group
      default:
        let indexes = unit.lessons.compactMap { lesson -> Int? in if case .frequent(let index) = lesson.kind { index } else { nil } }
        title = t("learn.word.freqTitle", ["n": "\(indexes.first ?? 0)-\(indexes.last ?? 0)"])
      }
      return LearnPathUnit(
        id: unit.id, section: .words, title: title, lessonIDs: unit.lessons.map(\.id), nodes: nodes,
        cardIDs: Set(unit.lessons.flatMap { $0.words.map { $0.key.cardID } }), isLocked: locked(unit.id, nil))
    }
  }

  private static func reviewNode(_ section: LearnSection, _ unitID: String, isLocked: Bool = false) -> LearnPathNode {
    LearnPathNode(id: "\(unitID):review", kind: .review, title: t("learn.path.reviewNode"), icon: .review, isLocked: isLocked)
  }

  /// Bölümün düğüm sayısı (ders düğümleri, tekrar düğümleri, Dinlet'te ayetler ve "Başka ayet seç").
  static func nodeCount(_ units: [LearnPathUnit]) -> Int { units.reduce(0) { $0 + $1.nodes.count } }

  // MARK: Durum

  /// Sıralı kilitli bölümlerde düğüm durumu: geçildi = bitti; ilk açık ve geçilmemiş = sıradaki; sonraki açık ama
  /// geçilmemişler = açık; geri kalan = kilitli. Anahtar ders kimliğidir.
  static func lessonStates(order: [String], status: (String) -> LearnLessonStatus) -> [String: LearnNodeState] {
    var out: [String: LearnNodeState] = [:]
    var currentTaken = false
    for id in order {
      if status(id) == .passed {
        out[id] = .done
      } else if LearnLessonRules.isUnlocked(id, order: order, status: status) {
        out[id] = currentTaken ? .open : .current
        currentTaken = true
      } else {
        out[id] = .locked
      }
    }
    return out
  }

  /// Dinlet: kilit yok. Bitenler bitti, ilk bitmemiş sıradaki, geri kalanlar açık.
  static func reciteStates(targets: [String], done: Set<String>) -> [String: LearnNodeState] {
    var out: [String: LearnNodeState] = [:]
    var currentTaken = false
    for id in targets {
      if done.contains(id) { out[id] = .done } else { out[id] = currentTaken ? .open : .current; currentTaken = true }
    }
    return out
  }

  /// Tekrar düğümü: ünitede hiç ders geçilmediyse kilitli, aksi halde açık.
  static func reviewState(_ unit: LearnPathUnit, states: [String: LearnNodeState]) -> LearnNodeState {
    unit.lessonIDs.contains { states[$0] == .done } ? .open : .locked
  }

  static func unitDone(_ unit: LearnPathUnit, states: [String: LearnNodeState]) -> Bool {
    !unit.lessonIDs.isEmpty && unit.lessonIDs.allSatisfy { states[$0] == .done }
  }

  static func doneCount(_ unit: LearnPathUnit, states: [String: LearnNodeState]) -> Int {
    unit.lessonIDs.filter { states[$0] == .done }.count
  }

  // MARK: Zikzak konumu

  /// Düğümün yatay kayması (nokta): sinüs benzeri; 0, +, ++, +, 0, -, --, - ... RTL'de ayna.
  static func xOffset(index: Int, amplitude: Double, rtl: Bool) -> Double {
    let value = sin(Double(index) * .pi / 4) * amplitude
    let rounded = (value * 100).rounded() / 100
    return rtl ? -rounded : rounded
  }

  // MARK: Ünite tekrarı

  /// Ünitenin tekrar oturumu kartları: önce vadesi gelenler, sonra desteden diğer ünite kartları (vade sırasıyla). Boşsa kart yok.
  static func reviewCardIDs(unit: LearnPathUnit, deck: [LearnReview.Card], today: Date, limit: Int = reviewSessionLimit) -> [String] {
    let own = deck.filter { unit.owns(card: $0.id) }
    let due = LearnReview.due(own, today: today)
    let dueIDs = Set(due.map(\.id))
    let rest = own.filter { !dueIDs.contains($0.id) }.sorted { ($0.due, $0.id) < ($1.due, $1.id) }
    return Array((due + rest).prefix(limit).map(\.id))
  }

  /// Kart yoksa: ünitenin geçilmiş (yoksa açık) derslerinden biri; `pick` 0..<count aralığında indeks verir.
  static func practiceLessonID(unit: LearnPathUnit, states: [String: LearnNodeState], pick: (Int) -> Int) -> String? {
    let passed = unit.lessonIDs.filter { states[$0] == .done }
    let open = passed.isEmpty ? unit.lessonIDs.filter { states[$0] == .current || states[$0] == .open } : passed
    guard !open.isEmpty else { return nil }
    return open[min(max(0, pick(open.count)), open.count - 1)]
  }
}

// MARK: - Dinlet ilerlemesi

/// Dinlet düğümü: ayet en az bir kez okunup eşleşen kelime oranı >= %80 ise biter. Yerel kayıt, tanıma mantığına dokunmaz.
@MainActor
@Observable
final class ReciteProgressStore {
  static let shared = ReciteProgressStore()
  static let key = "@salah_learn_recite_done_v1"

  private(set) var best: [String: Double]
  @ObservationIgnored private let persists: Bool

  init(persists: Bool = true) {
    self.persists = persists
    best = persists ? (LocalStore.decode([String: Double].self, Self.key) ?? [:]) : [:]
  }

  static func ratio(_ summary: ReciteAlign.Summary) -> Double {
    summary.expectedCount == 0 ? 0 : Double(summary.matched) / Double(summary.expectedCount)
  }

  static func isDone(ratio: Double) -> Bool { ratio >= LearnPath.reciteThreshold - 1e-9 }

  var doneIDs: Set<String> { Set(best.filter { Self.isDone(ratio: $0.value) }.keys) }

  func record(_ target: TopicRef, summary: ReciteAlign.Summary) {
    let ratio = Self.ratio(summary)
    guard ratio > (best[target.id] ?? -1) else { return }
    best[target.id] = ratio
    if persists {
      LocalStore.encode(best, for: Self.key)
      LearnSync.shared.changed()
    }
  }

  /// Sunucudan gelen birleşmiş kayıt yerelin yerine geçer.
  func replace(_ values: [String: Double]) {
    best = values
    if persists { LocalStore.encode(best, for: Self.key) }
  }

  func reset() {
    best = [:]
    if persists { LocalStore.remove(Self.key) }
  }
}

// MARK: - Haftalık kutlama

/// Haftanın (Pazartesi başlar) 7 günü de hedef tamam (dondurma dahil) ise haftalık kutlama, hafta başına bir kez.
enum LearnWeekly {
  static let key = "@salah_learn_week_celebrated_v1"

  private static func monday(_ base: Calendar) -> Calendar {
    var cal = base
    cal.firstWeekday = 2
    cal.minimumDaysInFirstWeek = 4
    return cal
  }

  static func weekStart(_ date: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> Date {
    let cal = monday(calendar)
    return cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
  }

  /// Haftanın yyyy-MM-dd kimliği (Pazartesi).
  static func weekKey(_ date: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: weekStart(date, calendar: calendar))
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  static func days(of date: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> [String] {
    let cal = monday(calendar)
    let start = weekStart(date, calendar: calendar)
    return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }.map { d in
      let c = cal.dateComponents([.year, .month, .day], from: d)
      return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
  }

  static func isComplete(completed: Set<String>, frozen: [String], today: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> Bool {
    let covered = completed.union(frozen)
    return days(of: today, calendar: calendar).allSatisfy { covered.contains($0) }
  }

  /// Tamam ve bu hafta için daha önce kutlanmadıysa true.
  static func shouldCelebrate(completed: Set<String>, frozen: [String], today: Date, lastCelebrated: String?, calendar: Calendar = PrayerZone.deviceCalendar) -> Bool {
    isComplete(completed: completed, frozen: frozen, today: today, calendar: calendar) && lastCelebrated != weekKey(today, calendar: calendar)
  }
}

// MARK: - Ünite kutlaması

/// Ünite kutlaması bir kez: kutlanan ünite kimlikleri yerel kayıtta.
enum LearnUnitCelebration {
  static let key = "@salah_learn_units_celebrated_v1"
  static func celebrated() -> Set<String> { Set(LocalStore.decode([String].self, key) ?? []) }
  static func shouldCelebrate(_ id: String, celebrated: Set<String>) -> Bool { !celebrated.contains(id) }
  static func mark(_ id: String) {
    LocalStore.encode(Array(celebrated().union([id])), for: key)
    LearnSync.shared.changed()
  }
}

// MARK: - Tercihler

/// Yol ekranı tercihleri: son seçilen bölüm ve ses efektleri.
@MainActor
@Observable
final class LearnPathPrefs {
  static let shared = LearnPathPrefs()
  static let sectionKey = "@salah_learn_path_section_v1"
  static let soundsKey = "@salah_learn_sounds_off_v1"

  var section: LearnSection? {
    didSet { LocalStore.set(section?.rawValue, for: Self.sectionKey) }
  }
  var soundsOn: Bool {
    didSet { LocalStore.set(soundsOn ? nil : "1", for: Self.soundsKey) }
  }

  /// Kurs açıldı: bu cihazda ve hesapta son çalışılan kurs olur.
  func select(_ next: LearnSection) {
    section = next
    guard let user = AuthStore.shared.user else { return }
    LearnFocusSync.write([LearnFocusSync.coursePrefix + next.rawValue: String(Int(Date().timeIntervalSince1970))], user: user.id)
    LearnSync.shared.changed()
  }

  private init() {
    section = LocalStore.string(Self.sectionKey).flatMap(LearnSection.init(rawValue:))
    soundsOn = LocalStore.string(Self.soundsKey) == nil
  }
}
