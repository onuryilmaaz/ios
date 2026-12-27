import Foundation
import UserNotifications

struct PlannedNotification: Equatable, Sendable {
  enum Kind: String, Sendable { case prayerTime = "prayer_time", prayerReminder = "prayer_reminder", inspiration = "spiritual_reminder", religiousDay = "religious_day", friday = "cuma_reminder", comeback = "app_reminder", hatim = "hatim_reminder", ramadanNight = "ramadan_night", missed = "missed_prayer", journal = "dua_reminder", ezkar = "ezkar_reminder", fasting = "fasting_reminder", learn = "learn_reminder" }
  var id: String
  var date: Date
  var kind: Kind
  var prayerKey: String = ""
  var offset: Int = 0
  var adhan = false
  /// "Yalnız titreşim": vakit bildirimi sessiz dosyayla gelir.
  var vibrate = false
  var dayID = ""
  var when = ""
  var title = ""
  var subtitle = ""
  var body = ""
  var arabic = ""
  var contentType = "ayet"

  var isPrayer: Bool { kind == .prayerTime || kind == .prayerReminder }
}

/// Son on gece hatırlatması: her gece yatsı vaktinde, Kadir Gecesi'nde özel metin.
struct RamadanNightsReminder: Equatable, Sendable {
  var nights: [Date]
  var kadir: Date
}

/// Kılınmamış vakit hatırlatması: hangi vakitler (bildirim anahtarı: imsak, ogle, ikindi, aksam, yatsi) ve bugün
/// işaretlenmiş olanlar ("yyyy-MM-dd.fajr" gibi). Namaz işaretlenince bildirim `MissedPrayers.id` ile silinir.
struct MissedReminder: Equatable, Sendable {
  var prayers: [String]
  var done: Set<String>
}

/// Dua defteri hatırlatması: seçili günlerde (JS gün numarası, 0 Pazar) seçili saatte.
struct JournalReminder: Equatable, Sendable {
  var id: String
  var title: String
  var hour: Int
  var minute: Int
  var days: Set<Int>
}

/// Hatim planı hatırlatması (plan sürüyorsa).
struct HatimReminder: Equatable, Sendable {
  var hour: Int
  var minute: Int
  var dailyPages: Int
  /// Bitiş günü "yyyy-MM-dd": sonrasına kurulmaz.
  var targetDate: String
}

struct NotificationInspiration: Equatable, Sendable {
  var id: String
  var contentType: String
  var subtitle: String
  var body: String
  var arabic = ""
}

/// Saf planlayıcı: saat, takvim ve içerik havuzları dışarıdan verilir.
/// RN: services/notification.service.ts. Tarihler mutlak, saatler yereldir.
enum NotificationPlan {
  static let budget = 62
  /// iOS en fazla 64 bekleyen bildirim tutar; fazlasında EN UZAK tarihlileri (son günlerin vakitleri) sessizce atar.
  /// Plan bu sayıyı hiçbir ayar birleşiminde aşmaz (test ve sistem bildirimleri için pay kalır).
  static let maxPending = 60
  static let hatimDays = 3
  /// Kur'an Öğren hatırlatması bu kadar gün ileriye kurulur (uygulama açılmasa da).
  static let learnDays = 3
  static let prayerLimit = 44
  /// Uygulama açılmasa da bu kadar gün kurulur; prayerLimit (64 bekleyen bildirim sınırı) yakın günlerden başlayarak keser.
  static let daysAhead = 7
  static let throttle: TimeInterval = 48 * 3600

  /// Vaktin bildirim anları. Ezanı açık vakit, vakit bildirimi kapalı ya da yalnız "dakika önce" seçili olsa da
  /// vakit girince ezanlı bildirim alır (ezan bu bildirimle çalar).
  static func prayerOffsets(_ key: String, _ p: NotificationPreferences) -> [Int] {
    var offsets = p.prayerEnabled[key] == true ? p.offsets : []
    if key != "gunes", p.adhanEnabled[key] == true, !offsets.contains(0) { offsets.insert(0, at: 0) }
    return offsets
  }

  static func shouldRefresh(last: Double?, now: Date, force: Bool, hasPending: Bool) -> Bool {
    guard !force, hasPending, let last, last.isFinite else { return true }
    let elapsed = now.timeIntervalSince1970 * 1000 - last
    return elapsed < 0 || elapsed >= throttle * 1000
  }

  static func build(
    days: [PrayerDay], preferences p: NotificationPreferences, now: Date,
    calendar: Calendar = PrayerZone.deviceCalendar, prayerCalendar prayerCalendarOverride: Calendar? = nil,
    verses: [NotificationInspiration] = [], hadiths: [NotificationInspiration] = [],
    religiousDays: [ReligiousDay] = [], alarmCovered: Set<String> = [], hatim: HatimReminder? = nil, nights: RamadanNightsReminder? = nil,
    missed: MissedReminder? = nil, journal: [JournalReminder] = [], fasting: [FastingDay] = [], ezkarDone: Set<EzkarSession> = [], learnDoneToday: Bool? = nil
  ) -> [PlannedNotification] {
    guard p.enabled else { return [] }
    // Vakit saatleri seçilen yerin saat dilimindedir (uygulama `PrayerZone.calendar` verir); kullanıcının kendi
    // saatleri (hatırlatmalar, ilham, dua defteri) cihaz takvimiyle kurulur. Bildirim anı yine mutlak Date'tir.
    let prayerCalendar = prayerCalendarOverride ?? calendar
    // Sessiz aralık sonrasını ŞİMDİ kur: uygulama kapalıyken de süre bitince
    // teslimat devam eder. Sessiz aralıktaki bildirimler atlanır.
    let cutoff = max(now, p.muteUntil ?? now)
    var plan: [PlannedNotification] = []
    for day in days.prefix(daysAhead) {
      guard let base = parseDay(day.date, calendar: prayerCalendar) else { continue }
      for key in NotificationPreferences.prayers {
        guard let raw = day.times[key], let exact = clock(raw, on: base, calendar: prayerCalendar) else { continue }
        for offset in prayerOffsets(key, p) where plan.count < prayerLimit {
          guard offset >= 0 else { continue }
          if offset == 0 && alarmCovered.contains(key) { continue }
          let date = exact.addingTimeInterval(-Double(offset) * 60)
          guard date > cutoff else { continue }
          plan.append(.init(id: "prayer.\(Int(exact.timeIntervalSince1970)).\(key).\(offset)", date: date,
                            kind: offset == 0 ? .prayerTime : .prayerReminder, prayerKey: key, offset: offset,
                            adhan: offset == 0 && key != "gunes" && p.adhanEnabled[key] == true && !p.vibrateOnly, vibrate: p.vibrateOnly))
        }
      }
    }

    // Kılınmamış vakit: vakit çıkmadan 30 dk önce (yatsıda en geç 23.00), bugün ve yarın, günde en fazla iki vakit.
    if p.missed, let missed {
      for day in days.prefix(2) {
        guard let base = parseDay(day.date, calendar: prayerCalendar) else { continue }
        let ymd = MissedPrayers.ymd(base, calendar: prayerCalendar)
        for key in missed.prayers.prefix(2) {
          guard let backend = MissedPrayers.backendID[key], !missed.done.contains("\(ymd).\(backend)"),
            let date = MissedPrayers.reminderDate(key, day: day, base: base, calendar: prayerCalendar), date > cutoff
          else { continue }
          plan.append(.init(id: MissedPrayers.id(ymd: ymd, prayer: backend), date: date, kind: .missed, prayerKey: key,
                            title: t("notif.missedTitle", ["prayer": prayerLabel(key == "imsak" ? "sabah" : key)]),
                            body: t("notif.missedBody", ["prayer": prayerLabel(key == "imsak" ? "sabah" : key)])))
        }
      }
    }

    // Uygulama günlerce açılmasa da hedef hatırlatılsın; sayfa sayısı her planlamada güncellenir.
    if let hatim {
      let start = calendar.startOfDay(for: now)
      let last = HatimPlan.parse(hatim.targetDate, calendar: calendar)
      for delta in 0..<hatimDays {
        guard let day = calendar.date(byAdding: .day, value: delta, to: start), last.map({ day <= $0 }) ?? false,
          let date = calendar.date(bySettingHour: hatim.hour, minute: hatim.minute, second: 0, of: day), date > cutoff
        else { continue }
        plan.append(.init(id: "hatim.\(Int(date.timeIntervalSince1970))", date: date, kind: .hatim,
                          title: t("notif.hatimTitle"), body: t("notif.hatimBody", ["pages": hatim.dailyPages])))
      }
    }

    // Dua defteri: önümüzdeki günlerde seçili günler. Sınır aşılırsa (capped) en uzak tarihliler düşer.
    let journalStart = calendar.startOfDay(for: now)
    for reminder in journal {
      for delta in 0..<daysAhead {
        guard let day = calendar.date(byAdding: .day, value: delta, to: journalStart),
          reminder.days.contains(calendar.component(.weekday, from: day) - 1),
          let date = calendar.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: day), date > cutoff
        else { continue }
        plan.append(.init(id: "dua.\(reminder.id).\(Int(date.timeIntervalSince1970))", date: date, kind: .journal,
                          title: t("duaJournal.notifTitle"), body: reminder.title))
      }
    }

    if let nights {
      for day in days {
        guard let base = parseDay(day.date, calendar: prayerCalendar), nights.nights.contains(prayerCalendar.startOfDay(for: base)),
          let raw = day.times["yatsi"], let date = clock(raw, on: base, calendar: prayerCalendar), date > cutoff else { continue }
        let kadir = prayerCalendar.startOfDay(for: base) == nights.kadir
        plan.append(.init(id: "ramadan_night.\(Int(date.timeIntervalSince1970))", date: date, kind: .ramadanNight,
                          title: t(kadir ? "notif.kadirTitle" : "notif.nightTitle"), body: t(kadir ? "notif.kadirBody" : "notif.nightBody")))
      }
    }

    // Sabah zikirleri: güneşten 20 dk, akşam zikirleri: ikindiden 30 dk sonra. O gün tamamlanan oturum kurulmaz.
    if p.ezkarMorning || p.ezkarEvening {
      let today = prayerCalendar.startOfDay(for: now)
      let sessions: [(EzkarSession, Bool, String, Double)] = [(.morning, p.ezkarMorning, "gunes", 20), (.evening, p.ezkarEvening, "ikindi", 30)]
      for day in days.prefix(daysAhead) {
        guard let base = parseDay(day.date, calendar: prayerCalendar) else { continue }
        for (session, enabled, key, minutes) in sessions where enabled && plan.count < budget - 4 {
          if prayerCalendar.startOfDay(for: base) == today, ezkarDone.contains(session) { continue }
          guard let raw = day.times[key], let exact = clock(raw, on: base, calendar: prayerCalendar) else { continue }
          let date = exact.addingTimeInterval(minutes * 60)
          guard date > cutoff else { continue }
          let prefix = session == .morning ? "ezkar.notifMorning" : "ezkar.notifEvening"
          plan.append(.init(id: "ezkar.\(session.rawValue).\(Int(date.timeIntervalSince1970))", date: date, kind: .ezkar, when: session.rawValue,
                            title: t(prefix + "Title"), body: t(prefix + "Body")))
        }
      }
    }

    // Kur'an Öğren: ayarlı saatte. `learnDoneToday == nil` modül kapalı demektir. Bugünkü hedef tamamlandıysa bugünün bildirimi kurulmaz.
    if p.learn.enabled, let learnDoneToday {
      let start = calendar.startOfDay(for: now)
      for delta in 0..<learnDays where plan.count < budget - 4 {
        if delta == 0, learnDoneToday { continue }
        guard let day = calendar.date(byAdding: .day, value: delta, to: start),
          let date = calendar.date(bySettingHour: p.learn.hour, minute: p.learn.minute, second: 0, of: day), date > cutoff
        else { continue }
        plan.append(.init(id: "learn.\(Int(date.timeIntervalSince1970))", date: date, kind: .learn,
                          title: t("learn.notifTitle"), body: t("learn.notifBody")))
      }
    }

    // Nafile oruç: oruç gününden önceki akşam 21.00; "sahur" açıksa oruç günü imsaktan 45 dk önce ikinci bildirim.
    if p.fasting {
      // Oruç günleri cihaz takviminde başlar; vakitler yerin takviminde. Gün anahtarı ortak: yıl-ay-gün.
      let times = Dictionary(days.compactMap { day in parseDay(day.date, calendar: prayerCalendar).map { (MissedPrayers.ymd($0, calendar: prayerCalendar), day.times) } },
                             uniquingKeysWith: { first, _ in first })
      for fast in fasting where plan.count < budget - 4 {
        let ymd = MissedPrayers.ymd(fast.date, calendar: calendar)
        if let before = calendar.date(byAdding: .day, value: -1, to: fast.date),
          let date = calendar.date(bySettingHour: FastingReminder.eveHour, minute: 0, second: 0, of: before), date > cutoff
        {
          plan.append(.init(id: "fasting.\(ymd).eve", date: date, kind: .fasting, dayID: fast.kind.rawValue, when: "eve",
                            title: t("nafile.notifTitle"), body: t(fast.kind.notificationKey)))
        }
        if p.fastingSuhoor, let raw = times[ymd]?.imsak,
          let placeDay = parseDay(ymd, calendar: prayerCalendar), let imsak = clock(raw, on: placeDay, calendar: prayerCalendar)
        {
          let date = imsak.addingTimeInterval(-FastingReminder.suhoorLead)
          if date > cutoff {
            plan.append(.init(id: "fasting.\(ymd).suhoor", date: date, kind: .fasting, dayID: fast.kind.rawValue, when: "suhoor",
                              title: t("nafile.notifTitle"), body: t("nafile.notifSuhoor")))
          }
        }
      }
    }

    if p.inspiration {
      let available = max(0, budget - plan.count - 8)
      let slots = Array(inspirationSlots(now: now, calendar: calendar, frequency: p.inspirationFrequency).filter { $0 > cutoff }.prefix(available))
      // Konu seçiliyse yalnız o konuların ayetleri (kısa ayetler de), hadis karışmaz.
      let topical = !p.inspirationTopics.isEmpty
      let poolV = unique(verses.filter { topical ? !$0.body.isEmpty : ($0.body as NSString).length >= 60 })
      let poolH = topical ? [] : unique(hadiths.filter { !$0.body.isEmpty })
      var vi = 0, hi = 0
      for (index, date) in slots.enumerated() {
        let useVerse = (index % 2 == 0 && !poolV.isEmpty) || poolH.isEmpty
        let pool = useVerse ? poolV : poolH
        guard !pool.isEmpty else { continue }
        let item = pool[(useVerse ? vi : hi) % pool.count]
        if useVerse { vi += 1 } else { hi += 1 }
        plan.append(.init(id: "inspiration.\(Int(date.timeIntervalSince1970))", date: date, kind: .inspiration,
                          title: t(useVerse ? "notif.verseTitle" : "notif.hadithTitle"), subtitle: item.subtitle,
                          body: item.body, arabic: item.arabic, contentType: useVerse ? "ayet" : "hadis"))
      }
    }

    let religiousLimit = max(0, budget - plan.count - 2)
    if p.religiousDays {
      var count = 0
      for day in religiousDays.filter({ $0.date >= calendar.startOfDay(for: now) }).sorted(by: { $0.date < $1.date }).prefix(3) {
        for (delta, hour, when) in [(-1, 20, "before"), (0, 8, "morning")] where count < religiousLimit {
          guard let shifted = calendar.date(byAdding: .day, value: delta, to: day.date),
            let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: shifted), date > cutoff
          else { continue }
          let vars = ["name": day.name, "date": day.hijriDate]
          let prefix = when == "before" ? "notif.dayBefore" : "notif.dayOf"
          plan.append(.init(id: "religious.\(day.id).\(when)", date: date, kind: .religiousDay, dayID: day.id, when: when,
                            title: t(prefix + "Title", vars), subtitle: t("notif.blessedDay"), body: t(prefix + "Body", vars)))
          count += 1
        }
      }
    }

    if p.friday {
      let start = calendar.startOfDay(for: now)
      let delta = (6 - calendar.component(.weekday, from: start) + 7) % 7
      if let friday = calendar.date(byAdding: .day, value: delta, to: start) {
        for (shift, hour, when, prefix) in [(-1, 20, "thursday_evening", "notif.cumaEve"), (0, 9, "friday_morning", "notif.cuma")] where plan.count < budget {
          guard let day = calendar.date(byAdding: .day, value: shift, to: friday),
            let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), date > cutoff
          else { continue }
          plan.append(.init(id: "friday.\(Int(date.timeIntervalSince1970))", date: date, kind: .friday, when: when,
                            title: t(prefix + "Title"), subtitle: t(prefix + "Subtitle"), body: t(prefix + "Body")))
        }
      }
    }
    // Uygulama 3 gün açılmazsa (arka plan yenilemesi de çalışmadıysa) bildirimler tükenmeden "aç" hatırlatması.
    // Her planlamada ileri kayar; bütçe 62 olduğundan 64 bekleyen bildirim sınırı aşılmaz.
    if p.inspiration || p.prayerEnabled.values.contains(true), let date = comebackDate(after: cutoff, calendar: calendar) {
      plan.append(.init(id: "comeback", date: date, kind: .comeback,
                        title: t("notif.comebackTitle"), body: t("notif.comebackBody")))
    }
    return capped(plan)
  }

  /// Üst sınır: vakit, kılınmamış vakit ve "uygulamayı aç" hatırlatması korunur; diğerlerinden en uzak tarihliler düşer.
  static func capped(_ plan: [PlannedNotification]) -> [PlannedNotification] {
    guard plan.count > maxPending else { return plan }
    let keep: (PlannedNotification) -> Bool = { $0.isPrayer || $0.kind == .missed || $0.kind == .comeback }
    let essential = plan.filter(keep)
    let rest = plan.filter { !keep($0) }.sorted { $0.date < $1.date }.prefix(max(0, maxPending - essential.count))
    return essential + rest
  }

  static let comebackAfter: TimeInterval = 3 * 24 * 3600

  /// 3 gün sonrası; gece rahatsız etmesin diye 10:00–20:00 aralığına çekilir.
  static func comebackDate(after start: Date, calendar: Calendar = PrayerZone.deviceCalendar) -> Date? {
    let target = start.addingTimeInterval(comebackAfter)
    let hour = calendar.component(.hour, from: target)
    if hour < 10 { return calendar.date(bySettingHour: 10, minute: 0, second: 0, of: target) }
    if hour >= 20 { return calendar.date(bySettingHour: 20, minute: 0, second: 0, of: target) }
    return target
  }

  static func inspirationSlots(now: Date, calendar: Calendar = PrayerZone.deviceCalendar, frequency: InspirationFrequency = .every2h) -> [Date] {
    switch frequency {
    case .twiceDaily, .daily:
      // Sabit saatler: günde 1 ise 10:00, günde 2 ise 10:00 ve 20:00; önümüzdeki 7 gün.
      let hours = frequency == .daily ? [10] : [10, 20]
      let start = calendar.startOfDay(for: now)
      return (0..<7).flatMap { delta -> [Date] in
        guard let day = calendar.date(byAdding: .day, value: delta, to: start) else { return [] }
        return hours.compactMap { calendar.date(bySettingHour: $0, minute: 0, second: 0, of: day) }
      }.filter { $0 > now }
    case .every2h, .every4h: break
    }
    let step = frequency == .every4h ? 4 : 2
    return stride(from: step, through: 72, by: step).compactMap { hour in
      let future = now.addingTimeInterval(Double(hour) * 3600)
      guard let date = calendar.dateInterval(of: .hour, for: future)?.start else { return nil }
      let h = calendar.component(.hour, from: date)
      return h >= 7 && h < 23 ? date : nil
    }.prefix(24).map { $0 }
  }

  static func parseDay(_ raw: String, calendar: Calendar) -> Date? {
    if raw.count == 10 {
      let pieces = raw.split(separator: "-").compactMap { Int($0) }
      guard pieces.count == 3 else { return nil }
      return calendar.date(from: DateComponents(year: pieces[0], month: pieces[1], day: pieces[2]))
    }
    guard let date = ISO8601DateFormatter.withFractionalSeconds.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) else { return nil }
    // API günü UTC gece yarısı verir: takvim tarihi UTC'deki tarihtir (yerin saat dilimi UTC'nin batısındaysa bir gün geri kaymasın).
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let c = utc.dateComponents([.year, .month, .day], from: date)
    guard raw.hasSuffix("Z") || raw.hasSuffix("z"), let day = calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) else {
      return calendar.startOfDay(for: date)
    }
    return calendar.startOfDay(for: day)
  }

  static func clock(_ raw: String, on day: Date, calendar: Calendar) -> Date? {
    let parts = raw.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
    return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
  }

  private static func unique(_ items: [NotificationInspiration]) -> [NotificationInspiration] {
    var seen = Set<String>()
    return items.filter { seen.insert($0.id).inserted }
  }
}

/// Kılınmamış vakit hatırlatmasının kuralları.
enum MissedPrayers {
  /// Bildirim anahtarı → sunucu vakit kimliği.
  nonisolated static let backendID = ["imsak": "fajr", "ogle": "dhuhr", "ikindi": "asr", "aksam": "maghrib", "yatsi": "isha"]
  /// Vaktin bittiği vakit (yatsı ayrı: gece yarısından önce).
  nonisolated static let endKey = ["imsak": "gunes", "ogle": "ikindi", "ikindi": "aksam", "aksam": "yatsi"]
  nonisolated static let lead: TimeInterval = 30 * 60

  nonisolated static func id(ymd: String, prayer: String) -> String { "missed.\(ymd).\(prayer)" }

  /// Sistemde bekleyen bildirimin kimliği (kurulumdaki `salah.native.` öneki ile).
  nonisolated static func requestID(ymd: String, prayer: String) -> String { "salah.native.\(id(ymd: ymd, prayer: prayer))" }

  nonisolated static func ymd(_ date: Date, calendar: Calendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  /// Vakit bitmeden 30 dk önce; yatsıda vaktin girişinden 90 dk sonra, en geç 23.00. Vakit girişinden önceye düşmez.
  static func reminderDate(_ key: String, day: PrayerDay, base: Date, calendar: Calendar) -> Date? {
    guard let raw = day.times[key], let start = NotificationPlan.clock(raw, on: base, calendar: calendar) else { return nil }
    let date: Date
    if key == "yatsi" {
      guard let late = calendar.date(bySettingHour: 23, minute: 0, second: 0, of: base) else { return nil }
      date = min(start.addingTimeInterval(90 * 60), late)
    } else {
      guard let endRaw = endKey[key].flatMap({ day.times[$0] }), let end = NotificationPlan.clock(endRaw, on: base, calendar: calendar) else { return nil }
      date = end.addingTimeInterval(-lead)
    }
    return date > start.addingTimeInterval(15 * 60) ? date : nil
  }

  /// Son 30 günde en az kılınan iki vakit; veri yoksa sabah ve yatsı. Yalnız girişli kullanıcıda (takip girişle).
  @MainActor
  static func choose(_ byPrayerTime: [String: Int]?) -> [String] {
    let order = ["imsak", "yatsi", "ikindi", "ogle", "aksam"]
    guard let byPrayerTime, !byPrayerTime.isEmpty else { return ["imsak", "yatsi"] }
    return order.sorted { (byPrayerTime[backendID[$0] ?? ""] ?? 0) < (byPrayerTime[backendID[$1] ?? ""] ?? 0) }.prefix(2).map { $0 }
  }

  @MainActor
  static func current(now: Date = Date()) -> MissedReminder? {
    guard AuthStore.shared.isAuthenticated, !OzelGunStore.shared.isActive else { return nil }
    // Gece yarısı–imsak arası işaretler dünündür; bugünün vakitlerine sayılmasın.
    GamificationStore.shared.ensureFreshToday()
    let today = islamicDateString(now)
    let done = Set((GamificationStore.shared.stats?.today_prayers ?? []).map { "\(today).\($0)" })
    return .init(prayers: choose(InsightsStore.shared.recap(.month)?.byPrayerTime), done: done)
  }

  /// Namaz işaretlenince bugünkü hatırlatma silinir (uygulama, widget ve Siri).
  nonisolated static func cancel(_ backendPrayer: String, now: Date = Date()) {
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [requestID(ymd: islamicDateString(now), prayer: backendPrayer)])
  }
}
