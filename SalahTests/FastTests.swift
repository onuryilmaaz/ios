import Foundation
import Testing
@testable import Salah

@MainActor
struct FastTests {
  private func log(_ id: String, _ day: String, _ type: String) -> TrackerLog {
    TrackerLog(id: id, date: day, activity_type: "fasting", value: .object(["type": .string(type)]), notes: nil, created_at: nil)
  }

  @Test func markableDaysFollowTodayRamadanAndForbiddenDays() {
    let plain = HijriDate(year: 1448, month: 7, day: 5)
    let state = { (day: String, hijri: HijriDate) in FastPlan.state(day: day, today: "2027-03-20", ramadan: "2027-02-08"..."2027-03-08", hijri: hijri) }
    #expect(state("2027-03-20", plain) == .open)
    #expect(state("2027-03-21", plain) == .future)
    #expect(state("2027-02-08", .init(year: 1448, month: 9, day: 1)) == .ramadan)
    #expect(state("2027-03-09", .init(year: 1448, month: 10, day: 1)) == .excluded)
    #expect(state("2027-03-10", .init(year: 1448, month: 10, day: 2)) == .open)
    #expect(state("2026-05-27", .init(year: 1447, month: 12, day: 10)) == .excluded)
    // Geçmiş yılın Ramazan'ı pencerede değil: işaretlenemez.
    #expect(state("2026-02-20", .init(year: 1447, month: 9, day: 3)) == .excluded)
  }

  @Test func monthCountCountsEachDayOnce() {
    #expect(FastPlan.count(["2026-12-01", "2026-12-01", "2026-12-30", "2026-11-30"], month: "2026-12") == 2)
  }

  @Test func serverWinsAndLocalSurvivesOnlyWhilePending() {
    let local: [String: FastEntry] = [
      "2026-12-01": .init(type: "kaza", logId: "offline-a", paid: true),
      "2026-12-02": .init(type: "nafile", logId: "gone"),
      "2026-12-03": .init(type: "nafile", logId: "offline-b"),
      "2025-01-01": .init(type: "nafile", logId: "old"),
    ]
    let server = [log("7", "2026-12-01", "nafile"), log("8", "2026-12-04", "ramazan"), log("9", "2026-12-05", "kaza"), log("10", "2026-12-06", "nafile")]
    let out = FastPlan.merge(local: local, server: server, from: "2025-12-28", keep: ["2026-12-03", "2026-12-06"])
    #expect(out == [
      "2026-12-01": .init(type: "nafile", logId: "7", paid: true),
      "2026-12-03": .init(type: "nafile", logId: "offline-b"),
      "2026-12-05": .init(type: "kaza", logId: "9"),
      "2025-01-01": .init(type: "nafile", logId: "old"),
    ])
  }

  @Test func discoverPutsFastingFirstInRajabAndShaban() {
    let ids = ["ezkar", "daily", "fasting"]
    #expect(HomeDiscoverCard.order(ids, first: "daily", hijriMonth: 6) == ["daily", "ezkar", "fasting"])
    #expect(HomeDiscoverCard.order(ids, first: "daily", hijriMonth: 7) == ["fasting", "daily", "ezkar"])
    #expect(HomeDiscoverCard.order(ids, first: nil, hijriMonth: 8) == ["fasting", "ezkar", "daily"])
  }

  /// İstekleri elle sonuçlandırılan sahte İbadet kayıtları.
  private final class Fake {
    var created: [String] = []
    var deleted: [String] = []
    var kaza = 2
    var failures = 0
    var reject = false
    var hold = false
    var waiting: [CheckedContinuation<Void, Never>] = []

    func release() {
      hold = false
      waiting.forEach { $0.resume() }
      waiting = []
    }
  }

  private func store(_ fake: Fake) -> FastStore {
    FastStore(records: .init(
      today: { "2026-12-28" },
      isOpen: { $0 <= "2026-12-28" },
      create: { day, type in
        if fake.hold { await withCheckedContinuation { fake.waiting.append($0) } }
        if fake.reject { throw CancellationError() }
        fake.created.append(type)
        return TrackerLog(id: "id\(fake.created.count)", date: day, activity_type: "fasting", value: .object(["type": .string(type)]), notes: nil, created_at: nil)
      },
      delete: { fake.deleted.append($0) },
      logs: { _ in [] },
      queuedRef: { _ in nil },
      kaza: { fake.kaza },
      addKaza: { fake.kaza += $0 },
      failed: { fake.failures += 1 }
    ), storageKey: nil)
  }

  private func started(_ fake: Fake) async {
    while fake.waiting.isEmpty { await Task.yield() }
  }

  private let day = "2026-12-20"

  @Test func repeatedTapsCreateOneRecord() async {
    let fake = Fake(), store = store(fake)
    fake.hold = true
    let first = Task { await store.set(day, type: "kaza") }
    await started(fake)
    await store.set(day, type: "kaza")
    fake.release()
    await first.value
    #expect(fake.created == ["kaza"])
    #expect(fake.kaza == 1)
    #expect(store.entry(day) == .init(type: "kaza", logId: "id1", paid: true))
    await store.clear(day)
    #expect(fake.deleted == ["id1"])
    #expect(fake.kaza == 2)
    #expect(store.entry(day) == nil)
  }

  @Test func clearingWhileCreatingLeavesNoRecord() async {
    let fake = Fake(), store = store(fake)
    fake.hold = true
    let first = Task { await store.set(day, type: "kaza") }
    await started(fake)
    await store.clear(day)
    fake.release()
    await first.value
    #expect(fake.deleted == ["id1"])
    #expect(fake.kaza == 2)
    #expect(store.entry(day) == nil)
  }

  @Test func changingTypeReplacesTheRecord() async {
    let fake = Fake(), store = store(fake)
    await store.set(day, type: "kaza")
    await store.set(day, type: "nafile")
    #expect(fake.created == ["kaza", "nafile"])
    #expect(fake.deleted == ["id1"])
    #expect(fake.kaza == 2)
    #expect(store.entry(day) == .init(type: "nafile", logId: "id2"))
  }

  @Test func rejectedRecordRollsBackMarkAndCounter() async {
    let fake = Fake(), store = store(fake)
    fake.reject = true
    await store.set(day, type: "kaza")
    #expect(store.entry(day) == nil)
    #expect(fake.kaza == 2)
    #expect(fake.failures == 1)
  }

  @Test func sessionResetDropsTheInFlightMark() async {
    let fake = Fake(), store = store(fake)
    fake.hold = true
    let first = Task { await store.set(day, type: "nafile") }
    await started(fake)
    store.reset()
    fake.release()
    await first.value
    #expect(store.entries.isEmpty)
  }

  @Test func deletingTheRecordElsewhereRemovesTheMark() async {
    let fake = Fake(), store = store(fake)
    await store.set(day, type: "kaza")
    store.recordDeleted(["id1"])
    #expect(store.entry(day) == nil)
    #expect(fake.kaza == 2)
    await store.set("2026-12-29", type: "nafile")
    #expect(store.entries.isEmpty)
  }
}
