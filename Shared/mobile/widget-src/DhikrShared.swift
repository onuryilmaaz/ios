import Foundation

/// Zikir kontrolünün ikonu: sayıyı gösteren özel sembolün adı (DhikrCountSymbols.xcassets). Negatif 0, 999 üstü "999plus".
nonisolated func dhikrCountSymbolName(_ count: Int) -> String {
  count > 999 ? "dhikr.count.999plus" : "dhikr.count.\(max(count, 0))"
}

/// Zikirmatik durumu ve kuralları. Uygulama (`DhikrStore`) ve widget (`DhikrWidget`, `DhikrTapIntent`) aynı dosyayı
/// derler; durum App Group'ta (`salah_dhikr_v1`) tutulur, böylece ana ekrandan sayılan zikir uygulamada da görünür.
/// Android `core/dhikr/DhikrStore.kt` aynı kurallar.
/// Tesbihat: Müslim, Mesâcid 146 (33 Sübhânallâh, 33 Elhamdülillâh, 33 Allâhü ekber, bir tehlil ile yüze tamamlanır).
nonisolated enum DhikrShared {
  static let suite = "group.com.onur6541.salah.shared"
  static let key = "salah_dhikr_v1"

  /// Arapça metinler (ad, okunuş ve anlam dil dosyalarında).
  static let arabic: [String: String] = [
    "subhanallah": "سُبْحَانَ اللّٰهِ",
    "elhamdulillah": "اَلْحَمْدُ لِلّٰهِ",
    "allahuekber": "اَللّٰهُ اَكْبَرُ",
    "tehlil": "لَا اِلٰهَ اِلَّا اللّٰهُ",
    "istigfar": "اَسْتَغْفِرُ اللّٰهَ",
    "salavat": "اَللّٰهُمَّ صَلِّ عَلٰى مُحَمَّدٍ",
    "tesbihatClosing": "لَا اِلٰهَ اِلَّا اللّٰهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلٰى كُلِّ شَيْءٍ قَدِيرٌ",
  ]
  /// Serbest zikirler ve varsayılan hedefleri.
  static let items: [(id: String, target: Int)] = [
    ("subhanallah", 33), ("elhamdulillah", 33), ("allahuekber", 33), ("tehlil", 100), ("istigfar", 100), ("salavat", 100),
  ]
  static let steps: [(id: String, target: Int)] = [("subhanallah", 33), ("elhamdulillah", 33), ("allahuekber", 33), ("tesbihatClosing", 1)]

  struct Tesbihat: Codable, Equatable, Sendable {
    var step = 0
    var count = 0
    var done = false
  }

  enum Event: Equatable, Sendable { case counted, stepDone, finished }

  /// Kullanıcının kendi zikri (yalnız bu cihazda ve App Group'ta; sunucuya gitmez). Kimlik "custom.<uuid>".
  /// `updatedAt` (epoch ms) ve `deleted` hesap eşlemesi içindir (`DhikrSync`); eski kayıtlarda yoktur (0 / false).
  struct CustomItem: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var note = ""
    var updatedAt = 0
    var deleted = false

    init(id: String, name: String, note: String = "", updatedAt: Int = 0, deleted: Bool = false) {
      self.id = id
      self.name = name
      self.note = note
      self.updatedAt = updatedAt
      self.deleted = deleted
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      name = try c.decode(String.self, forKey: .name)
      note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
      if let v = try? c.decodeIfPresent(Int.self, forKey: .updatedAt) {
        updatedAt = v
      } else if let str = try? c.decodeIfPresent(String.self, forKey: .updatedAt), let v = Int(str) {
        updatedAt = v
      }
      deleted = (try? c.decodeIfPresent(Bool.self, forKey: .deleted)) ?? false
    }
  }

  /// Gün günlüğü: (gün, zikir) başına bu cihazın sayısı, son bu kadar gün tutulur.
  static let logDays = 60

  /// Günlükte tutulacak en eski gün anahtarı (bugün dahil `logDays` gün).
  static func logCutoff(_ now: Date = Date()) -> String {
    dayString(Calendar.current.date(byAdding: .day, value: -(logDays - 1), to: now) ?? now)
  }

  /// Günlüğe `n` ekler (negatifse düşer, sıfırın altına inmez); eski günler budanır.
  static func bump(_ s: inout State, id: String, by n: Int, day: String, now: Date = Date()) {
    if n != 0 {
      var row = s.dayLog[day] ?? [:]
      let v = max(0, (row[id] ?? 0) + n)
      if v == 0 { row[id] = nil } else { row[id] = v }
      s.dayLog[day] = row.isEmpty ? nil : row
    }
    let cutoff = logCutoff(now)
    s.dayLog = s.dayLog.filter { $0.key >= cutoff }
  }

  /// Şu an sayılan zikrin kimliği (serbest: seçili; tesbihat: adım).
  static func currentItemId(_ s: State) -> String {
    s.mode == "free" ? s.itemId : steps[min(s.tesbihat.step, steps.count - 1)].id
  }

  /// Saatten gelen toplu artışı adımlara dağıtır: sondan geriye, her adımda en çok orada sayılan kadar.
  static func attribute(delta: Int, progress p: Tesbihat) -> [(id: String, n: Int)] {
    guard delta > 0 else { return delta < 0 ? [(steps[min(p.step, steps.count - 1)].id, delta)] : [] }
    var out: [(id: String, n: Int)] = []
    var remaining = delta
    var idx = min(p.step, steps.count - 1)
    var available = p.done ? steps[idx].target : p.count
    while remaining > 0 {
      let take = min(remaining, available)
      if take > 0 { out.append((steps[idx].id, take)) }
      remaining -= take
      idx -= 1
      if idx < 0 { break }
      available = steps[idx].target
    }
    if remaining > 0 { out.append((steps[min(p.step, steps.count - 1)].id, remaining)) }
    return out
  }

  /// Kendi zikirlerin birleştirmesi: `updatedAt` büyük olan kazanır (eşitse yerel kalır); silinen zikir `tombstones`'a geçer.
  static func mergeCustoms(local: [CustomItem], tombstones: [CustomItem], remote: [CustomItem]) -> (items: [CustomItem], tombstones: [CustomItem]) {
    var items = local
    var dead = tombstones
    for r in remote {
      let li = items.firstIndex { $0.id == r.id }
      let di = dead.firstIndex { $0.id == r.id }
      let localStamp = li.map { items[$0].updatedAt } ?? di.map { dead[$0].updatedAt }
      if let localStamp, r.updatedAt <= localStamp { continue }
      if let li { items.remove(at: li) }
      if let di { dead.remove(at: di) }
      if r.deleted { dead.append(r) } else { items.append(r) }
    }
    return (items, dead)
  }

  static let customPrefix = "custom."
  static let customNameMax = 60
  static let customNoteMax = 140
  static let customLimit = 50
  static let targetMax = 100_000

  static func isCustom(_ id: String) -> Bool { id.hasPrefix(customPrefix) }

  /// Ad zorunlu (boşluklar kırpılır, en çok 60 karakter); not isteğe bağlı (en çok 140). Geçersizse nil.
  static func sanitizeCustom(name: String, note: String) -> (name: String, note: String)? {
    let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(customNameMax))
    guard !n.isEmpty else { return nil }
    return (n, String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(customNoteMax)))
  }

  /// Özel hedef 1...100000; aksi halde nil.
  static func parseTarget(_ text: String) -> Int? {
    guard let v = Int(text.trimmingCharacters(in: .whitespaces)), (1...targetMax).contains(v) else { return nil }
    return v
  }

  struct State: Codable, Equatable, Sendable {
    var mode = "tesbihat"
    var tesbihat = Tesbihat()
    var itemId = "subhanallah"
    var target = 33
    var count = 0
    var day = ""
    var today = 0
    var completedTesbihat = 0
    /// Kullanıcının eklediği zikirler.
    var customItems: [CustomItem] = []
    /// Silinen zikirlerin işareti (hesaba bildirilene kadar); listede görünmez.
    var customTombstones: [CustomItem] = []
    /// Son `logDays` gün: gün -> zikir kimliği -> bu cihazın sayısı.
    var dayLog: [String: [String: Int]] = [:]
    /// Tesbihat ilerlemesinin son yazılma anı (epoch ms); saatle birleştirmede son yazan kazanır.
    var tesbihatStamp = 0
    /// Saatten uygulanan son artış numarası (aynı paketi iki kez saymamak için).
    var watchSeq = 0

    init() {}

    /// Eski kayıtlarda olmayan alanlar varsayılana düşer (kayıt bozulmaz).
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      self.init()
      mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? mode
      tesbihat = try c.decodeIfPresent(Tesbihat.self, forKey: .tesbihat) ?? tesbihat
      itemId = try c.decodeIfPresent(String.self, forKey: .itemId) ?? itemId
      target = try c.decodeIfPresent(Int.self, forKey: .target) ?? target
      count = try c.decodeIfPresent(Int.self, forKey: .count) ?? count
      day = try c.decodeIfPresent(String.self, forKey: .day) ?? day
      today = try c.decodeIfPresent(Int.self, forKey: .today) ?? today
      completedTesbihat = try c.decodeIfPresent(Int.self, forKey: .completedTesbihat) ?? completedTesbihat
      customItems = (try? c.decodeIfPresent([CustomItem].self, forKey: .customItems)) ?? []
      customTombstones = (try? c.decodeIfPresent([CustomItem].self, forKey: .customTombstones)) ?? []
      dayLog = (try? c.decodeIfPresent([String: [String: Int]].self, forKey: .dayLog)) ?? [:]
      tesbihatStamp = try c.decodeIfPresent(Int.self, forKey: .tesbihatStamp) ?? 0
      watchSeq = try c.decodeIfPresent(Int.self, forKey: .watchSeq) ?? 0
    }

    /// Seçili özel zikir (yoksa nil).
    var selectedCustom: CustomItem? { customItems.first { $0.id == itemId } }

    /// Gösterilecek ad: özel zikirde kullanıcının adı, aksi halde nil (hazır zikir dil dosyasından okunur).
    func customName(_ id: String) -> String? { customItems.first { $0.id == id }?.name }

    /// Ekranda gösterilen zikir, sayı ve hedef.
    var current: (id: String, count: Int, target: Int) {
      if mode == "free" { return (itemId, count, target) }
      let step = DhikrShared.steps[min(tesbihat.step, DhikrShared.steps.count - 1)]
      return (step.id, tesbihat.done ? step.target : tesbihat.count, step.target)
    }

    func todayCount(_ now: Date = Date()) -> Int { day == DhikrShared.dayString(now) ? today : 0 }
  }

  /// Tesbihatta bir dokunuş: adım dolunca sonrakine geçer, son adımda tamamlanır.
  static func tap(_ s: Tesbihat) -> (Tesbihat, Event) {
    guard !s.done else { return (s, .finished) }
    var next = s
    next.count += 1
    guard next.count >= steps[next.step].target else { return (next, .counted) }
    if next.step == steps.count - 1 {
      next.done = true
      return (next, .finished)
    }
    next.step += 1
    next.count = 0
    return (next, .stepDone)
  }

  /// Serbest zikirde hedefe ulaşıldı mı (0 = hedefsiz); hedefin katlarında da.
  static func reachedTarget(count: Int, target: Int) -> Bool { target > 0 && count > 0 && count % target == 0 }

  /// Bir dokunuş (gün değiştiyse günlük toplam sıfırlanır).
  static func tap(_ state: State, now: Date = Date()) -> (State, Event) {
    var s = rolled(state, now: now)
    let countedId = currentItemId(s)
    var event = Event.counted
    if s.mode == "free" {
      s.count += 1
      if reachedTarget(count: s.count, target: s.target) { event = .stepDone }
    } else {
      guard !s.tesbihat.done else { return (s, .finished) }
      (s.tesbihat, event) = tap(s.tesbihat)
      s.tesbihatStamp = stampNow(now)
      if event == .finished { s.completedTesbihat += 1 }
    }
    s.today += 1
    bump(&s, id: countedId, by: 1, day: s.day, now: now)
    return (s, event)
  }

  static func stampNow(_ now: Date = Date()) -> Int { Int(now.timeIntervalSince1970 * 1000) }

  static func rolled(_ state: State, now: Date = Date()) -> State {
    let day = dayString(now)
    guard state.day != day else { return state }
    var s = state
    s.day = day
    s.today = 0
    s.completedTesbihat = 0
    return s
  }

  static func dayString(_ d: Date) -> String {
    let c = PrayerZone.deviceCalendar.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  static func load(_ defaults: UserDefaults? = UserDefaults(suiteName: suite)) -> State? {
    guard let data = defaults?.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(State.self, from: data)
  }

  static func save(_ state: State, _ defaults: UserDefaults? = UserDefaults(suiteName: suite)) {
    guard let data = try? JSONEncoder().encode(state) else { return }
    defaults?.set(data, forKey: key)
  }
}
