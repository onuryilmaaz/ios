import Foundation
import Observation

/// Ramazan dışı bir günün oruç işareti.
struct FastEntry: Codable, Equatable, Sendable {
  /// nafile | kaza | pazartesi_persembe
  var type: String
  var logId: String?
  /// Bu işaret kaza sayacından gün düşürdü mü.
  var paid = false
}

enum FastDayState: Equatable { case open, ramadan, excluded, future }

/// Saf oruç hesapları. Günler "yyyy-MM-dd": İbadet kaydının günü (`localDateString`).
enum FastPlan {
  /// `ramadan`: etkin Ramazan penceresi (ilk ve son gün); modül kapalıysa nil.
  static func state(day: String, today: String, ramadan: ClosedRange<String>?, hijri: HijriDate) -> FastDayState {
    if day > today { return .future }
    if ramadan?.contains(day) == true { return .ramadan }
    return FastingReminder.isExcluded(hijri) ? .excluded : .open
  }

  /// `month`: "yyyy-MM".
  static func count(_ days: some Sequence<String>, month: String) -> Int {
    Set(days.filter { $0.hasPrefix(month + "-") }).count
  }

  /// Sunucudaki gün yereli ezer (`paid` korunur). Sunucuda olmayan yerel gün yalnız `keep` içindeyse
  /// (kuyrukta ya da işlemi sürüyor) ya da sorgulanan aralıktan eskiyse kalır.
  static func merge(local: [String: FastEntry], server: [TrackerLog], from: String, keep: Set<String>) -> [String: FastEntry] {
    var out = local.filter { $0.key < from || keep.contains($0.key) }
    for log in server where log.type == .fasting && log.text("type") != "ramazan" {
      let day = String(log.date.prefix(10))
      guard !keep.contains(day), out[day]?.logId == nil || local[day]?.logId == log.id else { continue }
      out[day] = FastEntry(type: log.text("type") ?? "nafile", logId: log.id, paid: local[day]?.paid ?? false)
    }
    return out
  }
}

/// Yıl boyu oruç işaretleri. Yerelde hemen yazılır; her işaret bir İbadet kaydıdır. Ramazan günleri buraya
/// yazılmaz (bkz. RamadanStore).
@MainActor
@Observable
final class FastStore {
  /// Dış dünya; testte değiştirilir.
  struct Records {
    var today: () -> String
    var isOpen: (String) -> Bool
    var create: (_ day: String, _ type: String) async throws -> TrackerLog?
    var delete: (String) async throws -> Void
    /// O günün (bugün) Ramazan dışı oruç kayıtları; formdan girilmiş olabilir.
    var logs: (String) -> [TrackerLog]
    /// Gönderilmeyi bekleyen ekleme isteğinin clientRef'i.
    var queuedRef: (String) -> String?
    var kaza: () -> Int
    var addKaza: (Int) -> Void
    var failed: () -> Void
  }

  private struct Removal {
    var id: String
    var entry: FastEntry
  }

  static let shared = makeShared()
  private static let key = "@salah_fasts_v1"

  private(set) var entries: [String: FastEntry] = [:]
  private var removals: [String: [Removal]] = [:]
  @ObservationIgnored private var busy: Set<String> = []
  @ObservationIgnored private var touched: Set<String> = []
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var refreshing = false
  @ObservationIgnored private let records: Records
  @ObservationIgnored private let storageKey: String?

  init(records: Records, storageKey: String?) {
    self.records = records
    self.storageKey = storageKey
    if let storageKey { entries = LocalStore.decode([String: FastEntry].self, storageKey) ?? [:] }
  }

  private static func makeShared() -> FastStore {
    #if DEBUG
    // Yalıtılmış `-SalahDebugRoute fasting`: örnek işaretler (yalnız bellek).
    if DebugLaunch.isIsolated, UserDefaults.standard.string(forKey: "SalahDebugRoute") == "fasting" {
      let store = FastStore(records: .live, storageKey: nil)
      for (ago, type) in [(2, "nafile"), (5, "pazartesi_persembe"), (7, "kaza"), (12, "nafile")] {
        if let day = PrayerZone.deviceCalendar.date(byAdding: .day, value: -ago, to: Date()) {
          store.entries[localDateString(day)] = FastEntry(type: type, logId: "sample-\(ago)")
        }
      }
      return store
    }
    #endif
    return FastStore(records: .live, storageKey: key)
  }

  /// Yerel işaret; yoksa ve gün bugünse İbadet'teki oruç kaydı.
  func entry(_ day: String) -> FastEntry? {
    if let entry = entries[day] { return entry }
    guard day == records.today() else { return nil }
    let removing = Set((removals[day] ?? []).map(\.id))
    guard let log = records.logs(day).first(where: { !removing.contains($0.id) }) else { return nil }
    return FastEntry(type: log.text("type") ?? "nafile", logId: log.id)
  }

  func set(_ day: String, type: String) async {
    guard records.isOpen(day), entry(day)?.type != type else { return }
    if entry(day) != nil { remove(day) }
    var next = FastEntry(type: type)
    if type == "kaza", records.kaza() > 0 {
      records.addKaza(-1)
      next.paid = true
    }
    entries[day] = next
    changed(day)
    await run(day)
  }

  func clear(_ day: String) async {
    guard entry(day) != nil else { return }
    remove(day)
    await run(day)
  }

  /// İbadet kaydı başka yerden silindi: işareti de kalkar.
  func recordDeleted(_ ids: [String]) {
    for (day, entry) in entries where entry.logId.map(ids.contains) == true {
      entries[day] = nil
      if entry.paid { records.addKaza(1) }
      changed(day)
    }
  }

  private func remove(_ day: String) {
    let entry = entries[day]
    let logs = day == records.today() ? records.logs(day) : []
    var ids = logs.map(\.id)
    if let id = entry?.logId, !logs.contains(where: { $0.id == id || $0.client_ref == id }) { ids.append(id) }
    // Uygulama kapanınca kimliği saklanamamış ama kuyrukta bekleyen kayıt.
    if ids.isEmpty, !busy.contains(day), let ref = records.queuedRef(day) { ids = [ref] }
    let old = entry ?? FastEntry(type: logs.first?.text("type") ?? "nafile")
    entries[day] = nil
    if old.paid { records.addKaza(1) }
    let waiting = Set((removals[day] ?? []).map(\.id))
    removals[day, default: []] += ids.filter { !waiting.contains($0) }.map { Removal(id: $0, entry: old) }
    changed(day)
  }

  /// Gün başına tek işlem: önce silmeler, sonra eksik kayıt. İşlem sürerken işaret değişirse döngü yetişir.
  private func run(_ day: String) async {
    guard !busy.contains(day) else { return }
    busy.insert(day)
    let owner = generation
    defer { if owner == generation { busy.remove(day) } }
    while owner == generation {
      if let removal = removals[day]?.first {
        do {
          try await records.delete(removal.id)
          guard owner == generation else { return }
          removals[day]?.removeFirst()
        } catch {
          guard owner == generation else { return }
          removals[day]?.removeFirst()
          if entries[day] == nil {
            var restored = removal.entry
            restored.logId = removal.id
            if restored.paid { records.addKaza(-1) }
            entries[day] = restored
          }
          changed(day)
          records.failed()
        }
      } else if let sent = entries[day], sent.logId == nil {
        do {
          let log = try await records.create(day, sent.type)
          guard owner == generation else { return }
          guard let log else { throw CancellationError() }
          if var current = entries[day], current.type == sent.type, current.logId == nil {
            current.logId = log.id
            entries[day] = current
            changed(day)
          } else {
            removals[day, default: []].append(Removal(id: log.id, entry: FastEntry(type: sent.type)))
          }
        } catch {
          guard owner == generation else { return }
          if let current = entries[day], current.type == sent.type, current.logId == nil {
            entries[day] = nil
            if current.paid { records.addKaza(1) }
            changed(day)
            records.failed()
          }
        }
      } else {
        return
      }
    }
  }

  /// Sunucudaki son bir yılın oruç günleri. Destek yoksa yerel aynen kalır.
  func refresh() async {
    struct Response: Decodable {
      var success: Bool
      var data: [TrackerLog]?
    }
    guard !DebugLaunch.isIsolated, !refreshing, let user = AuthStore.shared.user?.id,
      AppControlStore.shared.supports("fastHistory") else { return }
    refreshing = true
    defer { refreshing = false }
    let owner = generation
    touched = []
    let deletes = OfflineQueue.shared.pendingTrackerDeletes()
    let to = localDateString()
    let from = localDateString(PrayerZone.deviceCalendar.date(byAdding: .day, value: -365, to: Date()) ?? Date())
    guard let res = try? await APIClient.shared.get("/tracker/fasts?from=\(from)&to=\(to)", as: Response.self), res.success,
      owner == generation, AuthStore.shared.user?.id == user
    else { return }
    let removing = Set(removals.values.flatMap { $0.map(\.id) })
    let server = TrackerStore.shared.visibleServerLogs(res.data ?? [], earlierDeletes: deletes.union(removing))
    let pending = entries.keys.filter { records.queuedRef($0) != nil }
    let guest = GuestJournal.shared.pending(user).filter { $0.log.activity_type == ActivityType.fasting.rawValue }.map(\.log.date)
    let waiting = removals.filter { !$0.value.isEmpty }.keys
    entries = FastPlan.merge(local: entries, server: server, from: from, keep: busy.union(touched).union(pending).union(guest).union(waiting))
    save()
  }

  /// Oturum kapanınca: işaretler hesabındır.
  func reset() {
    generation += 1
    entries = [:]
    removals = [:]
    busy = []
    touched = []
    save()
  }

  private func changed(_ day: String) {
    touched.insert(day)
    save()
  }

  private func save() {
    if let storageKey { LocalStore.encode(entries, for: storageKey) }
  }
}

extension FastStore {
  /// Etkin Ramazan penceresi (yönetici önizlemesi sayılmaz); panelden kapalıysa nil.
  static func ramadanDays(_ religious: ReligiousCalendar, now: Date = Date()) -> ClosedRange<String>? {
    guard !RamadanMode.shared.isForcedOff else { return nil }
    var window = RamadanPlan.window(religious, now: now, calendar: PrayerZone.calendar)
    if DebugLaunch.ramadan != nil { window = RamadanSchedule.window(religious, now: now) }
    let first = PrayerZone.dayKey(window.start), last = PrayerZone.dayKey(window.last)
    return first <= last ? first...last : nil
  }

  static func state(_ day: String, religious: ReligiousCalendar) -> FastDayState {
    let date = parseLocalDate(day) ?? Date()
    return FastPlan.state(day: day, today: localDateString(), ramadan: ramadanDays(religious), hijri: religious.hijri(date))
  }
}

extension FastStore.Records {
  /// Yalıtılmış kipte İbadet kaydı açılmaz, ağ yok.
  static var live: Self {
    Self(
      today: { localDateString() },
      isOpen: { FastStore.state($0, religious: ReligiousCalendarService.cached()) == .open },
      create: { day, type in
        let value = JSONValue.object(["type": .string(type)])
        if DebugLaunch.isIsolated {
          return TrackerLog(id: "local-" + UUID().uuidString, date: day, activity_type: ActivityType.fasting.rawValue, value: value, notes: nil, created_at: nil)
        }
        return try await TrackerStore.shared.log(.fasting, value: value, notes: nil, date: day)
      },
      delete: { if !DebugLaunch.isIsolated { try await TrackerStore.shared.delete($0) } },
      logs: { day in
        let logs = AuthStore.shared.isAuthenticated ? TrackerStore.shared.todayLogs : GuestJournal.shared.logs(day)
        return logs.filter { $0.date.hasPrefix(day) && $0.type == .fasting && $0.text("type") != "ramazan" }
      },
      queuedRef: { day in
        OfflineQueue.shared.pendingItems().first { item in
          item.method.lowercased() == "post" && item.url == "/tracker" && item.body?["date"] == .string(day)
            && item.body?["activity_type"] == .string(ActivityType.fasting.rawValue) && item.body?["value"]?["type"] != .string("ramazan")
        }?.clientRef
      },
      kaza: { RamadanStore.shared.ledger.kaza },
      addKaza: { RamadanStore.shared.adjustKaza($0) },
      failed: { Toast.error(t("common.error"), t("history.actionFailed")) }
    )
  }
}
