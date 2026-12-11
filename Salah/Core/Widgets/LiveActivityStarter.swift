import ActivityKit
import Foundation

/// Push ile başlatılacak bir vakit girişi (sunucuya giden satır).
struct LiveStartEntry: Equatable {
  var at: Date
  var prayerName: String
  var nextPrayer: String
  var end: Date
  var mode: String
  var start: Date?
  var title: String
  var body: String
  /// `end`'den sonra başlayan pencere: kart push gelmese de kendi geçer.
  var follow: PrayerWindow?

  var contentState: SitePongActivityAttributes.ContentState {
    PrayerLiveActivity.state(
      PrayerWindow(mode: mode == "upcoming" ? .upcoming : .current, prayerName: prayerName, start: start, end: end, nextPrayer: nextPrayer),
      follow: follow)
  }
}

/// Önümüzdeki günlerin vakit girişlerinden push-to-start çizelgesi. Saf fonksiyon (test edilebilir).
enum LiveActivityStarts {
  static let maxEntries = 48

  /// - days: tarih sırasıyla gün başlangıcı + vakitler (önbellek).
  /// - ramadan: o günde Ramazan kipi açık mı (açıksa yalnız sahur/iftar girişleri, Dinamik Ada geri sayımıyla aynı).
  /// - coveredUntil: açık kartın güncelleme takviminin son anı; bundan önceki girişler zaten kartı güncelliyor.
  /// - alert: (girilen vakit, sıradaki ad, pencere sonu) -> uyarı metni.
  static func build(
    days: [(day: Date, times: PrayerTimes)], now: Date, horizonDays: Int = 7, coveredUntil: Date? = nil,
    ramadan: (Date) -> Bool = { _ in false },
    alert: (String, String, Date) -> (title: String, body: String)
  ) -> [LiveStartEntry] {
    let cal = PrayerZone.calendar
    let sorted = days.sorted { $0.day < $1.day }
    let limit = now.addingTimeInterval(Double(horizonDays) * 86400)
    var out: [LiveStartEntry] = []

    func add(_ at: Date, _ name: String, next: String, end: Date, entered: String, upcoming: String, mode: String = "current", follow: PrayerWindow? = nil) {
      guard at > now.addingTimeInterval(5), at <= limit else { return }
      if let covered = coveredUntil, at <= covered.addingTimeInterval(5) { return }
      let a = alert(entered, upcoming, end)
      out.append(.init(at: at, prayerName: name, nextPrayer: next, end: end, mode: mode, start: mode == "current" ? at : nil, title: a.title, body: a.body, follow: follow))
    }

    for (i, d) in sorted.enumerated() {
      let t = d.times
      let following = i + 1 < sorted.count && cal.date(byAdding: .day, value: 1, to: d.day).map({ cal.isDate($0, inSameDayAs: sorted[i + 1].day) }) == true
        ? sorted[i + 1] : nil
      let imsak = timeOn(t.imsak, d.day), gunes = timeOn(t.gunes, d.day), ogle = timeOn(t.ogle, d.day)
      let ikindi = timeOn(t.ikindi, d.day), aksam = timeOn(t.aksam, d.day), yatsi = timeOn(t.yatsi, d.day)
      let nextImsak = timeOn((following?.times ?? t).imsak, d.day, dayOffset: 1)
      let nextGunes = timeOn((following?.times ?? t).gunes, d.day, dayOffset: 1)
      func current(_ name: String, _ start: Date, _ end: Date, _ next: String) -> PrayerWindow {
        PrayerWindow(mode: .current, prayerName: name, start: start, end: end, nextPrayer: next)
      }

      if ramadan(d.day) {
        if let following, ramadan(following.day) {
          let nextAksam = timeOn(following.times.aksam, d.day, dayOffset: 1)
          add(imsak, "İftar", next: "Sahur", end: aksam, entered: "Sahur", upcoming: "İftar", mode: "upcoming",
              follow: PrayerWindow(mode: .upcoming, prayerName: "Sahur", start: nil, end: nextImsak, nextPrayer: "İftar"))
          add(aksam, "Sahur", next: "İftar", end: nextImsak, entered: "İftar", upcoming: "Sahur", mode: "upcoming",
              follow: PrayerWindow(mode: .upcoming, prayerName: "İftar", start: nil, end: nextAksam, nextPrayer: "Sahur"))
        } else {
          add(imsak, "İftar", next: "Sahur", end: aksam, entered: "Sahur", upcoming: "İftar", mode: "upcoming",
              follow: current("Akşam", aksam, yatsi, "Yatsı"))
          add(aksam, "Akşam", next: "Yatsı", end: yatsi, entered: "Akşam", upcoming: "Yatsı",
              follow: current("Yatsı", yatsi, nextImsak, "Sabah"))
        }
      } else {
        add(imsak, "Sabah", next: "Güneş", end: gunes, entered: "Sabah", upcoming: "Güneş",
            follow: PrayerWindow(mode: .upcoming, prayerName: "Öğle", start: nil, end: ogle, nextPrayer: "İkindi"))
        add(ogle, "Öğle", next: "İkindi", end: ikindi, entered: "Öğle", upcoming: "İkindi",
            follow: current("İkindi", ikindi, aksam, "Akşam"))
        add(ikindi, "İkindi", next: "Akşam", end: aksam, entered: "İkindi", upcoming: "Akşam",
            follow: current("Akşam", aksam, yatsi, "Yatsı"))
        add(aksam, "Akşam", next: "Yatsı", end: yatsi, entered: "Akşam", upcoming: "Yatsı",
            follow: current("Yatsı", yatsi, nextImsak, "Sabah"))
        add(yatsi, "Yatsı", next: "Sabah", end: nextImsak, entered: "Yatsı", upcoming: "Sabah",
            follow: current("Sabah", nextImsak, nextGunes, "Güneş"))
      }
    }
    return Array(out.sorted { $0.at < $1.at }.prefix(maxEntries))
  }
}

/// iOS 17.2+ push-to-start: uygulama hiç açılmasa da sunucu her vakit girişinde kartı başlatır.
/// Başlatma token'ı ve vakit girişleri `/live-activity/start-schedule` ile gönderilir.
@MainActor
final class LiveActivityStarter {
  static let shared = LiveActivityStarter()

  private static let tokenKey = "@salah_live_start_token"

  /// iOS 17.2+ ve başlatma token'ı alınmışsa her vakit girişi "start" push'uyla gelir.
  static var handlesEntryAlerts: Bool {
    guard #available(iOS 17.2, *), !DebugLaunch.isIsolated else { return false }
    return UserDefaults.standard.string(forKey: tokenKey) != nil
  }
  private static let stampKey = "@salah_live_start_stamp"
  private static let sentAtKey = "@salah_live_start_sent_at"
  private static let minInterval: TimeInterval = 12 * 3600

  private var listening = false
  private var sending = false

  /// Açılışta bir kez: başlatma token'ını ve yeni açılan kartları dinler.
  func listen() {
    guard !listening, !DebugLaunch.isIsolated else { return }
    listening = true
    guard #available(iOS 17.2, *) else { return }
    Task {
      for await data in Activity<SitePongActivityAttributes>.pushToStartTokenUpdates {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: Self.tokenKey)
        await self.send()
      }
    }
    Task {
      await PrayerLiveActivity.adoptPushStarted()
      for await activity in Activity<SitePongActivityAttributes>.activityUpdates {
        await PrayerLiveActivity.adoptPushStarted()
        // Kart kapanınca açık kart yok demektir: çizelge yeniden tam gönderilir.
        Task {
          for await state in activity.activityStateUpdates where state == .ended || state == .dismissed {
            await self.send()
            break
          }
        }
      }
    }
  }

  /// Çizelgeyi sunucuya yollar; token, dil ve kart kapsamı değişmediyse ve son gönderim 12 saatten yeniyse atlar.
  func send(force: Bool = false) async {
    guard #available(iOS 17.2, *), !DebugLaunch.isIsolated, ActivityAuthorizationInfo().areActivitiesEnabled, !sending else { return }
    let ud = UserDefaults.standard
    var token = ud.string(forKey: Self.tokenKey)
    if token == nil, let data = Activity<SitePongActivityAttributes>.pushToStartToken {
      token = data.map { String(format: "%02x", $0) }.joined()
      ud.set(token, forKey: Self.tokenKey)
    }
    guard let token else { return }
    sending = true
    defer { sending = false }

    let now = Date()
    // Açık kartın kapsadığı girişler artık çıkarılmaz: kart kullanıcı tarafından kaldırılabilir ya da
    // iOS 8 saatte kapatır; o zaman güncelleme push'u boşa gider. Uyarı yalnız "start" push'unda.
    let covered: Date? = nil
    let districtId = Locations.selectedDistrictId
    let ramadanOn = RamadanMode.shared.isOn(now: now)
    let days = PrayerTimesService.cachedDays(districtId: districtId).compactMap { d in d.localDay.map { (day: $0, times: d.times) } }
    let starts = LiveActivityStarts.build(days: days, now: now, coveredUntil: covered, ramadan: { day in
      ramadanOn && RamadanMode.shared.isOn(now: day.addingTimeInterval(12 * 3600))
    }, alert: { PrayerLiveActivity.alertText(entered: $0, upcoming: $1, end: $2) })

    let stamp = "\(token)|\(Localizer.shared.language.rawValue)|\(districtId)|\(PrayerZone.zone.identifier)|\(ramadanOn)|\(Int(covered?.timeIntervalSince1970 ?? 0))|\(starts.count)"
    let last = ud.double(forKey: Self.sentAtKey)
    if !force, ud.string(forKey: Self.stampKey) == stamp, now.timeIntervalSince1970 - last < Self.minInterval { return }

    struct Response: Decodable { let pushEnabled: Bool? }
    let items = starts.map { e -> JSONValue in
      .object([
        "atMs": .number(e.at.timeIntervalSince1970 * 1000),
        "state": e.contentState.json,
        "alert": .object(["title": .string(e.title), "body": .string(e.body)]),
      ])
    }
    let res = try? await APIClient.shared.post("/live-activity/start-schedule", body: ["startToken": .string(token), "starts": .array(items)], as: Response.self)
    if res != nil {
      ud.set(stamp, forKey: Self.stampKey)
      ud.set(now.timeIntervalSince1970, forKey: Self.sentAtKey)
    }
  }
}
