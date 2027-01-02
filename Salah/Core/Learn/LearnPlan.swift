import Foundation
import Observation

// Kur'an Öğren tek eğitim planı (sözleşme: .orkestra/ogren-plan-sozlesme.md): aşama çözümü, geçerli aşama, yerleştirme,
// geçiş, kayıt. Aşamalar `learn-plan.json`, üniteler ve dersler katalogdan (`LearnPath.units`) gelir.
// Android ile aynı davranış. Ders motoru, katalog ve tekrar mantığına dokunmaz.

// MARK: - Veri (learn-plan.json)

struct LearnPlanData: Decodable, Sendable {
  struct Recite: Decodable, Sendable, Equatable {
    var s: Int
    var a: Int
    var to: Int
  }
  struct Group: Decodable, Sendable {
    var unit: String
    /// nil: ünitenin bütün dersleri.
    var lessons: [String]?
    var recite: Recite?
    /// Dile göre ünite adı; yoksa katalogdaki ad.
    var title: [String: String]?
  }
  struct Stage: Decodable, Sendable {
    var id: String
    var glyph: String
    var catchAll: [String]
    var groups: [Group]
  }
  struct Option: Decodable, Sendable {
    var tr: String?
    var latin: String?
    var ar: String?
    var ur: String?

    /// Dil ur, ar, tr ise o alan; diğerleri Latin. Alan yoksa Latin (Türkçe de yoksa o).
    func text(language: String) -> String {
      let own: String? =
        switch language {
        case "ur": ur
        case "ar": ar
        case "tr": tr
        default: latin
        }
      return own ?? latin ?? tr ?? ""
    }
  }
  struct Question: Decodable, Sendable {
    var ar: String
    var answer: Int
    var options: [Option]
  }
  /// `ar` üç parçadır, orta parça renklenir; seçenekler `learn-tajweed.json` kural kimlikleri.
  struct RuleQuestion: Decodable, Sendable {
    var ar: [String]
    var answer: Int
    var options: [String]
  }
  struct Start: Decodable, Sendable {
    struct Fluent: Decodable, Sendable {
      var none: String
      var some: String
      var fluent: String
    }
    var none: String
    var some: String
    var fluent: Fluent
  }
  struct Placement: Decodable, Sendable {
    var passAt: Int
    var start: Start
    var check: [String: String]
    var letters: [Question]
    var words: [Question]
    var rules: [RuleQuestion]
  }

  var about: [String]
  var stages: [Stage]
  var placement: Placement

  static let bundled: LearnPlanData =
    LearnCatalog.load(LearnPlanData.self, "learn-plan")
    ?? LearnPlanData(
      about: [], stages: [],
      placement: .init(
        passAt: 4, start: .init(none: "letters", some: "vowels", fluent: .init(none: "surahs", some: "tajweed", fluent: "fluent")),
        check: [:], letters: [], words: [], rules: []))
}

enum LearnCheckKind: String, Equatable, Sendable { case letters, words, rules }

// MARK: - Çözülmüş plan

struct LearnPlanLesson: Equatable, Identifiable, Sendable {
  var section: LearnSection
  var lessonID: String
  var title: String
  /// Premium/katalog kilidi. Sıra kilidi yoktur.
  var isLocked = false
  /// `<bölüm>:<ders>` (ilerleme kaydının anahtarı).
  var id: String { "\(section.rawValue):\(lessonID)" }
}

struct LearnPlanUnit: Equatable, Identifiable, Sendable {
  var id: String
  var section: LearnSection
  var title: String
  var lessons: [LearnPlanLesson]
  /// Dinletme satırının ayet aralığı (sayılmaz).
  var recite: TopicRef?

  func done(_ passed: Set<String>) -> Int { lessons.filter { passed.contains($0.id) }.count }
}

struct LearnPlanStage: Equatable, Identifiable, Sendable {
  var id: String
  /// 1...6; bölüm kapalıyken de değişmez.
  var number: Int
  var glyph: String
  var units: [LearnPlanUnit]

  var lessons: [LearnPlanLesson] { units.flatMap(\.lessons) }
  func isFinished(_ passed: Set<String>) -> Bool { lessons.allSatisfy { passed.contains($0.id) } }

  var titleKey: String { "learn.plan.\(id)" }
  var subKey: String { id == "tajweed" ? "learn.plan.tajweedStageSub" : "learn.plan.\(id)Sub" }
}

struct LearnPlan: Equatable, Sendable {
  /// Bütün aşama kimlikleri sırayla (görünmeyenler dahil): numara ve başlangıç buradan.
  var order: [String]
  /// Dersi olan aşamalar.
  var stages: [LearnPlanStage]
  /// Kaynak metinler (sayılmaz).
  var about: [LearnPlanUnit]

  func stage(_ id: String) -> LearnPlanStage? { stages.first { $0.id == id } }
  func number(of id: String) -> Int? { order.firstIndex(of: id).map { $0 + 1 } }

  /// Başlangıçtan itibaren dersi bitmemiş ilk aşama; nil: plan bitti.
  func current(start: String, passed: Set<String>) -> LearnPlanStage? {
    let from = number(of: start) ?? 1
    return stages.first { $0.number >= from && !$0.isFinished(passed) }
  }

  // MARK: Çözüm

  /// `units`: katalogun Okuma, Tecvid ve Kelimeler üniteleri (sıralı). `isOn` false olan bölümün grupları çıkar.
  static func resolve(_ data: LearnPlanData, units: [LearnPathUnit], language: String = "tr", isOn: (LearnSection) -> Bool = { _ in true }) -> LearnPlan {
    let available = units.filter { isOn($0.section) }
    let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var used = Set<String>()

    func lessons(_ unit: LearnPathUnit) -> [LearnPlanLesson] {
      unit.nodes.compactMap { node in
        guard let id = node.lessonID else { return nil }
        return LearnPlanLesson(section: unit.section, lessonID: id, title: node.title, isLocked: node.isLocked || unit.isLocked)
      }
    }
    func take(_ unitID: String, only ids: [String]?, recite: LearnPlanData.Recite?, title: [String: String]? = nil) -> LearnPlanUnit? {
      guard let unit = byID[unitID] else { return nil }
      var list = lessons(unit)
      if let ids { list = ids.compactMap { id in list.first { $0.lessonID == id } } }
      list = list.filter { used.insert($0.id).inserted }
      guard !list.isEmpty else { return nil }
      let name = title?[language] ?? title?["en"] ?? unit.title
      // Kitap numaralı ders adı ("8. DERS: DAMME") yerine ünitenin temiz adı.
      if title != nil {
        for i in list.indices where list[i].title.range(of: #"^\s*(\d+\.|Lesson\s+\d+)"#, options: .regularExpression) != nil { list[i].title = name }
      }
      return LearnPlanUnit(
        id: unit.id, section: unit.section, title: name, lessons: list,
        recite: recite.map { TopicRef(s: $0.s, a: $0.a, to: $0.to) })
    }

    var stageUnits = data.stages.map { stage in stage.groups.compactMap { take($0.unit, only: $0.lessons, recite: $0.recite, title: $0.title) } }
    let about = data.about.compactMap { take($0, only: nil, recite: nil) }

    // Planda yazılmamış ünite ve dersler eşleşen aşamanın sonuna.
    for unit in available {
      let rest = lessons(unit).filter { !used.contains($0.id) }
      guard !rest.isEmpty, let index = data.stages.firstIndex(where: { $0.catchAll.contains(catchToken(unit)) }) else { continue }
      rest.forEach { used.insert($0.id) }
      if let at = stageUnits[index].firstIndex(where: { $0.id == unit.id }) {
        stageUnits[index][at].lessons += rest
      } else {
        stageUnits[index].append(LearnPlanUnit(id: unit.id, section: unit.section, title: unit.title, lessons: rest))
      }
    }

    let stages = data.stages.enumerated().compactMap { i, stage -> LearnPlanStage? in
      stageUnits[i].isEmpty ? nil : LearnPlanStage(id: stage.id, number: i + 1, glyph: stage.glyph, units: stageUnits[i])
    }
    return LearnPlan(order: data.stages.map(\.id), stages: stages, about: about)
  }

  private static func catchToken(_ unit: LearnPathUnit) -> String {
    switch unit.section {
    case .words: unit.id.hasPrefix("words:frequent") ? "words-frequent" : "words-prayer"
    default: unit.section.rawValue
    }
  }

  // MARK: Yerleştirme

  static func startStage(level: LearnLevel, tajweed: LearnLevel?, placement: LearnPlanData.Placement) -> String {
    switch level {
    case .none: placement.start.none
    case .some: placement.start.some
    case .fluent:
      switch tajweed ?? LearnLevel.none {
      case .none: placement.start.fluent.none
      case .some: placement.start.fluent.some
      case .fluent: placement.start.fluent.fluent
      }
    }
  }

  static func checkKind(_ stage: String, placement: LearnPlanData.Placement) -> LearnCheckKind? {
    placement.check[stage].flatMap(LearnCheckKind.init(rawValue:))
  }

  static func passesCheck(correct: Int, placement: LearnPlanData.Placement) -> Bool { correct >= placement.passAt }

  /// Zayıf kontrolde önerilen aşama: bir önceki.
  static func previous(of stage: String, order: [String]) -> String {
    guard let i = order.firstIndex(of: stage), i > 0 else { return stage }
    return order[i - 1]
  }

  // MARK: Geçiş

  /// Kayıt yokken: geçilmiş ders varsa en son tarihli dersin aşaması (eşit tarihte en yükseği), yoksa seviye cevabı.
  func migratedStart(lessons: [String: LearnLessonRecord], level: LearnLevel?) -> String {
    let latest = stages.flatMap { stage in
      stage.lessons.compactMap { lesson -> (date: String, number: Int, id: String)? in
        guard let record = lessons[lesson.id], record.status == .passed else { return nil }
        return (record.lastDate, stage.number, stage.id)
      }
    }.max { ($0.date, $0.number) < ($1.date, $1.number) }
    if let latest { return latest.id }
    return switch level ?? LearnLevel.none {
    case .none: "letters"
    case .some: "vowels"
    case .fluent: "surahs"
    }
  }

  /// Hero'daki ders adı: "Uygulama" gibi tek başına anlaşılmayan adın önüne ünite gelir.
  static func lessonTitle(_ lesson: LearnPlanLesson, in unit: LearnPlanUnit?) -> String {
    guard let unit, lesson.section != .words, !lesson.title.contains(unit.title) else { return lesson.title }
    return unit.lessons.first?.id == lesson.id || unit.title.contains(lesson.title) ? unit.title : "\(unit.title): \(lesson.title)"
  }

  // MARK: Derin bağlantı

  /// `salah://ogren/<bölüm>`: ana ekranın üstüne açılacak rotalar.
  func routes(for section: LearnSection, current: LearnPlanStage?) -> [LearnRoute] {
    switch section {
    case .elifba:
      if let current, current.number <= 3 { return [] }
      return [.stage(order.first ?? "letters")]
    case .tajweed: return [.stage("tajweed")]
    case .words: return [.stage("surahs")]
    case .recite: return [.section(.recite)]
    }
  }

  // MARK: Ana ekrandaki sure metni

  enum HeroWord: Equatable, Sendable { case read, next, rest }

  /// Kelime durumları: geçilen derslerin kelimeleri okunmuş, sıradaki dersinkiler vurgulu, kalanlar soluk.
  static func heroStates(lemmas: [String?], passed: Set<String>, next: Set<String>) -> [HeroWord] {
    lemmas.map { lemma in
      guard let lemma else { return .rest }
      return passed.contains(lemma) ? .read : next.contains(lemma) ? .next : .rest
    }
  }

  /// Uzun surede sıradaki kelimeyi içeren pencere.
  static func heroWindow(_ states: [HeroWord], limit: Int = 30) -> Range<Int> {
    guard states.count > limit else { return 0..<states.count }
    let anchor = states.firstIndex(of: .next) ?? states.firstIndex(of: .rest) ?? 0
    let lower = max(0, min(anchor - limit / 4, states.count - limit))
    return lower..<(lower + limit)
  }
}

// MARK: - Anlık durum

/// Plan, başlangıç ve geçilmiş dersler birlikte.
struct LearnPlanState: Equatable, Sendable {
  var plan: LearnPlan
  var start: String
  var passed: Set<String>

  var current: LearnPlanStage? { plan.current(start: start, passed: passed) }
  var nextLesson: LearnPlanLesson? { current?.lessons.first { !passed.contains($0.id) } }
  var finishedIDs: Set<String> { Set(plan.stages.filter { $0.isFinished(passed) }.map(\.id)) }

  /// Geçerliden sonraki aşamalar.
  var later: [LearnPlanStage] {
    guard let current else { return [] }
    return plan.stages.filter { $0.number > current.number }
  }

  /// Geçerliden öncekiler; plan bitince hepsi.
  var known: [LearnPlanStage] {
    guard let current else { return plan.stages }
    return plan.stages.filter { $0.number < current.number }
  }

  /// "Bu aşamada" ünite listesinde sıradaki dersi barındıran ünite.
  var nextUnit: LearnPlanUnit? {
    guard let nextLesson else { return nil }
    return current?.units.first { $0.lessons.contains { $0.id == nextLesson.id } }
  }

  @MainActor
  static func live(surahName: (Int) -> String = { "\($0)" }) -> LearnPlanState {
    let units = [LearnSection.elifba, .tajweed, .words].flatMap { LearnPath.units($0, surahName: surahName) }
    let plan = LearnPlan.resolve(LearnPlanData.bundled, units: units, language: Localizer.shared.language.rawValue) {
      AppControlStore.shared.isOn($0.module) && LearnProviders.shared.isAvailable($0)
    }
    let progress = LearnProgressStore.shared
    var passed = Set(progress.lessons.filter { $0.value.status == .passed }.keys)
    var start = LearnPlanStore.shared.record ?? plan.migratedStart(lessons: progress.lessons, level: progress.settings.level)
    #if DEBUG
      // -SalahDebugLearnPlan <aşama> [-SalahDebugLearnPlanDone N]: bellekte başlangıç aşaması ve aşamanın ilk N dersi (kaydedilmez).
      if let debug = DebugLaunch.learnPlan {
        start = debug
        let done = UserDefaults.standard.integer(forKey: "SalahDebugLearnPlanDone")
        passed.formUnion((plan.stage(debug)?.lessons ?? []).prefix(max(0, done)).map(\.id))
      }
    #endif
    return LearnPlanState(plan: plan, start: start, passed: passed)
  }
}

extension DebugLaunch {
  /// -SalahDebugLearnPlan <letters|vowels|joining|surahs|tajweed|fluent> (yalnız Debug).
  static var learnPlan: String? {
    #if DEBUG
      return UserDefaults.standard.string(forKey: "SalahDebugLearnPlan")
    #else
      return nil
    #endif
  }
}

// MARK: - Kayıt

/// Plan başlangıcı. Hesaplıda `@salah_learn_focus_v1_<kullanıcı>.plan.<aşama>` = seçildiği an (saniye), en yenisi geçerli
/// (`LearnFocusSync` ile eşitlenir). Girişsizde cihazda `<aşama>|<an>`; giriş yapınca hesaba taşınır.
@MainActor
@Observable
final class LearnPlanStore {
  static let shared = LearnPlanStore()
  static let guestKey = "@salah_learn_plan_guest_v1"

  /// Kayıt değişince ekranlar yenilenir.
  private(set) var revision = 0

  func changed() { revision += 1 }

  /// Geçerli kayıtlı başlangıç; yoksa nil.
  var record: String? {
    _ = revision
    guard let user = AuthStore.shared.user?.id else { return Self.guest(LocalStore.string(Self.guestKey))?.stage }
    Self.adopt(user: user)
    return LearnFocusSync.latestPlan(LearnFocusSync.read(user))
  }

  /// Yalnız onboarding sonunda ve "Buradan devam et"te çağrılır.
  func setStart(_ stage: String, now: Date = Date()) {
    let at = String(Int(now.timeIntervalSince1970))
    if let user = AuthStore.shared.user?.id {
      LocalStore.set(nil, for: Self.guestKey)
      LearnFocusSync.write([LearnFocusSync.planPrefix + stage: at], user: user)
      LearnSync.shared.changed()
    } else {
      LocalStore.set("\(stage)|\(at)", for: Self.guestKey)
    }
    changed()
  }

  /// Eski kullanıcının hesaplanan başlangıcı bir kez, en eski anla yazılır: sonradan eski bir dersi tekrar etmek planı kaydırmaz,
  /// herhangi bir gerçek seçim ise bunu ezer.
  func pinMigrated(_ stage: String) {
    guard record == nil else { return }
    setStart(stage, now: Date(timeIntervalSince1970: 1_000_000))
  }

  static func guest(_ raw: String?) -> (stage: String, at: Int)? {
    let parts = (raw ?? "").split(separator: "|").map(String.init)
    guard parts.count == 2, let at = Int(parts[1]) else { return nil }
    return (parts[0], at)
  }

  /// Girişsizken yapılan seçimin hesaba yazılacak hali; hesapta daha yeni bir seçim varsa o geçerli kalır.
  static func adoption(guest raw: String?, local: [String: String]) -> [String: String] {
    guard let guest = guest(raw) else { return [:] }
    let name = LearnFocusSync.planPrefix + guest.stage
    guard guest.at > (local[name].flatMap(Int.init) ?? 0) else { return [:] }
    return [name: String(guest.at)]
  }

  static func adopt(user: String) {
    guard let raw = LocalStore.string(guestKey) else { return }
    LearnFocusSync.write(adoption(guest: raw, local: LearnFocusSync.read(user)), user: user)
    LocalStore.set(nil, for: guestKey)
  }
}
