import AppIntents
import WidgetKit
import UserNotifications

@available(iOS 17.0, *)
struct MarkPrayerIntent: AppIntent {
  static var title: LocalizedStringResource = "Mark Prayer"

  @Parameter(title: "Prayer ID")
  var prayerId: String

  init() {}
  init(prayerId: String) { self.prayerId = prayerId }

  func perform() async throws -> some IntentResult {
    guard let ud = UserDefaults(suiteName: appGroupID) else { return .result() }

    let backendId = widgetToBackendPrayerID[prayerId] ?? prayerId

    // Vakti girmemiş namaz işaretlenmez (widget eski çizimde kalmış olabilir; uygulamadaki kural).
    guard let widget = WidgetData.load(),
          let info = allPrayers.first(where: { $0.id == prayerId }),
          isPrayerAvailable(info, widget: widget)
    else {
      WidgetCenter.shared.reloadAllTimelines()
      return .result()
    }

    // Detect kaza: check if prayer window has expired
    let isKaza = prayerWindowExpired(prayerId: prayerId, widget: widget)

    // Kayıt gününü ve hesabı dokunma anında al (uygulamadaki `islamicDateString` kuralı).
    let date = islamicDateString(imsak: widget.imsak)
    let account = ud.string(forKey: "salah_account")

    // Optimistic local update so widget refreshes instantly
    applyLocalUpdate(ud: ud, backendId: backendId, isKaza: isKaza, dayKey: date)
    ud.synchronize()
    // Uygulamanın kurduğu "vakit çıkmak üzere" hatırlatması (MissedPrayers.id ile aynı kimlik) silinir.
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["salah.native.missed.\(date).\(backendId)"])

    WidgetCenter.shared.reloadAllTimelines()

    // Try direct API call — no need to open the app
    let apiSuccess = await trackOnBackend(ud: ud, prayerTime: backendId, isKaza: isKaza, date: date)

    if !apiSuccess {
      // Fallback: queue so App.tsx syncs it when the app opens
      let existing = ud.string(forKey: "salah_pending_prayers") ?? ""
      let entry = WidgetPendingPrayer(id: backendId, kaza: isKaza, date: date, owner: account?.isEmpty == false ? account : nil).encoded
      ud.set(existing.isEmpty ? entry : "\(existing),\(entry)", forKey: "salah_pending_prayers")
    }

    // Second reload after API completes to sync any widgets that missed the first
    WidgetCenter.shared.reloadAllTimelines()

    return .result()
  }

  // MARK: - Local Optimistic Update

  private func applyLocalUpdate(ud: UserDefaults, backendId: String, isKaza: Bool, dayKey: String) {
    var tracker: TrackerData
    if let raw = ud.data(forKey: "salah_tracker_data"),
       let stored = try? JSONDecoder().decode(TrackerData.self, from: raw), stored.date == dayKey {
      tracker = stored
    } else {
      // Yeni namaz günü, uygulama henüz açılmadı: önceki günü "_prev"e al, yeni gün kaydı oluştur.
      if let raw = ud.data(forKey: "salah_tracker_data") { ud.set(raw, forKey: "salah_tracker_data_prev") }
      tracker = TrackerData(completedPrayers: [], kazaPrayers: [], date: dayKey)
    }

    let alreadyDone = tracker.completedPrayers.contains(prayerId)
      || tracker.completedPrayers.contains(backendId)
    guard !alreadyDone else { return }

    tracker.completedPrayers.append(backendId)
    if isKaza { tracker.kazaPrayers.append(backendId) }

    if let enc = try? JSONEncoder().encode(tracker) {
      ud.set(enc, forKey: "salah_tracker_data")
    }
  }

  // MARK: - Backend API Call

  private func trackOnBackend(ud: UserDefaults, prayerTime: String, isKaza: Bool, date: String) async -> Bool {
    // Eski sürümden kalan düz metin token'lar varsa önce Keychain'e taşı.
    SalahKeychain.migrateFromDefaults(ud)
    guard let apiUrl = ud.string(forKey: "salah_api_url"),
          let token = SalahKeychain.get(SalahKeychain.accessToken), !token.isEmpty,
          let url = URL(string: "\(apiUrl)/prayer/track") else { return false }

    if let result = await postTrack(url: url, token: token, prayerTime: prayerTime, isKaza: isKaza, date: date) {
      return result
    }

    // 401 → try refresh
    if let newToken = await refreshAccessToken(ud: ud) {
      return await postTrack(url: url, token: newToken, prayerTime: prayerTime, isKaza: isKaza, date: date) ?? false
    }

    return false
  }

  // Returns true on 2xx, false on other errors, nil on 401
  private func postTrack(url: URL, token: String, prayerTime: String, isKaza: Bool, date: String) async -> Bool? {
    var req = URLRequest(url: url, timeoutInterval: 10)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    req.setValue(date, forHTTPHeaderField: "X-Prayer-Day")
    req.httpBody = try? JSONSerialization.data(withJSONObject: [
      "prayer_time": prayerTime,
      "is_kaza": isKaza,
      "date": date,
    ])

    do {
      let (_, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse else { return false }
      if http.statusCode == 401 { return nil }      // signal refresh needed
      // Yalnız 2xx başarı; diğerleri (400/403/408/429/5xx) kuyruğa alınır, uygulama açılınca yeniden denenir.
      return (200...299).contains(http.statusCode)
    } catch {
      return false
    }
  }

  // MARK: - Token Refresh

  private func refreshAccessToken(ud: UserDefaults) async -> String? {
    guard let apiUrl = ud.string(forKey: "salah_api_url"),
          let refreshToken = SalahKeychain.get(SalahKeychain.refreshToken), !refreshToken.isEmpty,
          let url = URL(string: "\(apiUrl)/auth/refresh") else { return nil }

    // Yanıt kaybolursa yeni token kaydedilemez; yavaş ağda erken pes etme.
    var req = URLRequest(url: url, timeoutInterval: 20)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try? JSONSerialization.data(withJSONObject: ["refreshToken": refreshToken])

    // Damga istekten ÖNCE: yanıt beklenirken çıkış yapıldıysa token'lar geri yazılmaz.
    let stamp = Date().timeIntervalSince1970 * 1000
    do {
      let (data, _) = try await URLSession.shared.data(for: req)
      guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let newAccess = json["accessToken"] as? String,
            let newRefresh = json["refreshToken"] as? String else { return nil }
      // Uygulama ile ortak Keychain: uygulama bir sonraki isteğinde bu taze
      // token'ları doğrudan okur.
      SalahKeychain.store(access: newAccess, refresh: newRefresh, stampMs: stamp)
      return newAccess
    } catch {
      return nil
    }
  }

}

private func timeToMinutes(_ timeStr: String) -> Int {
  let parts = timeStr.split(separator: ":").compactMap { Int($0) }
  guard parts.count >= 2 else { return 0 }
  return parts[0] * 60 + parts[1]
}

/// Vaktin çıkışı geçti mi (işaretlenirse kaza). Kontrol Merkezi düğmesi de kullanır.
func prayerWindowExpired(prayerId: String, widget: WidgetData, at date: Date = Date()) -> Bool {
  let now = PrayerZone.calendar.dateComponents([.hour, .minute], from: date)
  let nowMin = (now.hour ?? 0) * 60 + (now.minute ?? 0)

  let inBridge = nowMin < PrayerZone.rolloverMinutes(imsak: widget.imsak)

  switch prayerId {
  case "sabah":
    if inBridge { return true }
    let end = timeToMinutes(widget.gunes)
    return end > 0 && nowMin >= end
  case "ogle":
    if inBridge { return true }
    let end = timeToMinutes(widget.ikindi)
    return end > 0 && nowMin >= end
  case "ikindi":
    if inBridge { return true }
    let end = timeToMinutes(widget.aksam)
    return end > 0 && nowMin >= end
  case "aksam":
    if inBridge { return true }
    let end = timeToMinutes(widget.yatsi)
    return end > 0 && nowMin >= end
  case "yatsi":
    return false
  default:
    return false
  }
}
