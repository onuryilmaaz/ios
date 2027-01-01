import Foundation

/// Widget verisini uygulamanın durumundan güncel tutar. RN'de bu iş PrayerTimesCard,
/// PrayerTrackerCard, HomeScreen, language.store ve App.tsx'e dağılmıştı.
@MainActor
enum WidgetSync {
  private static var times: PrayerTimes?
  private static var windowTimer: Task<Void, Never>?

  /// Açılışta ve öne gelişte: dil, sunucu adresi, premium erişimi, bekleyen "Kıldım"lar, ayetler.
  static func activate() async {
    WidgetBridge.setLanguage(Localizer.shared.language.rawValue)
    StudioSync.publish()
    WatchBridge.shared.push(force: true)
    WidgetBridge.setAPIURL(APIClient.shared.baseURL.absoluteString)
    // Premium kapalı: widget'lar herkese açık (RN: setPremiumStatus(!PREMIUM_ENABLED || isPremium)).
    WidgetBridge.setPremiumAccess(true)
    WidgetBridge.updateHijri(ReligiousCalendarService.cached())
    await processPendingPrayers()
    await processRamadanMarks()
    ramadanChanged()
    await syncVerses()
    await syncInspirationDay()
    await syncLockVerses()
    await syncDailyReading()
    WidgetBridge.updateHijri(await ReligiousCalendarService.load())
  }

  /// Oruç işareti ya da Ramazan modu değişti.
  static func ramadanChanged() {
    WatchBridge.shared.push()
    let window = RamadanSchedule.window(ReligiousCalendarService.cached())
    WidgetBridge.updateRamadan(on: RamadanMode.shared.isOn(), window: window, fasted: RamadanStore.shared.ledger.days(window.hijriYear).sorted())
  }

  private static func processRamadanMarks() async {
    let marks = WidgetBridge.takeRamadanMarks(account: OfflineQueue.shared.accountID)
    guard !marks.isEmpty else { return }
    await RamadanStore.shared.applyWidgetMarks(marks, hijriYear: RamadanSchedule.window(ReligiousCalendarService.cached()).hijriYear)
  }

  static func languageChanged() async {
    WidgetBridge.setLanguage(Localizer.shared.language.rawValue)
    WatchBridge.shared.push()
    WidgetBridge.updateHijri(ReligiousCalendarService.cached())
    await syncVerses()
    await syncInspirationDay()
    await syncLockVerses()
    await syncDailyReading()
  }

  /// Vakit widget'ı ve Live Activity. Kılınan namaz ya da vakit geçişi pencereyi değiştirir;
  /// pencere bitince kendiliğinden yeniden hesaplanır.
  static func updatePrayer(_ times: PrayerTimes?) {
    // Vakit önbelleği değişti: Apple Watch paketi de güncellenir (eşleşmiş saat yoksa etkisiz).
    WatchBridge.shared.push()
    if let times { self.times = times }
    guard let times = self.times else { return }
    let completed = GamificationStore.shared.stats?.today_prayers ?? []
    let now = Date()
    let w = PrayerWindow.compute(times, completed: completed, now: now, tomorrow: PrayerTimesService.tomorrowTimes(now: now))
    WidgetBridge.updatePrayerTimes(times, window: w)
    PrayerLiveActivity.sync(times: times, completed: completed, now: now)

    windowTimer?.cancel()
    windowTimer = Task {
      try? await Task.sleep(for: .seconds(max(1, w.end.timeIntervalSince(now) + 1)))
      guard !Task.isCancelled else { return }
      // İmsakta yeni namaz günü başlar: dünün işaretleri kalkar.
      GamificationStore.shared.ensureFreshToday()
      updatePrayer(nil)
    }
  }

  /// Widget'ın sunucuya gönderemeyip sıraya koyduğu vakitler normal takip akışıyla işlenir.
  private static func processPendingPrayers() async {
    // Oturum yüklenmeden App Group kuyruğunu tüketme.
    guard AuthStore.shared.isAuthenticated, !DebugLaunch.isIsolated else { return }
    guard let owner = AuthStore.shared.user?.id else { return }
    var queued = false
    for p in WidgetBridge.takePendingPrayers() {
      let target = p.owner ?? owner
      // Başka güne ya da hesaba ait işaret o gün ve hesapla kuyruğa girer.
      if AuthStore.shared.user?.id != target || (p.date ?? islamicDateString()) != islamicDateString() {
        enqueue(p, owner: target)
        queued = true
        continue
      }
      do {
        _ = try await GamificationStore.shared.trackPrayer(p.id, isKaza: p.kaza)
      } catch is CancellationError {
        // İptalde kayıt kuyrukta kalmıştır.
      } catch {
        // Ağ hatası trackPrayer içinde zaten kuyruğa alınır. Buraya kalan
        // geçici sunucu/oturum hataları da widget işaretini kaybettirmesin.
        if (error as? APIError)?.status != 400 { enqueue(p, owner: target) }
      }
    }
    if queued { await OfflineQueue.shared.flush() }
  }

  /// Çıkışta: bekleyen widget işaretleri ayrılan hesabın kuyruğuna taşınır.
  static func stashPending(owner: String) {
    for p in WidgetBridge.takePendingPrayers() { enqueue(p, owner: p.owner ?? owner) }
    WidgetBridge.claimRamadanMarks(owner)
  }

  private static func enqueue(_ p: WidgetPendingPrayer, owner: String) {
    OfflineQueue.shared.enqueue(method: "post", url: "/prayer/track",
      body: ["prayer_time": .string(p.id), "is_kaza": .bool(p.kaza), "date": .string(p.date ?? islamicDateString())], owner: owner)
  }

  // MARK: - Kilit ekranı ayetleri (RN: modules/liveActivity/widgetVerses.ts)

  private struct StoredVerses: Codable {
    var lang: String
    var items: [Verse]
    struct Verse: Codable { var date, text, source, arabic: String; var rev: Int? }
  }

  private static let versesKey = "@salah_widget_verses_v1"
  private static let daysAhead = 7
  /// Elde bu kadar günden az kaldıysa liste tamamlanır.
  private static let refillBelow = 4
  /// Kilit ekranı dikdörtgeni ~4 satır; çok uzun mealler kesiliyor.
  private static let maxText = 170
  private static var versesTask: Task<Void, Never>?

  /// Widget gece yarısı kendi zaman çizelgesinden o günün ayetine geçer; böylece gün
  /// dönümünde uygulama açılmadan da içerik değişir.
  static func syncVerses(force: Bool = false) async {
    if let versesTask { return await versesTask.value }
    let task = Task { await runVerses(force: force) }
    versesTask = task
    await task.value
    versesTask = nil
  }

  // MARK: - Günün içeriği (konu seçiliyse en çok 6 öğe, widget 4 saatlik dilimlerde gezer)

  private struct StoredDay: Codable {
    var date, lang, topics: String
    var items: [Verse]
    var rev: Int?
    struct Verse: Codable { var text, source, arabic: String; var ref: String? }
  }

  private static let dayKey = "@salah_widget_day_v1"

  /// Konu seçili değilse anahtar silinir ve widget eski tek öğe (ya da günün ayeti) biçimine döner.
  static func syncInspirationDay() async {
    guard !DebugLaunch.isIsolated else { return }
    let topics = NotificationStore.shared.preferences.inspirationTopics
    let today = localDateString()
    guard !topics.isEmpty else { return WidgetBridge.updateInspirationDay([], date: today) }
    let lang = Localizer.shared.language.rawValue, signature = topics.sorted().joined(separator: ",")
    var stored = LocalStore.decode(StoredDay.self, dayKey)
    let changed = stored?.date != today || stored?.lang != lang || stored?.topics != signature
    if changed || MealRevision.claim("day|\(today)|\(lang)|\(signature)", stale: stored?.rev != MealRevision.current) {
      var items: [StoredDay.Verse] = []
      for ref in TopicPicker.day(topics, date: today) {
        guard let v = await TopicVerses.load(ref), !v.text.isEmpty else { continue }
        items.append(.init(text: v.text, source: v.source, arabic: v.arabic))
      }
      // Ağ yok: eldekini koru; bugüne ait olmayan içerik widget'ta zaten yok sayılır.
      // Meal yenilemesi yarım kalırsa eski gün olduğu gibi kalır.
      if !items.isEmpty, changed || items.count >= (stored?.items.count ?? 0) {
        stored = StoredDay(date: today, lang: lang, topics: signature, items: items, rev: MealRevision.current)
        LocalStore.encode(stored, for: dayKey)
      } else if changed {
        return
      }
    }
    guard let stored else { return }
    WidgetBridge.updateInspirationDay(stored.items.map { ["text": $0.text, "source": $0.source, "type": "ayet", "arabic": $0.arabic] }, date: today)
  }

  // MARK: - Kilit ekranı saatlik ayetleri (havuz: lockVerses.json)

  private struct StoredLockDay: Codable {
    var date: String
    var items: [Verse]
    struct Verse: Codable { var text, source, arabic: String; var ref: String? }
    var rev: Int?
  }
  private struct StoredLock: Codable {
    var lang: String
    /// Havuz imzası (`LockVerses.signature`); eski kayıtta yok, o zaman günler yeniden üretilir.
    var pool: String?
    var days: [StoredLockDay]
  }

  private static let lockKey = "@salah_widget_lock_v1"

  static func syncLockVerses() async {
    guard !DebugLaunch.isIsolated else { return }
    let lang = Localizer.shared.language.rawValue
    let today = localDateString()
    let tomorrow = localDateString(Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
    let pool = LockVerses.signature(LockVerses.refs)
    let stored = LocalStore.decode(StoredLock.self, lockKey)
    var days: [StoredLockDay] = []
    for date in [today, tomorrow] {
      // Eski önbellekte (ref alanı yok) gün yeniden üretilir.
      var old: StoredLockDay?
      if let have = stored, have.lang == lang, have.pool == pool { old = have.days.first(where: { $0.date == date }) }
      if let day = old, day.items.allSatisfy({ !($0.ref ?? "").isEmpty }),
        !MealRevision.claim("lock|\(lang)|\(date)", stale: day.rev != MealRevision.current)
      {
        days.append(day)
        continue
      }
      var items: [StoredLockDay.Verse] = []
      for ref in LockVerses.order(LockVerses.refs, date: date) {
        guard let v = await TopicVerses.load(ref), !v.text.isEmpty else {
          // Meal yenilemesinde elde tam gün var: ağ yoksa bütün havuzu deneme.
          if old != nil { break }
          continue
        }
        let end = min(ref.to, ref.a + TopicVerses.maxRange - 1)
        items.append(.init(text: v.text, source: v.source, arabic: v.arabic, ref: end > ref.a ? "\(ref.s):\(ref.a)-\(end)" : "\(ref.s):\(ref.a)"))
        if items.count >= LockVerses.maxItems { break }
      }
      // Ağ yok: eldekini koru.
      if let old, items.count < old.items.count {
        days.append(old)
      } else if !items.isEmpty {
        days.append(StoredLockDay(date: date, items: items, rev: MealRevision.current))
      }
    }
    guard !days.isEmpty else { return }
    // Ref'siz eski günler yeniden üretildiyse de kaydedilir; yoksa her açılışta yeniden çekilir.
    let refsChanged = stored?.days.contains { day in days.contains { $0.date == day.date } && day.items.contains { ($0.ref ?? "").isEmpty } } ?? false
    if stored?.lang != lang || stored?.pool != pool || stored?.days.map(\.date) != days.map(\.date)
      || stored?.days.map(\.rev) != days.map(\.rev) || refsChanged {
      LocalStore.encode(StoredLock(lang: lang, pool: pool, days: days), for: lockKey)
    }
    WidgetBridge.updateLockVerses(days.map { day in
      ["date": day.date, "items": day.items.map { ["text": $0.text, "source": $0.source, "type": "ayet", "arabic": $0.arabic, "ref": $0.ref ?? ""] }]
    })
  }

  private static func runVerses(force: Bool) async {
    guard !DebugLaunch.isIsolated else { return }
    let topics = NotificationStore.shared.preferences.inspirationTopics
    // Konu seçimi değişince önceden yazılmış günlük ayetler atılır (dil alanına konu imzası eklenir).
    let lang = Localizer.shared.language.rawValue + (topics.isEmpty ? "" : "|" + topics.sorted().joined(separator: ","))
    let today = localDateString()
    let stored = LocalStore.decode(StoredVerses.self, versesKey)
    var items = !force && stored?.lang == lang ? (stored?.items ?? []).filter { $0.date >= today } : []
    let before = items.count

    // Eski meal revizyonuyla saklanan günler yeniden çekilir; alınamazsa eldeki kalır.
    var renewed = false
    for i in items.indices where MealRevision.claim("widget|\(lang)|\(items[i].date)", stale: items[i].rev != MealRevision.current) {
      guard let v = await pickVerse(items[i].date) else { break }
      items[i] = v
      renewed = true
    }

    if items.count < refillBelow {
      let have = Set(items.map(\.date))
      for i in 0..<daysAhead {
        let date = localDateString(Calendar.current.date(byAdding: .day, value: i, to: Date()) ?? Date())
        if have.contains(date) { continue }
        guard let v = await pickVerse(date) else { break }  // ağ yok: eldekiyle devam
        items.append(v)
      }
      items.sort { $0.date < $1.date }
    }

    guard !items.isEmpty else { return }
    // Değişmediyse de yaz: widget eklendikten sonra veri hiç gelmemiş olabilir.
    WidgetBridge.updateVerses(items.map { ["date": $0.date, "text": $0.text, "source": $0.source, "arabic": $0.arabic] })
    if items.count != before || stored?.lang != lang || force || renewed {
      LocalStore.encode(StoredVerses(lang: lang, items: items), for: versesKey)
    }
  }

  private static func pickVerse(_ date: String) async -> StoredVerses.Verse? {
    let topics = NotificationStore.shared.preferences.inspirationTopics
    if !topics.isEmpty {
      // Konu seçiliyse yalnız o konuların ayetleri (günlük kararlı sıra).
      for ref in TopicPicker.shuffled(TopicCatalog.refs(for: topics), seed: date) {
        guard let v = await TopicVerses.load(ref), !v.text.isEmpty else { continue }
        return .init(date: date, text: v.text, source: v.source, arabic: v.arabic, rev: MealRevision.current)
      }
      return nil
    }
    var fallback: StoredVerses.Verse?
    for _ in 0..<3 {
      guard let r = await QuranService.randomVerse(), !r.verse.translation.text.isEmpty else { continue }
      let item = StoredVerses.Verse(
        date: date,
        text: r.verse.translation.text.trimmingCharacters(in: .whitespacesAndNewlines),
        source: t("notif.verseRef", ["surah": surahName(r.surah, withSuffix: true), "verse": r.verse.verse_number]),
        arabic: r.verse.verse_simplified, rev: MealRevision.current)
      if item.text.count <= maxText { return item }
      if fallback == nil || item.text.count < fallback!.text.count { fallback = item }
    }
    return fallback
  }
}
