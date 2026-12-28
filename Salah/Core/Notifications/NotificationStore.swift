import Foundation

@Observable
final class NotificationStore {
  static let shared = NotificationStore()
  /// V3: ezan sesi varsayılanı kapandı; güncellemeden sonraki ilk açılış eski (ezan sesi
  /// gömülü) planı throttle'a takılmadan yeniden kursun. RN'in V2 damgası da devralınmaz.
  static let lastScheduleKey = "NOTIF_LAST_RESCHEDULE_AT_V3"
  static let signatureKey = "NOTIF_PLAN_SIGNATURE_V1"
  /// 1. aşamada kurulan türler (vakit, vakit hatırlatması, kılınmadı).
  static let phaseOneTypes: Set<String> = [PlannedNotification.Kind.prayerTime.rawValue, PlannedNotification.Kind.prayerReminder.rawValue, PlannedNotification.Kind.missed.rawValue]

  private(set) var preferences: NotificationPreferences
  private(set) var permission = NotificationPermission.unknown
  private(set) var isScheduling = false
  private(set) var lastError: String?
  private(set) var revision = 0
  @ObservationIgnored private let delivery: any NotificationDelivery
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private let loadDays: () async -> [PrayerDay]
  @ObservationIgnored private let loadPools: () async -> (verses: [NotificationInspiration], hadiths: [NotificationInspiration])
  @ObservationIgnored private let loadCalendar: () async -> ReligiousCalendar
  @ObservationIgnored private let persists: Bool
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var forceNext = false
  @ObservationIgnored private var lastScheduled: Double?
  /// Son kurulan planın girdileri; biri değişince (ör. saat dilimi, gün, alarm) plan beklemeden yeniden kurulur.
  @ObservationIgnored private var lastSignature: String?

  init(
    preferences: NotificationPreferences? = nil,
    delivery: any NotificationDelivery = SystemNotificationDelivery(),
    now: @escaping () -> Date = { Date() },
    loadDays: @escaping () async -> [PrayerDay] = {
      return await PrayerTimesService.upcomingDays(districtId: Locations.selectedDistrictId)
    },
    loadPools: @escaping () async -> (verses: [NotificationInspiration], hadiths: [NotificationInspiration]) = { await NotificationContentPool.load(topics: NotificationPreferences.read().inspirationTopics) },
    loadCalendar: @escaping () async -> ReligiousCalendar = { await ReligiousCalendarService.load() },
    persists: Bool = true
  ) {
    if persists, !DebugLaunch.isIsolated { NotificationOptIn.keepLegacyFrequency() }
    self.preferences = preferences ?? NotificationPreferences.read()
    self.delivery = delivery
    self.now = now
    self.loadDays = loadDays
    self.loadPools = loadPools
    self.loadCalendar = loadCalendar
    self.persists = persists
    if persists {
      lastScheduled = LocalStore.string(Self.lastScheduleKey).flatMap(Double.init)
      lastSignature = LocalStore.string(Self.signatureKey)
      if LocalStore.string("PRAYER_NOTIFICATION_OFFSETS") == nil, LocalStore.string("PRAYER_NOTIFICATION_OFFSET") != nil {
        LocalStore.encode(self.preferences.offsets, for: "PRAYER_NOTIFICATION_OFFSETS")
      }
    }
  }

  func setEnabled(_ enabled: Bool) async -> Bool {
    if enabled {
      do {
        guard try await delivery.requestPermission() else { permission = .denied; return false }
      } catch { lastError = String(describing: error); return false }
      permission = .allowed
    }
    if persists { NotificationOptIn.remember(enabled) }
    update { $0.enabled = enabled }
    // İçerik indirme sürerken ana anahtar kapatılabilsin; update planlamayı başlatır.
    return true
  }

  func update(_ change: (inout NotificationPreferences) -> Void) {
    change(&preferences)
    revision += 1
    forceNext = true
    invalidateSchedule()
    if persists { save() }
    // Bir ağ isteği sürerken kapat/sessize al hemen etkili olsun.
    if !preferences.enabled || preferences.isMuted(at: now()) { delivery.removePending() }
    Task { await reschedule(force: true) }
  }

  func mute(minutes: Int) {
    update { $0.muteUntil = now().addingTimeInterval(Double(max(1, minutes)) * 60) }
  }

  func unmute() { update { $0.muteUntil = nil } }

  func refreshMute() {
    if let date = preferences.muteUntil, date <= now() {
      preferences.muteUntil = nil
      if persists { LocalStore.set(nil, for: "NOTIFICATION_MUTE_UNTIL") }
      // Sessiz aralık sonrası zaten kurulu; throttle boyunca iptal etmeye gerek yok.
    }
  }

  func reschedule(force: Bool = false) async {
    guard !DebugLaunch.isIsolated || !persists else { return }
    // Zorunlu yenileme kalıcı olsun: uygulama kapanır, ağ düşer ya da araya başka
    // bir yenileme girerse eski plan (ör. ezan sesi gömülü bildirimler) throttle'a takılmasın.
    if force { invalidateSchedule() }
    forceNext = forceNext || force
    revision += 1
    if let worker { await worker.value; return }
    let task = Task { await self.run() }
    worker = task
    await task.value
    worker = nil
  }

  private func run() async {
    isScheduling = true
    defer { isScheduling = false }
    while true {
      // forceNext yalnız plan kurulunca düşer; yarıda kalan tur (continue) zorunluluğu kaybetmez.
      let version = revision, force = forceNext
      refreshMute()
      let snapshot = preferences
      permission = await delivery.permission()
      guard version == revision else { continue }
      guard snapshot.enabled, permission == .allowed else {
        delivery.removePending()
        forceNext = false
        return
      }
      let pending = await delivery.pending()
      guard version == revision else { continue }
      let signature = planSignature(snapshot)
      let changed = signature != lastSignature
      guard NotificationPlan.shouldRefresh(last: lastScheduled, now: now(), force: force || changed, hasPending: !pending.isEmpty) else { return }
      let days = await loadDays()
      guard version == revision else { continue }
      // Ağ başarısızsa eldeki bildirimleri koru ve throttle damgası yazma.
      guard !days.isEmpty else { return }
      // Tam vaktinde alarm çalan vakitte ayrıca "vakit girdi" bildirimi gelmesin.
      let alarmCovered = AlarmStore.shared.coveredPrayerKeys
      // 1. aşama: vakit bildirimleri içerik indirmeyi beklemeden hemen kurulur; ezan
      // sesi gibi ayar değişiklikleri saniyeler içinde eski bildirimlerin yerini alır.
      let missed = persists ? MissedPrayers.current() : nil
      let prayers = NotificationPlan.build(days: days, preferences: snapshot, now: now(), prayerCalendar: PrayerZone.calendar, alarmCovered: alarmCovered, missed: missed)
        .filter { $0.isPrayer || $0.kind == .missed }
      // Plan önce silinip sonra kurulmaz: iş yarıda kalırsa (gece sessiz bildiriminde süre dolar, uygulama askıya alınır)
      // telefonda bildirim kalmıyordu. Aynı kimlikli bildirimler yerinde güncellenir, yalnız yeni planda olmayanlar silinir;
      // en yakın tarihliler önce kurulur. Silme eklemeden önce: iOS 64'ü aşan en uzak bildirimleri sessizce atar.
      let prayerIDs = Set(prayers.map(delivery.identifier))
      let stale = Set(pending.filter { Self.phaseOneTypes.contains($0.type) && !prayerIDs.contains($0.id) }.map(\.id))
      delivery.remove(Array(stale))
      delivery.remove(Self.overflow(pending: pending.filter { !stale.contains($0.id) }, adding: prayerIDs))
      lastError = nil
      var succeeded = await add(prayers, version: version)
      guard version == revision else { continue }
      // 2. aşama: ayet/hadis, dini gün ve cuma bildirimleri (ağdan içerik gerekir).
      let pools = snapshot.inspiration ? await loadPools() : (verses: [], hadiths: [])
      guard version == revision else { continue }
      let calendar = snapshot.religiousDays || snapshot.fasting ? await loadCalendar() : ReligiousCalendar()
      guard version == revision else { continue }
      // Hicri gün, takvim ekranındakiyle aynı hesaptan (ReligiousCalendar.hijri).
      let fasting = snapshot.fasting ? FastingReminder.fastingDays(from: now(), days: NotificationPlan.daysAhead, hijri: { calendar.hijri($0) },
                                                                    enabled: snapshot.fastingGroups) : []
      let learnDone: Bool? = persists && AppControlStore.shared.isOn("learn") ? LearnProgressStore.shared.completedToday : nil
      let ezkarDone = persists ? EzkarProgressStore.shared.completedSessions(date: localDateString(now())) : []
      let rest = NotificationPlan.build(days: days, preferences: snapshot, now: now(), prayerCalendar: PrayerZone.calendar, verses: pools.verses,
                                        hadiths: pools.hadiths, religiousDays: calendar.religiousDays(now: now()),
                                        alarmCovered: alarmCovered, hatim: persists ? HatimPlanStore.shared.reminder(now: now()) : nil,
                                        nights: persists ? RamadanSchedule.nightsReminder(now: now()) : nil,
                                        // 1. aşamadakilerle birlikte hesaplansın: toplam üst sınırı (maxPending) aşmasın.
                                        missed: missed, journal: persists ? DuaJournalStore.shared.reminders : [], fasting: fasting, ezkarDone: ezkarDone, learnDoneToday: learnDone)
        .filter { !$0.isPrayer && $0.kind != .missed }
      // Planda olmayan her şey (eski içerik bildirimleri, önceki sürümlerden kalanlar) silinir.
      let planned = prayerIDs.union(rest.map(delivery.identifier))
      delivery.remove(await delivery.pending().map(\.id).filter { !planned.contains($0) })
      guard version == revision else { continue }
      succeeded = await add(rest, version: version) && succeeded
      guard version == revision else { continue }
      forceNext = false
      if succeeded {
        lastScheduled = now().timeIntervalSince1970 * 1000
        lastSignature = signature
        if persists {
          LocalStore.set(String(lastScheduled!), for: Self.lastScheduleKey)
          LocalStore.set(signature, for: Self.signatureKey)
        }
      } else {
        lastScheduled = nil
        lastSignature = nil
        if persists {
          LocalStore.set(nil, for: Self.lastScheduleKey)
          LocalStore.set(nil, for: Self.signatureKey)
        }
      }
      return
    }
  }

  /// 1. aşama eklenince iOS'un 64 sınırı aşılacaksa silinecek en uzak eski 2. aşama bildirimleri.
  static func overflow(pending: [PendingNotice], adding: Set<String>, limit: Int = 64) -> [String] {
    let excess = pending.count + adding.subtracting(pending.map(\.id)).count - limit
    guard excess > 0 else { return [] }
    return pending.filter { !phaseOneTypes.contains($0.type) && !adding.contains($0.id) }
      .sorted { ($0.date ?? .distantFuture) > ($1.date ?? .distantFuture) }
      .prefix(excess).map(\.id)
  }

  /// Planı sırayla kurar; ayar değişirse (revision) yarıda bırakır. Hepsi eklendiyse true.
  private func add(_ notices: [PlannedNotification], version: Int) async -> Bool {
    var succeeded = true
    for notice in notices.sorted(by: { $0.date < $1.date }) {
      guard version == revision else { break }
      // İçerik indirilirken vakit geçmiş olabilir.
      guard notice.date > now() else { continue }
      do { try await delivery.add(notice) }
      catch { lastError = String(describing: error); succeeded = false }
    }
    return succeeded
  }

  /// Yönetici bildirim planı ekranı: son başarılı planlama anı ve imzası.
  var debugLastScheduled: Date? { lastScheduled.map { Date(timeIntervalSince1970: $0 / 1000) } }
  var debugSignature: String? { lastSignature }

  /// Planı belirleyen girdiler: ayarlar, ilçe, dil, saat dilimi, alarmlı vakitler ve gün.
  private func planSignature(_ p: NotificationPreferences) -> String {
    [
      p.signature,
      Locations.selectedDistrictId,
      Locations.gpsPoint.map { "\($0.lat),\($0.lon)" } ?? "",
      TimeFormatStore.shared.twelve ? "12h" : "24h",
      Localizer.shared.language.rawValue,
      TimeZone.current.identifier,
      PrayerZone.zone.identifier,
      AlarmStore.shared.coveredPrayerKeys.sorted().joined(separator: ","),
      localDateString(now()),
      persists ? DuaJournalStore.shared.signature : "",
      persists ? EzkarProgressStore.shared.signature : "",
      persists ? LearnProgressStore.shared.signature : "",
      persists ? String(AppControlStore.shared.isOn("learn")) : "",
    ].joined(separator: "|")
  }

  /// Throttle damgasını siler: sonraki reschedule() (yeniden açılışta da) planı mutlaka yeniden kurar.
  private func invalidateSchedule() {
    lastScheduled = nil
    if persists { LocalStore.set(nil, for: Self.lastScheduleKey) }
  }

  func summary() async -> (total: Int, prayer: Int, other: Int) {
    let all = await delivery.pending()
    let prayer = all.filter { $0.type == "prayer_time" || $0.type == "prayer_reminder" }.count
    return (all.count, prayer, all.count - prayer)
  }

  func sendTest() async -> Bool {
    guard await delivery.permission() == .allowed else { return false }
    // Yenileme TAMAMLANDIKTAN sonra test ekle: cancelAll testi silmesin.
    await reschedule(force: true)
    let pools = await loadPools()
    let item = (pools.verses + pools.hadiths).randomElement()
    let kind = item?.contentType ?? "ayet"
    let notice = PlannedNotification(id: "test.\(UUID().uuidString)", date: now().addingTimeInterval(2), kind: .inspiration,
      title: item == nil ? t("notif.testTitle") : t(kind == "hadis" ? "notif.hadithTitle" : "notif.verseTitle"),
      subtitle: item?.subtitle ?? t("notif.testSubtitle"), body: item?.body ?? t("notif.testBody"),
      arabic: item?.arabic ?? "", contentType: kind)
    do { try await delivery.add(notice); return true }
    catch { lastError = String(describing: error); return false }
  }

  private func save() {
    let p = preferences
    LocalStore.set(String(p.enabled), for: "PRAYER_NOTIFICATIONS_ENABLED")
    LocalStore.encode(p.offsets, for: "PRAYER_NOTIFICATION_OFFSETS")
    LocalStore.encode(p.prayerEnabled, for: "PRAYER_NOTIFICATION_EACH")
    LocalStore.encode(p.adhanEnabled, for: "ADHAN_PRAYERS_V2")
    LocalStore.set(String(p.vibrateOnly), for: NotificationPreferences.vibrateOnlyKey)
    LocalStore.set(String(p.inspiration), for: "REMINDER_ENABLED")
    LocalStore.encode(p.inspirationTopics, for: "INSPIRATION_TOPICS")
    LocalStore.set(p.inspirationFrequency.rawValue, for: "INSPIRATION_FREQUENCY")
    LocalStore.set(String(p.religiousDays), for: "RELIGIOUS_DAY_NOTIFICATIONS_ENABLED")
    LocalStore.set(String(p.friday), for: "CUMA_REMINDER_ENABLED")
    LocalStore.set(String(p.missed), for: "MISSED_PRAYER_REMINDER_ENABLED")
    LocalStore.set(String(p.ezkarMorning), for: "EZKAR_MORNING_REMINDER_ENABLED")
    LocalStore.set(String(p.ezkarEvening), for: "EZKAR_EVENING_REMINDER_ENABLED")
    LocalStore.set(String(p.fasting), for: "NAFILE_FAST_REMINDER_ENABLED")
    LocalStore.encode(p.fastingGroups.map(\.rawValue).sorted(), for: "NAFILE_FAST_GROUPS")
    LocalStore.set(String(p.fastingSuhoor), for: "NAFILE_FAST_SUHOOR_ENABLED")
    LocalStore.encode(p.learn, for: LearnReminder.key)
    LocalStore.set(p.muteUntil.map { String($0.timeIntervalSince1970 * 1000) }, for: "NOTIFICATION_MUTE_UNTIL")
  }

  #if DEBUG
  func preview(_ section: String) {
    if section == "history" && DebugLaunch.isIsolated {
      let prayer = prayerLabel("ogle")
      NoticeHistory.shared.merge([
        NoticeEntry(id: "sample.1", type: "spiritual_reminder", title: t("notif.testTitle"), subtitle: t("notif.testSubtitle"),
                    body: t("notif.testBody"), date: Date().addingTimeInterval(-60)),
        NoticeEntry(id: "sample.2", type: "prayer_time", title: t("notif.prayerTitle", ["prayer": prayer]), subtitle: t("notif.prayerSubtitle"),
                    body: t("notif.prayerBody", ["prayer": prayer]), date: Date().addingTimeInterval(-86400))
      ])
      return
    }
    preferences.enabled = true
    if section == "mute" { preferences.muteUntil = Date().addingTimeInterval(3600) }
  }
  #endif
}

enum NotificationContentPool {
  /// RN: en fazla 5 × 5 ayet denemesi, hadislerde 2 × hedef; benzersiz havuz.
  static func load(topics: [String] = []) async -> (verses: [NotificationInspiration], hadiths: [NotificationInspiration]) {
    guard !DebugLaunch.isIsolated else { return ([], []) }
    // Konu seçiliyse yalnız o konuların ayetleri; hadis karışmaz.
    if !topics.isEmpty { return (await topicVerses(topics), []) }
    var verses: [NotificationInspiration] = [], hadiths: [NotificationInspiration] = []
    var seen = Set<String>()
    for _ in 0..<5 where verses.count < 12 {
      let batch = (0..<5).map { _ in Task { await QuranService.randomVerse() } }
      for task in batch {
        guard let r = await task.value else { continue }
        let id = "\(r.surah.id):\(r.verse.verse_number)", text = r.verse.translation.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard verses.count < 12, (text as NSString).length >= 60, seen.insert(id).inserted else { continue }
        verses.append(.init(id: id, contentType: "ayet", subtitle: t("notif.verseRef", ["surah": surahName(r.surah), "verse": r.verse.verse_number]), body: text, arabic: r.verse.verse_simplified))
      }
    }
    for _ in 0..<24 where hadiths.count < 12 {
      guard let h = await HadithService.random(), !h.text.isEmpty, seen.insert(h.text).inserted else { continue }
      hadiths.append(.init(id: h.text, contentType: "hadis", subtitle: h.bookName, body: h.text))
    }
    return (verses.shuffled(), hadiths.shuffled())
  }

  /// Seçili konulardan en çok 12 ayet (sure ve ayet numarasıyla mevcut servisten).
  static func topicVerses(_ topics: [String]) async -> [NotificationInspiration] {
    var out: [NotificationInspiration] = []
    for ref in TopicPicker.shuffled(TopicCatalog.refs(for: topics), seed: localDateString()).prefix(16) where out.count < 12 {
      guard let v = await TopicVerses.load(ref), !v.text.isEmpty else { continue }
      out.append(.init(id: ref.id, contentType: "ayet", subtitle: v.source, body: v.text, arabic: v.arabic))
    }
    return out
  }
}
