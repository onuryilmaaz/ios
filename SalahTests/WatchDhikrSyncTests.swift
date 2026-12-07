import Foundation
import Testing
@testable import Salah

/// Saat ve telefon tesbihat eşlemesi: son yazan kazanır, bugünkü toplam artış olarak gider ve kaybolmaz.
struct WatchDhikrSyncTests {
  private let day = "2026-12-07"
  private func phone(step: Int = 0, count: Int = 0, stamp: Int = 0, today: Int = 0, lastSeq: Int = 0) -> WatchDhikrSync.Phone {
    .init(progress: .init(step: step, count: count, stamp: stamp), day: day, today: today, completed: 0, lastSeq: lastSeq)
  }

  @Test func mergeLastWriterWins() {
    let old = TasbihProgress(step: 1, count: 5, stamp: 100)
    let new = TasbihProgress(step: 0, count: 3, stamp: 200)
    #expect(WatchDhikrSync.merge(local: old, remote: new) == new)
    #expect(WatchDhikrSync.merge(local: new, remote: old) == new)
  }

  @Test func mergeTieKeepsFurtherAlongOnBothSides() {
    let a = TasbihProgress(step: 0, count: 10, stamp: 0)
    let b = TasbihProgress(step: 1, count: 2, stamp: 0)
    #expect(WatchDhikrSync.merge(local: a, remote: b) == b)
    #expect(WatchDhikrSync.merge(local: b, remote: a) == b)
  }

  @Test func phoneAppliesDeltaOnce() {
    let d = WatchDhikrDelta(seq: 10, day: day, delta: 7, progress: .init(step: 0, count: 7, stamp: 500))
    let (p1, applied1) = WatchDhikrSync.apply(d, to: phone(today: 3), currentDay: day)
    #expect(applied1 && p1.today == 10 && p1.progress.count == 7 && p1.lastSeq == 10)
    // Aynı paket tekrar gelirse (iki kez iletim) sayılmaz.
    let (p2, applied2) = WatchDhikrSync.apply(d, to: p1, currentDay: day)
    #expect(!applied2 && p2 == p1)
  }

  @Test func phoneKeepsNewerOwnProgressButStillAddsDelta() {
    let own = phone(step: 1, count: 4, stamp: 900, today: 40)
    let d = WatchDhikrDelta(seq: 1, day: day, delta: 5, progress: .init(step: 0, count: 5, stamp: 300))
    let (p, _) = WatchDhikrSync.apply(d, to: own, currentDay: day)
    #expect(p.progress.step == 1 && p.progress.count == 4)
    // Toplam kaybolmaz: iki taraftaki sayımların toplamı.
    #expect(p.today == 45)
  }

  @Test func deltaFromOtherDayIsNotAddedToToday() {
    let d = WatchDhikrDelta(seq: 2, day: "2026-12-06", delta: 9, progress: .init(stamp: 1))
    #expect(WatchDhikrSync.apply(d, to: phone(today: 3), currentDay: day).phone.today == 3)
  }

  @Test func phoneRollsDayAndClampsUndo() {
    var p = phone(today: 50)
    p.day = "2026-12-06"
    let d = WatchDhikrDelta(seq: 3, day: day, delta: -2, progress: .init(stamp: 1))
    let r = WatchDhikrSync.apply(d, to: p, currentDay: day).phone
    #expect(r.day == day && r.today == 0)
  }

  @Test func watchOfflineTapsStayVisibleUntilAcknowledged() {
    let now = Date()
    let today = DhikrShared.dayString(now)
    var w = WatchDhikrLocal()
    w.receive(.init(progress: .init(), day: today, today: 20, ackSeq: 0))
    for _ in 0..<5 { w.tap(now: now) }
    #expect(w.today(day: today) == 25)
    #expect(w.current.count == 5)
    // Gönderildi ama onaylanmadı: toplam hâlâ 25.
    let batch = w.takeToSend(now: now)
    #expect(batch.count == 1 && batch[0].delta == 5)
    #expect(w.today(day: today) == 25)
    // Telefon uygulayıp onayladı: tabanı 25, kuyruk boş, çifte sayılmaz.
    var p = WatchDhikrSync.Phone(progress: .init(), day: today, today: 20, completed: 0, lastSeq: 0)
    p = WatchDhikrSync.apply(batch[0], to: p, currentDay: today).phone
    w.receive(WatchDhikrSync.snapshot(of: p, currentDay: today))
    #expect(w.today(day: today) == 25 && w.inflight.isEmpty && w.unsent.isEmpty)
    #expect(w.progress.count == 5)
  }

  @Test func watchAdoptsNewerPhoneProgressAndKeepsPendingTotals() {
    let now = Date()
    let today = DhikrShared.dayString(now)
    var w = WatchDhikrLocal()
    w.tap(now: now)
    let future = DhikrShared.stampNow(now) + 5_000
    w.receive(.init(progress: .init(step: 1, count: 12, stamp: future), day: today, today: 100, ackSeq: 0))
    #expect(w.progress.step == 1 && w.progress.count == 12)
    // Saatteki tek dokunuş telefon bilmeden de toplamda durur.
    #expect(w.today(day: today) == 101)
  }

  @Test func watchFinishesTesbihatAndPhoneCountsIt() {
    let now = Date()
    let today = DhikrShared.dayString(now)
    var w = WatchDhikrLocal()
    var last = DhikrShared.Event.counted
    for _ in 0..<100 { last = w.tap(now: now) }
    #expect(last == .finished && w.progress.done)
    #expect(w.tap(now: now) == .finished && w.today(day: today) == 100)
    let batch = w.takeToSend(now: now)
    let p = WatchDhikrSync.apply(batch[0], to: .init(progress: .init(), day: today, today: 0, completed: 0, lastSeq: 0), currentDay: today).phone
    #expect(p.progress.done && p.completed == 1 && p.today == 100)
  }

  @Test func undoAndResetTravelAsDeltaAndProgress() {
    let now = Date()
    let today = DhikrShared.dayString(now)
    var w = WatchDhikrLocal()
    for _ in 0..<3 { w.tap(now: now) }
    let undone = w.undo(now: now)
    #expect(undone)
    #expect(w.progress.count == 2 && w.today(day: today) == 2)
    w.reset(now: now)
    #expect(w.progress.count == 0 && w.today(day: today) == 2)
    let batch = w.takeToSend(now: now)
    #expect(batch.reduce(0) { $0 + $1.delta } == 2)
  }

  @Test func failedSendIsRequeued() {
    let now = Date()
    var w = WatchDhikrLocal()
    w.tap(now: now)
    let batch = w.takeToSend(now: now)
    w.requeue(batch)
    #expect(w.unsent == batch && w.inflight.isEmpty)
    #expect(w.takeToSend(now: now) == batch)
  }

  @Test func sequenceNumbersIncrease() {
    let now = Date()
    var w = WatchDhikrLocal()
    w.tap(now: now); _ = w.takeToSend(now: now)
    w.tap(now: now); let b = w.takeToSend(now: now)
    #expect(b[0].seq > w.ackSeq && w.lastSeq == b[0].seq && w.inflight.count == 2 && w.inflight[0].seq < w.inflight[1].seq)
  }

  @Test func payloadsRoundTripAndOldLocalDecodes() throws {
    let snap = WatchDhikrSnapshot(progress: .init(step: 2, count: 4, stamp: 9), day: day, today: 8, ackSeq: 3)
    #expect(WatchDhikrSync.decode(WatchDhikrSnapshot.self, WatchDhikrSync.encode(snap)!) == snap)
    let empty = try #require(WatchDhikrSync.decode(WatchDhikrLocal.self, Data("{}".utf8)))
    #expect(empty == WatchDhikrLocal())
  }

  @Test func watchStateWithoutQiblaStillDecodes() throws {
    let state = WatchState(language: "tr", appColor: .init(preset: "forest", custom: ""), district: "X", timeZone: nil, days: [], qibla: .init(bearing: 152, place: "Kocaeli"), updatedAt: 1)
    #expect(WatchState.decode(WatchState.encode(state)!)?.qibla?.bearing == 152)
    var json = try #require(JSONSerialization.jsonObject(with: WatchState.encode(state)!) as? [String: Any])
    json.removeValue(forKey: "qibla")
    let old = try JSONSerialization.data(withJSONObject: json)
    #expect(WatchState.decode(old)?.qibla == nil)
  }
}

/// Kendi zikrin: doğrulama, geriye uyumlu kayıt ve saklama.
struct DhikrCustomTests {
  @Test func sanitizeRequiresNameAndLimitsLength() {
    #expect(DhikrShared.sanitizeCustom(name: "   ", note: "x") == nil)
    let long = String(repeating: "a", count: 90)
    #expect(DhikrShared.sanitizeCustom(name: "  " + long + "  ", note: "")?.name.count == 60)
    #expect(DhikrShared.sanitizeCustom(name: "Salavat-ı Şerife", note: " not ")?.note == "not")
  }

  @Test func targetRange() {
    #expect(DhikrShared.parseTarget("1") == 1)
    #expect(DhikrShared.parseTarget("100000") == 100_000)
    #expect(DhikrShared.parseTarget("0") == nil)
    #expect(DhikrShared.parseTarget("100001") == nil)
    #expect(DhikrShared.parseTarget("abc") == nil)
    #expect(DhikrPlan.isCustomTarget(250) && !DhikrPlan.isCustomTarget(99) && !DhikrPlan.isCustomTarget(0))
  }

  @Test func oldStateWithoutNewFieldsDecodes() throws {
    let old = #"{"mode":"free","tesbihat":{"step":1,"count":4,"done":false},"itemId":"salavat","target":100,"count":7,"day":"2026-12-01","today":12,"completedTesbihat":1}"#
    let s = try JSONDecoder().decode(DhikrShared.State.self, from: Data(old.utf8))
    #expect(s.mode == "free" && s.count == 7 && s.today == 12 && s.tesbihat.step == 1)
    #expect(s.customItems.isEmpty && s.tesbihatStamp == 0 && s.watchSeq == 0)
  }

  @Test func customItemRoundTripsAndNamesForWidget() throws {
    var s = DhikrShared.State()
    s.customItems = [.init(id: "custom.abc", name: "Hasbunallah", note: "Allah bana yeter")]
    s.mode = "free"
    s.itemId = "custom.abc"
    s.target = 250
    let defaults = UserDefaults(suiteName: "test.dhikr.\(UUID().uuidString)")!
    DhikrShared.save(s, defaults)
    let back = try #require(DhikrShared.load(defaults))
    #expect(back == s && back.customName("custom.abc") == "Hasbunallah" && back.customName("subhanallah") == nil)
    #expect(back.current.id == "custom.abc" && back.current.target == 250)
  }

  @MainActor @Test func storeAddEditDelete() {
    let store = DhikrStore.shared
    let before = store.customItems.count
    guard let item = store.addCustom(name: "  Test zikri ", note: "n") else { Issue.record("eklenemedi"); return }
    #expect(item.name == "Test zikri" && store.item.id == item.id && store.item.isCustom)
    #expect(store.allItems.contains { $0.id == item.id })
    #expect(store.updateCustom(id: item.id, name: "Yeni ad", note: ""))
    #expect(store.item.displayName == "Yeni ad")
    #expect(store.addCustom(name: " ", note: "") == nil)
    store.setTarget(250)
    #expect(store.target == 250)
    store.deleteCustom(id: item.id)
    #expect(store.customItems.count == before && !store.item.isCustom)
  }
}
