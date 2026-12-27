import Foundation
import Testing
@testable import Salah

@MainActor
struct TrackerTextTests {
  @Test func guestTabs() {
    let tabs: [RootView.Tab] = [.home, .quran, .learn, .tracker, .assistant]
    #expect(tabs.filter { !$0.requiresAuthentication } == [.home, .quran, .tracker])
  }

  @Test func guestJournalSurvivesRestartAndIsolatesOwners() {
    let key=UUID().uuidString
    defer { LocalStore.remove(key) }
    let journal=GuestJournal(key:key)
    journal.mark("fajr",day:"2026-12-24",done:true,kaza:true)
    journal.mark("fajr",day:"2026-12-24",done:true)
    journal.add(TrackerLog(id:"offline-1",date:"2026-12-23",activity_type:"dua",value:.object([:]),notes:nil,created_at:nil))
    let reloaded=GuestJournal(key:key)
    #expect(reloaded.prayers("2026-12-24").kaza_prayers == ["fajr"])
    #expect(reloaded.logs("2026-12-23").count == 1)
    reloaded.claim("A")
    reloaded.claim("B")
    #expect(reloaded.logs("2026-12-23").isEmpty)
    #expect(reloaded.prayers("2026-12-24").today_prayers.isEmpty)
    #expect(reloaded.pending("A").count == 2)
    #expect(reloaded.pending("B").isEmpty)
    reloaded.clear("B")
    #expect(reloaded.pending("A").count == 2)
    reloaded.clear("A")
    #expect(GuestJournal(key:key).pending("A").isEmpty)
  }
  @Test func personalGoals() {
    let goal = WorshipGoal()
    #expect(WorshipGoal.decode(goal.encoded)?.target == 7)
    #expect(WorshipGoal.decode("quran|8|1") == nil)
    #expect(WorshipGoal.decode("dua|30|0") == nil)
    let r = InsightsStore.Recap(period: "week", from: "", to: "", days: 7, prayers: 0, possiblePrayers: 35,
      kaza: 0, perfectDays: 0, byPrayerTime: [:], quranPages: 6, activities: ["quran": 1, "dua": 2])
    #expect(goal.count(r) == 6)
    #expect(WorshipGoal(type: .dua).count(r) == 2)
    #expect(goal.suggestion(done: 6, monthly: 90, loggedToday: false) == 1)
    #expect(goal.suggestion(done: 7, monthly: 90, loggedToday: false) == nil)
    #expect(goal.suggestion(done: 0, monthly: 90, loggedToday: true) == nil)
    #expect(WorshipGoal.daysLeft(remaining: 7, monthly: 60) == 4)
    #expect(WorshipGoal.daysLeft(remaining: 7, monthly: 0) == nil)
  }

  func log(_ type: ActivityType, _ value: JSONValue, id: String = "1") -> TrackerLog {
    TrackerLog(id: id, date: "2026-10-18", activity_type: type.rawValue, value: value, notes: nil, created_at: nil)
  }

  @Test func aggregatesPerType() {
    let logs = [
      log(.quran, ["pages": .number(4)]),
      log(.quran, ["pages": .number(6), "minutes": .number(20)]),
      log(.memorization, ["new_ayets": .number(3), "revision_ayets": .number(5)]),
      log(.fasting, ["type": "nafile"]),
    ]
    #expect(TrackerText.aggregate(logs, .quran) == 10)
    #expect(TrackerText.aggregate(logs, .memorization) == 8)
    #expect(TrackerText.aggregate(logs, .fasting) == 1)
    #expect(TrackerText.aggregate(logs, .dua) == 0)
  }

  /// Değer etiketi RN ile aynı parçaları üretmeli (sayılar ".0" olmadan).
  @Test func valueLabelsMatchRN() {
    let tr = { (k: String, v: [String: any CustomStringConvertible]) in t(k, v) }
    #expect(TrackerText.valueLabel(log(.quran, ["pages": .number(4)])) == tr("tracker.value.pages", ["count": "4"]))
    #expect(
      TrackerText.valueLabel(log(.quran, ["pages": .number(4), "minutes": .number(20)]))
        == tr("tracker.value.pages", ["count": "4"]) + " · " + tr("tracker.value.minutesShort", ["count": "20"]))
    #expect(
      TrackerText.valueLabel(log(.nafile, ["type": "vitir", "rakaat": .number(3)]))
        == "\(t("tracker.nafile.vitir")) · \(tr("tracker.value.rakaat", ["count": "3"]))")
    #expect(TrackerText.valueLabel(log(.fasting, ["type": "pazartesi_persembe"])) == t("tracker.fasting.pazartesi_persembeShort"))
  }

  @Test func unknownNafileTypeFallsBackToRaw() {
    #expect(TrackerText.nafile("yeni_tur") == "yeni_tur")
  }

  @Test func decodesNumericIdAndRemovedType() throws {
    let raw = #"{"id":42,"date":"2026-10-18","activity_type":"zikir","value":{"count":33}}"#
    let log = try JSONDecoder().decode(TrackerLog.self, from: Data(raw.utf8))
    #expect(log.id == "42")
    #expect(log.type == nil)
  }
}

@MainActor
struct HeatmapTests {
  @Test func lastColumnIsTodaysWeekAndFutureIsBlank() {
    // 18 Ekim 2026 Pazar: son sütunun son hücresi bugün, gelecek gün yok.
    let history = InsightsStore.History(
      from: "2025-10-12", to: "2026-10-18",
      days: [.init(date: "2026-10-18", count: 5, kaza: 0), .init(date: "2026-10-12", count: 2, kaza: 0)],
      ozelGun: ["2026-10-14"])
    let cols = Heatmap.build(history)
    #expect(cols.count == 53)
    let last = cols.last!.cells
    #expect(last.first?.date == "2026-10-12")
    #expect(last.last?.date == "2026-10-18")
    #expect(last.last?.count == 5)
    #expect(last[2].ozelGun)
    #expect(!last.contains { $0.future })
  }

  @Test func midWeekLeavesFutureCells() {
    let history = InsightsStore.History(from: "2025-10-10", to: "2026-10-14", days: [], ozelGun: [])
    let last = Heatmap.build(history).last!.cells
    #expect(last.filter(\.future).count == 4)
  }

  @Test(arguments: [(0, 0), (1, 1), (2, 1), (3, 2), (4, 2), (5, 3)])
  func levels(count: Int, level: Int) {
    #expect(Heatmap.level(count) == level)
  }
}
