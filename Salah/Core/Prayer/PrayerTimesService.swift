import Foundation

/// Vakitleri offline-first getirir. RN'deki services/prayer.service.ts ile aynı
/// kurallar ve aynı cache anahtarı (`@salah_prayer_times_cache_<ilçe>`):
/// 1. Cache taze (6 saat) ve en az 3 günü kapsıyorsa ağa çıkmaz; 30+ gün ilerisi elindeyse 7 gün boyunca çıkmaz.
/// 2. Değilse önce yıllık (uygulama uzun süre açılmasa ya da çevrimdışı kalsa da çalışsın diye),
///    olmazsa aylık/haftalık veriyi çekip cache ile birleştirir: önce kendi sunucumuz
///    (/prayer/times), olmazsa ezanvakti.imsakiyem.com.
/// 3. Ağ yoksa elde ne varsa (bayat cache dahil) onu döndürür.
/// Yıllık veri sunucudaki veri setine bağlı (yıl sonunda bir sonraki yıl eklenene kadar 31 Aralık'ta biter);
/// bu yüzden haftada bir (önbellek azaldıysa günde bir) yeniden denenir. Android PrayerTimesService ile aynı.
enum PrayerTimesService {
  static let defaultDistrictId = "9654"

  private static let baseURL = URL(string: "https://ezanvakti.imsakiyem.com/api")!
  private static let cachePrefix = "@salah_prayer_times_cache_"
  private static let freshInterval: TimeInterval = 6 * 3600
  private static let minCoverDays = 3
  private static let longCoverDays = 30
  private static let longFreshInterval: TimeInterval = 7 * 24 * 3600
  private static let yearTargetDays = 300
  private static let yearlyAtPrefix = "@salah_prayer_times_yearly_at_"
  /// Testlerde sahte kaynak ve saat.
  static var fetcher: (String, String) async -> [PrayerDay]? = { await fetch(districtId: $0, range: $1) }
  static var now: () -> Date = { Date() }

  private struct Cache: Codable {
    /// ms (RN biçimi)
    var fetchedAt: Double
    var days: [PrayerDay]
  }

  private struct Response: Decodable {
    var success: Bool
    var data: [PrayerDay]?
  }

  /// Bugün ve sonraki günler. Elde bugünün Diyanet verisi yoksa (uzun çevrimdışı, sunucuda yeni yıl yok) ilçenin
  /// koordinatıyla cihazda hesaplanan 30 gün döner (`PrayerCalc`).
  private static var loading: [String: Task<[PrayerDay], Never>] = [:]
  static func upcomingDays(districtId: String) async -> [PrayerDay] {
    let sourceId = Locations.prayerDistrictId(districtId)
    if sourceId == Locations.gpsId {
      let days = withFallback([], districtId: sourceId)
      if Locations.selectedDistrictId == sourceId { publishImsaks(days) }
      return days
    }
    if let pending = loading[sourceId] { return await pending.value }
    let task = Task { @MainActor in
      let days = withFallback(await loadDays(districtId: sourceId), districtId: sourceId)
      if sourceId == Locations.prayerDistrictId(Locations.selectedDistrictId) { publishImsaks(days) }
      return days
    }
    loading[sourceId] = task
    defer { loading[sourceId] = nil }
    return await task.value
  }

  /// Seçili ilçenin imsaklarını namaz günü sınırı için yazar (`islamicDateString`). Vakit yoksa sınır 04:00'e döner.
  static func publishImsaks(_ days: [PrayerDay] = cachedDays(districtId: Locations.selectedDistrictId)) {
    let table = days.prefix(40).compactMap { d in d.localDay.map { (PrayerZone.dayKey($0), d.times.imsak) } }
    PrayerZone.setImsaks(Dictionary(table) { $1 }, persist: !DebugLaunch.isIsolated)
  }

  private static let coordsPrefix = "@salah_district_coords_v1_"
  private static let fallbackDays = 30

  /// İlçenin koordinatı (Diyanet vakitlerinden bulunmuş); yoksa nil.
  static func coordinates(_ districtId: String) -> PrayerCalc.Coordinates? {
    LocalStore.decode(PrayerCalc.Coordinates.self, coordsPrefix + Locations.prayerDistrictId(districtId))
  }

  /// Önbellekte yeterli Diyanet günü varsa koordinat bir kez bulunup saklanır.
  private static func learnCoordinates(_ districtId: String, days: [PrayerDay]) {
    guard coordinates(districtId) == nil, days.count >= 20, let c = PrayerCalc.fit(days) else { return }
    LocalStore.encode(c, for: coordsPrefix + districtId)
  }

  static func withFallback(_ days: [PrayerDay], districtId: String) -> [PrayerDay] {
    let today = PrayerZone.calendar.startOfDay(for: now())
    if days.count < fallbackDays || days.first?.localDay != today ||
      days[fallbackDays - 1].localDay != PrayerZone.calendar.date(byAdding: .day, value: fallbackDays - 1, to: today) {
      let local = localDays(districtId, start: today, count: fallbackDays)
      if days.isEmpty { return local }
      if !local.isEmpty {
        let existing = Set(days.compactMap(\.localDay))
        let missing = local.filter { day in day.localDay.map { !existing.contains($0) } ?? false }
        return applyGPS(days + missing, districtId: districtId).sorted { $0.date < $1.date }
      }
    }
    return applyGPS(days, districtId: districtId)
  }

  static var egyptianEnabled: Bool {
    get { LocalStore.string("@salah_egypt_method") == "1" }
    set {
      LocalStore.set(newValue ? "1" : nil, for: "@salah_egypt_method")
      gpsChanged()
      publishImsaks()
      LocationChanges.shared.nonce += 1
    }
  }

  static func supportsEgyptian(_ id: String) -> Bool {
    if id == Locations.gpsId { return PrayerZone.zone.identifier == "Africa/Cairo" }
    guard let d = Locations.district(id), Locations.state(d.state_id)?.countryId == "189" else { return false }
    return Locations.bundledCoordinates(id) != nil || coordinates(id) != nil || Locations.gpsPoint?.districtId == id
  }

  private static func localDays(_ id: String, start: Date, count: Int) -> [PrayerDay] {
    let gps = Locations.gpsPoint.flatMap { p in
      p.districtId == id ? PrayerCalc.Coordinates(lat: p.lat, lon: p.lon) : nil
    }
    guard let c = gps ?? Locations.bundledCoordinates(id) ?? coordinates(id) else { return [] }
    let egyptian = egyptianEnabled && supportsEgyptian(id)
    return (0..<count).compactMap { offset in
      PrayerZone.calendar.date(byAdding: .day, value: offset, to: start).flatMap {
        PrayerCalc.day($0, at: c, estimatePolar: true, egyptian: egyptian)
      }
    }
  }

  /// GPS noktası bu kadar uzaktaysa vakitler şehirden değil noktadan hesaplanır.
  static let gpsThresholdKm = 30.0

  /// Seçili ilçenin vakitleri noktadan hesaplanacaksa nokta; ilçenin Diyanet vakitleri geçerliyse nil.
  static func gpsCoordinates(_ districtId: String) -> PrayerCalc.Coordinates? {
    let source = Locations.prayerDistrictId(districtId)
    guard let point = Locations.gpsPoint, Locations.prayerDistrictId(point.districtId) == source else { return nil }
    if source == Locations.gpsId || (egyptianEnabled && supportsEgyptian(source)) { return .init(lat: point.lat, lon: point.lon) }
    if let district = Locations.district(point.districtId), Locations.state(district.state_id)?.countryId == Locations.turkeyId { return nil }
    guard
      let city = Locations.bundledCoordinates(source) ?? coordinates(source),
      LocationWatch.distanceKm(city.lat, city.lon, point.lat, point.lon) > gpsThresholdKm
    else { return nil }
    return .init(lat: point.lat, lon: point.lon)
  }

  /// Saatleri GPS noktasından hesaplar; tarih ve Hicri alanlar Diyanet gününden kalır. Hesaplanamayan gün (yüksek enlem)
  /// olduğu gibi döner. Sonuç asla diske yazılmaz.
  static func applyGPS(_ days: [PrayerDay], districtId: String) -> [PrayerDay] {
    let egyptian = egyptianEnabled && supportsEgyptian(districtId)
    let city = egyptian ? Locations.bundledCoordinates(districtId) ?? coordinates(districtId) : nil
    guard let c = gpsCoordinates(districtId) ?? city else { return days }
    return days.map { day in
      guard let date = day.localDay, let computed = PrayerCalc.day(date, at: c, egyptian: egyptian) else { return day }
      var out = day
      out.times = computed.times
      return out
    }
  }

  /// Nokta değişti: bellekteki sonuçlar atılır.
  static func gpsChanged() {
    tomorrowMemo = nil
    loading = [:]
  }

  private static func loadDays(districtId: String) async -> [PrayerDay] {
    let cache = readCache(districtId)
    if let cache { learnCoordinates(districtId, days: cache.days) }
    let cached = cache.map { fromToday($0.days) } ?? []
    if let cache {
      let age = now().timeIntervalSince1970 - cache.fetchedAt / 1000
      if age < freshInterval, cached.count >= minCoverDays { return cached }
      if age < longFreshInterval, cached.count >= longCoverDays, covers(cached) { return cached }
    }

    // Yıllık önce; aylık uç sunucunun (UTC) takvim ayını döndürür: ay başı/sonunda bugünü
    // kapsamayabilir, o zaman haftalıkla tamamlanır.
    let ranges = yearlyDue(districtId, coverDays: cached.count) ? ["yearly", "monthly", "weekly"] : ["monthly", "weekly"]
    var fetched = false
    for range in ranges {
      if range == "yearly" { LocalStore.set(String(now().timeIntervalSince1970), for: yearlyAtPrefix + districtId) }
      guard let days = await fetcher(districtId, range) else { continue }
      mergeAndSave(districtId, days)
      fetched = true
      let merged = fromToday(readCache(districtId)?.days ?? days)
      if covers(merged) { return merged }
    }
    return fetched ? fromToday(readCache(districtId)?.days ?? []) : cached
  }

  /// Önce kendi sunucumuz (Diyanet açık veri seti; dış servise bağımlı değil), olmazsa
  /// ezanvakti.imsakiyem.com. İkisi de aynı JSON biçimini döner.
  private static func fetch(districtId: String, range: String) async -> [PrayerDay]? {
    let sources = [
      URL(string: APIClient.shared.baseURL.absoluteString + "/prayer/times/\(districtId)/\(range)?startDate=\(PrayerZone.dayKey(now()))"),
      baseURL.appendingPathComponent("prayer-times/\(districtId)/\(range)"),
    ].compactMap { $0 }
    for url in sources {
      var request = URLRequest(url: url)
      request.timeoutInterval = 10
      guard let (data, response) = try? await URLSession.shared.data(for: request),
        (response as? HTTPURLResponse)?.statusCode == 200,
        let res = try? JSONDecoder().decode(Response.self, from: data),
        res.success, let days = res.data, !days.isEmpty
      else { continue }
      return days
    }
    return nil
  }

  /// Bu Ramazan'ın imsakiyesi: yıllık vakitlerden süzülür, ilçe ve yıl başına saklanır. Yıllık veri takvim yılını
  /// kapsadığından Ocak'tan önce gelecek Ramazan için boş dönebilir.
  static func imsakiye(districtId: String, window: RamadanWindow) async throws -> [PrayerDay] {
    let sourceId = Locations.prayerDistrictId(districtId)
    func local() throws -> [PrayerDay] {
      let days = localDays(sourceId, start: window.start, count: window.days)
      guard !days.isEmpty else { throw URLError(.cannotLoadFromNetwork) }
      return days
    }
    if sourceId == Locations.gpsId { return try local() }
    let key = "@salah_imsakiye_v1_\(sourceId)_\(window.hijriYear)"
    let keep = window.hijriYear != RamadanPlan.previewHijriYear
    if keep, let saved = LocalStore.decode([PrayerDay].self, key), saved.count >= 29 { return applyGPS(saved, districtId: sourceId) }
    guard !DebugLaunch.isIsolated, let year = await fetch(districtId: sourceId, range: "yearly") else { return try local() }
    let days = RamadanPlan.imsakiye(year, window: window, calendar: PrayerZone.calendar)
    if days.isEmpty { return try local() }
    if keep, days.count >= 29 { LocalStore.encode(days, for: key) }
    return applyGPS(days, districtId: sourceId)
  }

  /// Önbellekteki bugün ve sonraki günler (ağa çıkmaz; widget'lar için).
  static func cachedDays(districtId: String) -> [PrayerDay] {
    withFallback(fromToday(readCache(districtId)?.days ?? []), districtId: districtId)
  }

  /// `now`'ın ertesi gününün vakitleri (önbellekten; ağa çıkmaz). Yatsıdan sonra geri sayım yarının imsakına işlesin
  /// diye; yoksa nil (çağıran bugünün saatine düşer). Saniyelik ekranlar için bulunan sonuç gün boyu bellekte tutulur.
  static func tomorrowTimes(now: Date = Date(), districtId: String = Locations.selectedDistrictId) -> PrayerTimes? {
    let cal = PrayerZone.calendar
    let start = cal.startOfDay(for: now)
    if let m = tomorrowMemo, m.district == districtId, m.day == start { return m.times }
    guard let next = cal.date(byAdding: .day, value: 1, to: start),
      let times = cachedDays(districtId: districtId).first(where: { $0.localDay == next })?.times
    else { return nil }
    tomorrowMemo = (districtId, start, times)
    return times
  }
  private static var tomorrowMemo: (district: String, day: Date, times: PrayerTimes)?

  static func today(districtId: String) async -> PrayerDay? {
    let days = await upcomingDays(districtId: districtId)
    let today = PrayerZone.calendar.startOfDay(for: now())
    return days.first { $0.localDay == today }
  }

  // MARK: - Cache

  private static func readCache(_ districtId: String) -> Cache? {
    LocalStore.decode(Cache.self, cachePrefix + Locations.prayerDistrictId(districtId))
  }

  /// Yeni günleri eskilerle birleştirir (tarihe göre tekil, sıralı), dünden öncesini atar.
  private static func mergeAndSave(_ districtId: String, _ newDays: [PrayerDay]) {
    var byDay: [Date: PrayerDay] = [:]
    for day in (readCache(districtId)?.days ?? []) + newDays {
      if let d = day.localDay { byDay[d] = day }
    }
    let cal = PrayerZone.calendar
    let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now()))!
    let days = byDay.filter { $0.key >= yesterday }.sorted { $0.key < $1.key }.map(\.value)
    LocalStore.encode(Cache(fetchedAt: now().timeIntervalSince1970 * 1000, days: days), for: cachePrefix + districtId)
    learnCoordinates(districtId, days: days)
  }

  private static func fromToday(_ days: [PrayerDay]) -> [PrayerDay] {
    let today = PrayerZone.calendar.startOfDay(for: now())
    return days.filter { ($0.localDay ?? .distantPast) >= today }
  }

  /// Yıllık veri gerekli mi: elde yaklaşık bir yıl yoksa haftada bir; 30 günden az kaldıysa günde bir.
  private static func yearlyDue(_ districtId: String, coverDays: Int) -> Bool {
    guard coverDays < yearTargetDays else { return false }
    let last = LocalStore.string(yearlyAtPrefix + districtId).flatMap(Double.init) ?? 0
    let wait: TimeInterval = coverDays < longCoverDays ? 24 * 3600 : longFreshInterval
    return now().timeIntervalSince1970 - last >= wait
  }

  private static func covers(_ days: [PrayerDay]) -> Bool {
    days.count >= minCoverDays && days.first?.localDay == PrayerZone.calendar.startOfDay(for: now())
  }
}
