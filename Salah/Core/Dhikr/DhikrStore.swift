import Foundation
import Observation
import WidgetKit

/// Zikirler. Arapça metin `DhikrShared`'da; ad, okunuş ve anlam dil dosyalarında (`dhikr.items.<id>`).
struct DhikrItem: Equatable, Sendable, Identifiable {
  let id: String
  let arabic: String
  /// Serbest zikirde varsayılan hedef.
  let target: Int
  /// Kullanıcının kendi zikri: ad ve not kullanıcıdan gelir (dil dosyasında karşılığı yok).
  var custom: DhikrShared.CustomItem? = nil

  var isCustom: Bool { custom != nil }
  /// Seçili dilde ad (özel zikirde kullanıcının yazdığı).
  var displayName: String { custom?.name ?? t("dhikr.items.\(id).name") }

  init(id: String, arabic: String, target: Int, custom: DhikrShared.CustomItem? = nil) {
    self.id = id
    self.arabic = arabic
    self.target = target
    self.custom = custom
  }

  static func from(_ c: DhikrShared.CustomItem) -> DhikrItem { .init(id: c.id, arabic: "", target: 33, custom: c) }

  static let all: [DhikrItem] = DhikrShared.items.map { .init(id: $0.id, arabic: DhikrShared.arabic[$0.id] ?? "", target: $0.target) }
  /// Tesbihatın son adımı (bir kez).
  static let tesbihatClosing = DhikrItem(id: "tesbihatClosing", arabic: DhikrShared.arabic["tesbihatClosing"] ?? "", target: 1)

  static func find(_ id: String) -> DhikrItem? { (all + [tesbihatClosing]).first { $0.id == id } }
}

/// Kurallar `DhikrShared`'da (widget ile ortak); burada uygulamanın kullandığı adlar.
enum DhikrPlan {
  typealias Tesbihat = DhikrShared.Tesbihat
  typealias Event = DhikrShared.Event
  static var tesbihat: [(id: String, target: Int)] { DhikrShared.steps }
  static let targets = [33, 99, 100, 500, 1000, 0]
  /// Hazır listede olmayan pozitif hedef "Özel" sayılır.
  static func isCustomTarget(_ value: Int) -> Bool { value > 0 && !targets.contains(value) }
  static func tap(_ s: Tesbihat) -> (Tesbihat, Event) { DhikrShared.tap(s) }
  static func reachedTarget(count: Int, target: Int) -> Bool { DhikrShared.reachedTarget(count: count, target: target) }
}

/// Zikirmatik durumu: App Group'ta (widget de sayar), sunucuya gitmez. Uygulama öne gelince yeniden okunur.
@MainActor
@Observable
final class DhikrStore {
  static let shared = DhikrStore()
  /// Eski (yalnız uygulama) kayıt; ilk açılışta App Group'a taşınır.
  private static let legacyKey = "@salah_dhikr_v1"
  private static let widgetKind = "SalahDhikrWidget"

  enum Mode: String, Codable, Sendable { case tesbihat, free }

  private var state: DhikrShared.State

  private init() {
    if let shared = DhikrShared.load() {
      state = shared
    } else {
      state = LocalStore.decode(DhikrShared.State.self, Self.legacyKey) ?? DhikrShared.State()
      DhikrShared.save(state)
    }
  }

  /// Widget'tan sayılanlar için (öne gelişte). 15 dakikadır bayat kalan zikir kartı da burada kapanır.
  func reload() {
    if let fresh = DhikrShared.load(), fresh != state { state = fresh }
    Task { await MomentActivities.endDhikrIfIdle() }
  }

  // MARK: - Canlı Etkinlik (Dinamik Ada)

  private enum Live { case none, update, start, end }
  private var liveTask: Task<Void, Never>?
  /// "Adada göster" ayarı (App Group'ta; Say düğmesi de okur).
  private(set) var liveEnabled = MomentActivities.dhikrLiveEnabled

  func setLiveEnabled(_ on: Bool) {
    liveEnabled = on
    MomentActivities.setDhikrLiveEnabled(on)
    if !on { runLive(.end) }
  }

  /// Sıralı çalışır: art arda dokunuşlarda güncellemeler karışmaz.
  private func runLive(_ mode: Live) {
    guard mode != .none else { return }
    let snapshot = state
    let previous = liveTask
    liveTask = Task {
      await previous?.value
      switch mode {
      case .end: await MomentActivities.endDhikr()
      case .update: await MomentActivities.syncDhikr(snapshot, start: false)
      case .start: await MomentActivities.syncDhikr(snapshot, start: true)
      case .none: break
      }
    }
  }

  var mode: Mode { Mode(rawValue: state.mode) ?? .tesbihat }
  var tesbihat: DhikrPlan.Tesbihat { state.tesbihat }
  var item: DhikrItem { resolve(state.itemId) }
  var customItems: [DhikrShared.CustomItem] { state.customItems }
  /// Hazır zikirler ve kullanıcının zikirleri.
  var allItems: [DhikrItem] { DhikrItem.all + state.customItems.map(DhikrItem.from) }

  private func resolve(_ id: String) -> DhikrItem {
    if let c = state.customItems.first(where: { $0.id == id }) { return .from(c) }
    return DhikrItem.find(id) ?? DhikrItem.all[0]
  }
  var target: Int { state.target }
  var count: Int { state.count }
  /// Bugün çekilen toplam zikir.
  var today: Int { state.todayCount() + DhikrSync.shared.othersToday(DhikrShared.dayString(Date())) }

  /// Ekranda gösterilen zikir ve hedef (moda göre).
  var current: (item: DhikrItem, count: Int, target: Int) {
    let c = state.current
    return (resolve(c.id), c.count, c.target)
  }

  func setMode(_ mode: Mode) {
    state.mode = mode.rawValue
    persist()
  }

  func select(_ id: String) {
    guard id != state.itemId, allItems.contains(where: { $0.id == id }) else { return }
    let item = resolve(id)
    state.itemId = id
    state.target = item.target
    state.count = 0
    persist()
  }

  func setTarget(_ value: Int) {
    state.target = min(DhikrShared.targetMax, max(0, value))
    persist()
  }

  // MARK: - Kendi zikrin

  /// Yeni zikir ekler ve seçer. Ad boşsa ya da sınır dolmuşsa nil.
  @discardableResult
  func addCustom(name: String, note: String) -> DhikrShared.CustomItem? {
    guard state.customItems.count < DhikrShared.customLimit, let clean = DhikrShared.sanitizeCustom(name: name, note: note) else { return nil }
    let item = DhikrShared.CustomItem(
      id: DhikrShared.customPrefix + UUID().uuidString.lowercased(), name: clean.name, note: clean.note, updatedAt: DhikrShared.stampNow())
    state.customItems.append(item)
    select(item.id)
    persist()
    DhikrSync.shared.changed()
    return item
  }

  @discardableResult
  func updateCustom(id: String, name: String, note: String) -> Bool {
    guard let i = state.customItems.firstIndex(where: { $0.id == id }), let clean = DhikrShared.sanitizeCustom(name: name, note: note) else { return false }
    state.customItems[i].name = clean.name
    state.customItems[i].note = clean.note
    state.customItems[i].updatedAt = DhikrShared.stampNow()
    persist()
    DhikrSync.shared.changed()
    return true
  }

  /// Siler; seçiliyse ilk hazır zikire döner (bugünkü toplam kalır).
  func deleteCustom(id: String) {
    guard var gone = state.customItems.first(where: { $0.id == id }) else { return }
    state.customItems.removeAll { $0.id == id }
    gone.deleted = true
    gone.updatedAt = DhikrShared.stampNow()
    state.customTombstones.removeAll { $0.id == id }
    state.customTombstones.append(gone)
    deselectIfGone(id)
    persist()
    DhikrSync.shared.changed()
  }

  /// Seçili zikir silindiyse ilk hazır zikire döner.
  private func deselectIfGone(_ id: String) {
    guard state.itemId == id else { return }
    state.itemId = DhikrItem.all[0].id
    state.target = DhikrItem.all[0].target
    state.count = 0
  }

  // MARK: - Hesap eşlemesi

  /// Gönderilecek veri: kendi zikirler (silinenler dahil) ve son 60 günün (gün, zikir) sayıları. Eski kayıtlara damga basılır.
  func syncSnapshot() -> (customs: [DhikrShared.CustomItem], days: [DhikrSyncDay]) {
    reload()
    var stamped = false
    for i in state.customItems.indices where state.customItems[i].updatedAt == 0 {
      state.customItems[i].updatedAt = DhikrShared.stampNow()
      stamped = true
    }
    if state.customTombstones.count > DhikrShared.customLimit {
      state.customTombstones = Array(state.customTombstones.sorted { $0.updatedAt > $1.updatedAt }.prefix(DhikrShared.customLimit))
      stamped = true
    }
    if stamped { DhikrShared.save(state) }
    let cutoff = DhikrShared.logCutoff()
    let days = state.dayLog.filter { $0.key >= cutoff }.flatMap { day, row in row.map { DhikrSyncDay(day: day, itemId: $0.key, count: $0.value) } }
    return (state.customItems + state.customTombstones, days.sorted { ($0.day, $0.itemId) > ($1.day, $1.itemId) })
  }

  /// Sunucudan gelen kendi zikirleri birleştirir (kural `DhikrShared.mergeCustoms`); seçili silindiyse ilk hazır zikire döner.
  func applyRemoteCustoms(_ remote: [DhikrShared.CustomItem]) {
    guard !remote.isEmpty else { return }
    reload()
    let merged = DhikrShared.mergeCustoms(local: state.customItems, tombstones: state.customTombstones, remote: remote)
    guard merged.items != state.customItems || merged.tombstones != state.customTombstones else { return }
    state.customItems = merged.items
    state.customTombstones = merged.tombstones
    // Yerleşik zikir seçiliyse seçim ve sayaç korunur; yalnız silinen özel zikirde sıfırlanır.
    if DhikrItem.find(state.itemId) == nil, !state.customItems.contains(where: { $0.id == state.itemId }) { deselectIfGone(state.itemId) }
    persist()
  }

  /// Bir dokunuş; dönen olay titreşimi belirler.
  @discardableResult
  func tap() -> DhikrPlan.Event {
    reload()
    if mode == .tesbihat && state.tesbihat.done { return .finished }
    let (next, event) = DhikrShared.tap(state)
    state = next
    if event == .finished && mode == .tesbihat { UsageStore.shared.record("dhikr.tesbihat") }
    persist(live: .start)
    return event
  }

  /// Son dokunuşu geri alır (adım başına; adım geçişi geri alınmaz).
  func undo() {
    switch mode {
    case .tesbihat:
      guard !state.tesbihat.done, state.tesbihat.count > 0 else { return }
      state.tesbihat.count -= 1
      state.tesbihatStamp = DhikrShared.stampNow()
    case .free:
      guard state.count > 0 else { return }
      state.count -= 1
    }
    if state.todayCount() > 0 {
      DhikrShared.bump(&state, id: DhikrShared.currentItemId(state), by: -1, day: state.day)
      state.today -= 1
    }
    persist()
  }

  func reset() {
    switch mode {
    case .tesbihat:
      state.tesbihat = DhikrPlan.Tesbihat()
      state.tesbihatStamp = DhikrShared.stampNow()
    case .free: state.count = 0
    }
    persist(live: .end)
  }

  /// Widget'ı yeniler (ekrandan çıkarken ve arka plana geçerken; her dokunuşta değil).
  func syncWidget() {
    WidgetCenter.shared.reloadTimelines(ofKind: Self.widgetKind)
  }

  private func persist(live: Live = .update) {
    DhikrShared.save(state)
    WatchBridge.shared.push()
    runLive(live)
  }

  // MARK: - Apple Watch

  private func phoneSide() -> WatchDhikrSync.Phone {
    let t = state.tesbihat
    return .init(
      progress: .init(step: t.step, count: t.count, done: t.done, stamp: state.tesbihatStamp),
      day: state.day, today: state.today, completed: state.completedTesbihat, lastSeq: state.watchSeq)
  }

  /// Saatin gönderdiği artışı işler (aynı numara bir kez sayılır); telefon yeni durumu saate geri bildirir.
  func applyWatch(_ delta: WatchDhikrDelta, now: Date = Date()) {
    reload()
    let (phone, applied) = WatchDhikrSync.apply(delta, to: phoneSide(), currentDay: DhikrShared.dayString(now))
    guard applied else { return }
    let wasDone = state.tesbihat.done
    let before = state.day == phone.day ? state.today : 0
    state.tesbihat = phone.progress.tesbihat
    state.tesbihatStamp = phone.progress.stamp
    state.day = phone.day
    state.today = phone.today
    state.completedTesbihat = phone.completed
    state.watchSeq = phone.lastSeq
    if state.day == DhikrShared.dayString(now) {
      for part in DhikrShared.attribute(delta: phone.today - before, progress: phone.progress.tesbihat) {
        DhikrShared.bump(&state, id: part.id, by: part.n, day: state.day, now: now)
      }
    }
    if !wasDone && phone.progress.done { UsageStore.shared.record("dhikr.tesbihat") }
    persist()
    syncWidget()
  }

  /// Saate gönderilecek durum.
  func watchSnapshot(now: Date = Date()) -> WatchDhikrSnapshot {
    reload()
    return WatchDhikrSync.snapshot(of: phoneSide(), currentDay: DhikrShared.dayString(now))
  }
}
