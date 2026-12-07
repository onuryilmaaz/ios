import Foundation
import Testing
@testable import Salah

/// Zikir hesap eşlemesi: birleştirme, günlük kayıt ve budama, istek gövdesi.
struct DhikrSyncTests {
  typealias C = DhikrShared.CustomItem

  @Test func newerUpdatedAtWins() {
    let local = [C(id: "custom.a", name: "Yerel", updatedAt: 100)]
    let m = DhikrShared.mergeCustoms(local: local, tombstones: [], remote: [C(id: "custom.a", name: "Uzak", updatedAt: 200)])
    #expect(m.items.map(\.name) == ["Uzak"])
    // Eşit damgada yerel kalır; eski uzak yok sayılır.
    let eq = DhikrShared.mergeCustoms(local: local, tombstones: [], remote: [C(id: "custom.a", name: "Uzak", updatedAt: 100)])
    #expect(eq.items.map(\.name) == ["Yerel"])
    let older = DhikrShared.mergeCustoms(local: local, tombstones: [], remote: [C(id: "custom.a", name: "Uzak", updatedAt: 50)])
    #expect(older.items.map(\.name) == ["Yerel"])
  }

  @Test func remoteOnlyIsAdded() {
    let m = DhikrShared.mergeCustoms(local: [], tombstones: [], remote: [C(id: "custom.b", name: "B", updatedAt: 5)])
    #expect(m.items.count == 1 && m.tombstones.isEmpty)
  }

  @Test func tombstoneRemovesAndStaysDeleted() {
    let local = [C(id: "custom.a", name: "A", updatedAt: 100)]
    let m = DhikrShared.mergeCustoms(local: local, tombstones: [], remote: [C(id: "custom.a", name: "A", updatedAt: 200, deleted: true)])
    #expect(m.items.isEmpty && m.tombstones.count == 1)
    // Daha eski uzak kayıt silineni geri getirmez; daha yeni getirir.
    let stale = DhikrShared.mergeCustoms(local: [], tombstones: m.tombstones, remote: [C(id: "custom.a", name: "A", updatedAt: 150)])
    #expect(stale.items.isEmpty)
    let fresh = DhikrShared.mergeCustoms(local: [], tombstones: m.tombstones, remote: [C(id: "custom.a", name: "A2", updatedAt: 300)])
    #expect(fresh.items.map(\.name) == ["A2"] && fresh.tombstones.isEmpty)
  }

  @Test func oldRecordsDecodeWithoutNewFields() throws {
    let json = #"{"id":"custom.x","name":"X","note":"n"}"#.data(using: .utf8)!
    let c = try JSONDecoder().decode(C.self, from: json)
    #expect(c.updatedAt == 0 && !c.deleted)
    let s = try JSONDecoder().decode(DhikrShared.State.self, from: #"{"customItems":[{"id":"custom.x","name":"X"}]}"#.data(using: .utf8)!)
    #expect(s.customItems.count == 1 && s.dayLog.isEmpty && s.customTombstones.isEmpty)
  }

  @Test func tapRecordsPerItemLog() {
    var s = DhikrShared.State()
    s.mode = "free"
    s.itemId = "tehlil"
    for _ in 0..<3 { s = DhikrShared.tap(s).0 }
    #expect(s.dayLog[s.day]?["tehlil"] == 3)
    var t = DhikrShared.State()
    for _ in 0..<34 { t = DhikrShared.tap(t).0 }
    #expect(t.dayLog[t.day]?["subhanallah"] == 33 && t.dayLog[t.day]?["elhamdulillah"] == 1)
  }

  @Test func logPrunesOldDays() {
    let now = Date()
    let cal = Calendar.current
    let keep = DhikrShared.dayString(cal.date(byAdding: .day, value: -59, to: now)!)
    let drop = DhikrShared.dayString(cal.date(byAdding: .day, value: -60, to: now)!)
    var s = DhikrShared.State()
    s.dayLog = [keep: ["subhanallah": 5], drop: ["subhanallah": 9]]
    DhikrShared.bump(&s, id: "tehlil", by: 1, day: DhikrShared.dayString(now), now: now)
    #expect(s.dayLog[keep] != nil && s.dayLog[drop] == nil)
    DhikrShared.bump(&s, id: "tehlil", by: -5, day: DhikrShared.dayString(now), now: now)
    #expect(s.dayLog[DhikrShared.dayString(now)] == nil)
  }

  @Test func watchDeltaSpreadsBackwardsOverSteps() {
    // 33 + 10 sayıldı: adım 1'de 10, adım 0'da 33.
    let parts = DhikrShared.attribute(delta: 43, progress: .init(step: 1, count: 10, done: false))
    #expect(parts.map(\.id) == ["elhamdulillah", "subhanallah"] && parts.map(\.n) == [10, 33])
  }

  @Test func requestBody() {
    let body = DhikrSyncMapper.body(
      installId: "abcd-1234", customs: [C(id: "custom.a", name: "A", updatedAt: 7, deleted: true)],
      days: [DhikrSyncDay(day: "2026-12-07", itemId: "subhanallah", count: 133)], since: 99)
    guard case .object(let o) = body, case .array(let cs)? = o["customs"], case .array(let ds)? = o["days"] else { Issue.record("şekil"); return }
    #expect(o["installId"] == .string("abcd-1234") && o["since"] == .number(99))
    #expect(cs.count == 1 && ds.count == 1)
    #expect(cs[0] == .object(["id": .string("custom.a"), "name": .string("A"), "note": .string(""), "updatedAt": .number(7), "deleted": .bool(true)]))
    #expect(ds[0] == .object(["day": .string("2026-12-07"), "itemId": .string("subhanallah"), "count": .number(133)]))
    let many = (0..<500).map { DhikrSyncDay(day: "2026-12-07", itemId: "i\($0)", count: 1) }
    guard case .object(let o2) = DhikrSyncMapper.body(installId: "x", customs: [], days: many, since: 0), case .array(let d2)? = o2["days"] else { return }
    #expect(d2.count == 400)
  }

  @Test func responseAndOthersShare() throws {
    let json = #"""
    {"serverTime":1765000000000,"customs":[{"id":"custom.a","name":"A","note":"","updatedAt":"1765000000001","deleted":false}],
     "days":[{"day":"2026-12-07","itemId":"subhanallah","count":200,"own":133},{"day":"2026-12-07","itemId":"tehlil","count":5,"own":5}]}
    """#.data(using: .utf8)!
    let r = try DhikrSyncMapper.response(json)
    #expect(r.serverTime == 1_765_000_000_000 && r.customs[0].updatedAt == 1_765_000_000_001)
    #expect(DhikrSyncMapper.others(r.days) == ["2026-12-07": ["subhanallah": 67]])
  }
}
