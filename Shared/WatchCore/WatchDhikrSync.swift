import Foundation

/// Tesbihat (33-33-33 ve kapanış) ilerlemesi: telefon (`DhikrShared.State.tesbihat`) ve saat aynı adımları sayar.
/// `stamp` son yazılma anıdır (epoch ms); iki taraf farklıysa son yazan kazanır.
nonisolated struct TasbihProgress: Codable, Equatable, Sendable {
  var step = 0
  var count = 0
  var done = false
  var stamp = 0

  init(step: Int = 0, count: Int = 0, done: Bool = false, stamp: Int = 0) {
    self.step = step
    self.count = count
    self.done = done
    self.stamp = stamp
  }

  var tesbihat: DhikrShared.Tesbihat {
    get { .init(step: step, count: count, done: done) }
    set { step = newValue.step; count = newValue.count; done = newValue.done }
  }

  /// Aynı anda yazılmışsa (ya da hiç damgalanmamışsa) daha ilerideki kazanır; iki taraf aynı sonuca varır.
  fileprivate var rank: Int { (done ? 1_000_000 : 0) + step * 1_000 + count }
}

/// iPhone -> saat (applicationContext["dhikr"]): telefondaki ilerleme, bugünkü toplam ve saatten işlenen son artış.
nonisolated struct WatchDhikrSnapshot: Codable, Equatable, Sendable {
  var progress: TasbihProgress
  /// Telefonun yerel günü "YYYY-MM-DD" ve o günün toplamı (saatten gelen artışlar dahil).
  var day: String
  var today: Int
  /// Telefonun işlediği son saat artışı numarası: saat bundan küçük ya da eşit bekleyenleri atar.
  var ackSeq: Int
}

/// Saat -> iPhone (transferUserInfo["dhikr"]): son gönderimden beri bugünkü toplam farkı ve güncel ilerleme.
/// `seq` artandır; telefon aynı numarayı iki kez işlemez.
nonisolated struct WatchDhikrDelta: Codable, Equatable, Sendable {
  var seq: Int
  var day: String
  var delta: Int
  var progress: TasbihProgress
}

nonisolated enum WatchDhikrSync {
  static func encode<T: Encodable>(_ value: T) -> Data? { try? JSONEncoder().encode(value) }
  static func decode<T: Decodable>(_ type: T.Type, _ data: Data) -> T? { try? JSONDecoder().decode(type, from: data) }

  /// Son yazan kazanır; damga eşitse daha ilerideki, o da eşitse yerel.
  static func merge(local: TasbihProgress, remote: TasbihProgress) -> TasbihProgress {
    if remote.stamp != local.stamp { return remote.stamp > local.stamp ? remote : local }
    return remote.rank > local.rank ? remote : local
  }

  // MARK: - Telefon tarafı

  /// Telefonun saatle ilgili durumu (`DhikrShared.State` alanlarının kopyası).
  struct Phone: Equatable, Sendable {
    var progress: TasbihProgress
    var day: String
    var today: Int
    var completed: Int
    var lastSeq: Int
  }

  /// Saatten gelen artışı uygular. Daha önce işlenmiş numara (`seq <= lastSeq`) hiçbir şeyi değiştirmez.
  /// Gün değişmişse bugünkü toplam önce sıfırlanır; artış başka bir güne aitse (eski paket) toplama eklenmez.
  static func apply(_ d: WatchDhikrDelta, to phone: Phone, currentDay: String) -> (phone: Phone, applied: Bool) {
    guard d.seq > phone.lastSeq else { return (phone, false) }
    var p = phone
    if p.day != currentDay {
      p.day = currentDay
      p.today = 0
      p.completed = 0
    }
    p.lastSeq = d.seq
    let merged = merge(local: p.progress, remote: d.progress)
    if merged.done && !p.progress.done { p.completed += 1 }
    p.progress = merged
    if d.day == currentDay { p.today = max(0, p.today + d.delta) }
    return (p, true)
  }

  static func snapshot(of phone: Phone, currentDay: String) -> WatchDhikrSnapshot {
    WatchDhikrSnapshot(progress: phone.progress, day: currentDay, today: phone.day == currentDay ? phone.today : 0, ackSeq: phone.lastSeq)
  }
}

/// Saatteki kalıcı durum: ilerleme, telefondan bilinen bugünkü toplam ve henüz onaylanmamış artışlar.
/// Bağlantı yokken sayılanlar `unsent`/`inflight` kuyruğunda kalır; telefon onaylayana (`ackSeq`) kadar toplamda görünür.
nonisolated struct WatchDhikrLocal: Codable, Equatable, Sendable {
  var progress = TasbihProgress()
  var baseDay = ""
  var baseToday = 0
  var ackSeq = 0
  var lastSeq = 0
  /// Henüz paketlenmemiş artış (açık parti).
  var pending = 0
  var pendingDay = ""
  /// İlerleme son pakete girmedi.
  var dirty = false
  /// Paketlendi ama gönderilmedi.
  var unsent: [WatchDhikrDelta] = []
  /// Gönderildi, telefon henüz onaylamadı.
  var inflight: [WatchDhikrDelta] = []

  static let queueLimit = 500

  init() {}

  /// Eski ya da eksik kayıt bozulmasın.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init()
    progress = try c.decodeIfPresent(TasbihProgress.self, forKey: .progress) ?? progress
    baseDay = try c.decodeIfPresent(String.self, forKey: .baseDay) ?? ""
    baseToday = try c.decodeIfPresent(Int.self, forKey: .baseToday) ?? 0
    ackSeq = try c.decodeIfPresent(Int.self, forKey: .ackSeq) ?? 0
    lastSeq = try c.decodeIfPresent(Int.self, forKey: .lastSeq) ?? 0
    pending = try c.decodeIfPresent(Int.self, forKey: .pending) ?? 0
    pendingDay = try c.decodeIfPresent(String.self, forKey: .pendingDay) ?? ""
    dirty = try c.decodeIfPresent(Bool.self, forKey: .dirty) ?? false
    unsent = try c.decodeIfPresent([WatchDhikrDelta].self, forKey: .unsent) ?? []
    inflight = try c.decodeIfPresent([WatchDhikrDelta].self, forKey: .inflight) ?? []
  }

  /// Ekranda gösterilen bugünkü toplam: telefonun bildirdiği + onaysız artışlar.
  func today(day: String) -> Int {
    var total = baseDay == day ? baseToday : 0
    for d in unsent + inflight where d.day == day { total += d.delta }
    if pendingDay == day { total += pending }
    return max(0, total)
  }

  var current: (id: String, count: Int, target: Int) {
    let step = DhikrShared.steps[min(progress.step, DhikrShared.steps.count - 1)]
    return (step.id, progress.done ? step.target : progress.count, step.target)
  }

  @discardableResult
  mutating func tap(now: Date = Date()) -> DhikrShared.Event {
    guard !progress.done else { return .finished }
    let day = DhikrShared.dayString(now)
    if pendingDay != day { closeBatch(now: now) }
    let (next, event) = DhikrShared.tap(progress.tesbihat)
    progress.tesbihat = next
    progress.stamp = DhikrShared.stampNow(now)
    pendingDay = day
    pending += 1
    dirty = true
    return event
  }

  /// Son dokunuşu geri alır (adım geçişi geri alınmaz); telefondakiyle aynı kural.
  @discardableResult
  mutating func undo(now: Date = Date()) -> Bool {
    guard !progress.done, progress.count > 0 else { return false }
    let day = DhikrShared.dayString(now)
    if pendingDay != day { closeBatch(now: now) }
    progress.count -= 1
    progress.stamp = DhikrShared.stampNow(now)
    pendingDay = day
    // Telefon bugünkü toplamı 0'ın altına indirmez; saat de tek yönlü fark gönderir, telefon kırpar.
    pending -= 1
    dirty = true
    return true
  }

  mutating func reset(now: Date = Date()) {
    progress = TasbihProgress(stamp: DhikrShared.stampNow(now))
    dirty = true
  }

  /// Açık partiyi kapatır; gönderilecek bir şey varsa `unsent`e ekler.
  mutating func closeBatch(now: Date = Date()) {
    guard pending != 0 || dirty else { return }
    let day = pendingDay.isEmpty ? DhikrShared.dayString(now) : pendingDay
    lastSeq = max(lastSeq + 1, DhikrShared.stampNow(now))
    unsent.append(WatchDhikrDelta(seq: lastSeq, day: day, delta: pending, progress: progress))
    if unsent.count + inflight.count > Self.queueLimit { unsent.removeFirst(unsent.count + inflight.count - Self.queueLimit) }
    pending = 0
    pendingDay = ""
    dirty = false
  }

  /// Gönderilecek paketleri verir ve onay beklemeye alır.
  mutating func takeToSend(now: Date = Date()) -> [WatchDhikrDelta] {
    closeBatch(now: now)
    let out = unsent
    inflight += out
    unsent = []
    return out
  }

  /// Telefondan durum geldi: onaylananlar kuyruktan düşer, ilerleme son yazana göre birleşir.
  mutating func receive(_ s: WatchDhikrSnapshot) {
    ackSeq = max(ackSeq, s.ackSeq)
    unsent.removeAll { $0.seq <= s.ackSeq }
    inflight.removeAll { $0.seq <= s.ackSeq }
    baseDay = s.day
    baseToday = s.today
    let merged = WatchDhikrSync.merge(local: progress, remote: s.progress)
    if merged != progress {
      progress = merged
      // Açık parti yeni ilerlemeyle çelişmesin diye yalnız fark kalır; ilerleme telefondan geldi, yeniden gönderme.
      if merged == s.progress { dirty = false }
    }
  }
}

nonisolated extension WatchDhikrLocal {
  /// Gönderilemeyen paketleri sıraya geri koyar (oturum etkin değildi).
  mutating func requeue(_ batch: [WatchDhikrDelta]) {
    let seqs = Set(batch.map(\.seq))
    inflight.removeAll { seqs.contains($0.seq) }
    unsent.insert(contentsOf: batch, at: 0)
  }
}

nonisolated extension WatchStore {
  private static var dhikrKey: String { "salah_watch_dhikr_v1" }

  static func loadDhikr() -> WatchDhikrLocal? {
    defaults.data(forKey: dhikrKey).flatMap { WatchDhikrSync.decode(WatchDhikrLocal.self, $0) }
  }

  static func saveDhikr(_ local: WatchDhikrLocal) {
    guard let data = WatchDhikrSync.encode(local) else { return }
    defaults.set(data, forKey: dhikrKey)
  }
}
