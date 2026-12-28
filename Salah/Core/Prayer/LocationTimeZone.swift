import CoreLocation
import Foundation
import WidgetKit

/// Seçilen yerin saat dilimi. Diyanet vakitleri ("HH:mm") o yerin yerel saatidir; hesaplar cihazın değil bu saat
/// diliminin takvimiyle yapılır (`PrayerZone`). Kullanıcının GPS'i kullanılmaz.
///
/// Çözüm sırası (yurtdışı): ilçe tablosu → önbellekteki çözülmüş zone → eyalet tablosu → ülkenin ana zone'u → cihaz.
/// Türkiye her zaman Europe/Istanbul. Çok dilimli ülkelerin (Rusya, Brezilya, Avustralya...) bütün ilçeleri tablodadır;
/// tabloda olmayan ilçe seçilirse bir kez `CLGeocoder` ile zone'u bulunur ve ilçe kimliği başına saklanır; ağ yoksa
/// ülkenin ana zone'u kullanılır ve sonraki açılışta yeniden denenir. Veri: `location-timezones.json` (`scripts/gen-location-timezones.py`).
enum LocationTimeZone {
  struct Entry: Decodable, Equatable, Sendable {
    let zone: String
    let lat: Double
    let lon: Double
  }

  struct Table: Decodable, Sendable {
    let turkey: String
    let countries: [String: String]
    let states: [String: String]
    let districts: [String: String]
    let multi: [String: [Entry]]

    static let empty = Table(turkey: "Europe/Istanbul", countries: [:], states: [:], districts: [:], multi: [:])
  }

  /// İlçe kimliği başına çözülmüş zone kimliği (geocoder sonucu). v1 kayıtları yanlış olabilir, okunmaz.
  static let cachePrefix = "@salah_district_tz_v2_"

  static let table: Table = {
    guard let url = Bundle.main.url(forResource: "location-timezones", withExtension: "json"),
      let data = try? Data(contentsOf: url), let table = try? JSONDecoder().decode(Table.self, from: data)
    else { return .empty }
    return table
  }()

  // MARK: - Çözüm

  /// Seçili ilçenin saat dilimi.
  static func zone(forDistrict districtId: String) -> TimeZone {
    if districtId == Locations.gpsId { return .current }
    let district = Locations.district(districtId)
    let state = district.flatMap { Locations.state($0.state_id) }
    let id = zoneID(
      countryId: state?.countryId, stateId: state?._id, districtId: districtId,
      resolved: LocalStore.string(cachePrefix + districtId), table: table)
    return id.flatMap { TimeZone(identifier: $0) } ?? .current
  }

  /// Saf çözüm (testler tabloyu verir). Ülke bilinmiyorsa nil (çağıran cihaz saat dilimine düşer).
  static func zoneID(
    countryId: String?, stateId: String?, districtId: String? = nil, resolved: String?, table: Table
  ) -> String? {
    guard let countryId else { return nil }
    if countryId == Locations.turkeyId { return table.turkey }
    if let districtId, let z = table.districts[districtId], TimeZone(identifier: z) != nil { return z }
    if let resolved, TimeZone(identifier: resolved) != nil { return resolved }
    if let stateId, let z = table.states[stateId] { return z }
    return table.countries[countryId]
  }

  /// Koordinata en yakın "multi" zone'u (büyük daire uzaklığı). Yalnız tahmindir: sınır bölgelerinde yanılır (Kazan'a en
  /// yakın zone Ulyanovsk'tur ama Kazan Moskova saatini kullanır). İlçe tablosunda olmayan yerler için son çaredir.
  static func nearestZone(lat: Double, lon: Double, in entries: [Entry]) -> String? {
    entries.min { distance(lat, lon, $0.lat, $0.lon) < distance(lat, lon, $1.lat, $1.lon) }?.zone
  }

  private static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
    let r = Double.pi / 180
    let a = sin((lat2 - lat1) * r / 2), b = sin((lon2 - lon1) * r / 2)
    return a * a + cos(lat1 * r) * cos(lat2 * r) * b * b
  }

  /// Geocoder gerekir mi: yurtdışında, çok dilimli ülkede, ilçe ve eyalet tablosunda yok, henüz çözülmemiş.
  static func needsGeocode(districtId: String, table: Table = table) -> Bool {
    guard let district = Locations.district(districtId), let state = Locations.state(district.state_id),
      state.countryId != Locations.turkeyId, table.districts[districtId] == nil,
      table.multi[state.countryId] != nil, table.states[state._id] == nil
    else { return false }
    return LocalStore.string(cachePrefix + districtId) == nil
  }

  // MARK: - Uygulama

  /// Seçili ilçenin zone'unu bu süreçte sabitler ve widget uzantısına (App Group) yazar. Seçim, açılış ve
  /// geocoder sonucu sonrası çağrılır; değişince `true` döner.
  @discardableResult
  static func apply(districtId: String = Locations.selectedDistrictId) -> Bool {
    let zone = zone(forDistrict: districtId)
    let changed = PrayerZone.zone.identifier != zone.identifier
    PrayerZone.publish(zone, toAppGroup: !DebugLaunch.isIsolated)
    if changed, !DebugLaunch.isIsolated {
      // Widget'lar yeni saat diliminde yeniden hesaplasın; saat ve bildirimler de yeni plana geçsin.
      WidgetCenter.shared.reloadAllTimelines()
      Task { @MainActor in WatchBridge.shared.push(force: true) }
    }
    return changed
  }

  /// Açılış (SalahApp.init): son uygulanan zone App Group'tan sabitlenir; ilçe listesi (~800 KB JSON) ilk
  /// kareden önce okunmaz. Asıl çözüm `apply()` ile ilk kareden sonra yapılır (SalahApp `.task`); zone ancak
  /// ilçe değişince değişir, o da `apply` çağırır. Kayıt yoksa (ilk açılış, izole önizleme) hemen çözülür.
  static func applyStored() {
    guard !DebugLaunch.isIsolated,
      let id = UserDefaults(suiteName: PrayerZone.appGroupID)?.string(forKey: PrayerZone.storageKey),
      let zone = TimeZone(identifier: id)
    else {
      apply()
      return
    }
    PrayerZone.pin(zone)
    // Eski sürümden geçişte imsak tablosu henüz yok.
    if !PrayerZone.hasImsaks { PrayerTimesService.publishImsaks() }
  }

  /// Seçim değişti: zone'u hemen uygula, çok dilimli ülkedeyse arka planda çöz.
  static func districtChanged() {
    apply()
    PrayerTimesService.publishImsaks()
    Task { await resolveIfNeeded() }
  }

  /// Seçili ilçe çok dilimli ülkedeyse ve zone'u henüz çözülmediyse bir kez geocode eder (ağ yoksa sessizce sonraya kalır).
  static func resolveIfNeeded(districtId: String = Locations.selectedDistrictId) async {
    guard !DebugLaunch.isIsolated, needsGeocode(districtId: districtId),
      let district = Locations.district(districtId), let state = Locations.state(district.state_id),
      let country = Locations.country(state.countryId)
    else { return }
    let english = Locale(identifier: "en")
    let countryName = country.iso.flatMap { english.localizedString(forRegionCode: $0) } ?? country.name
    let cityName = Locations.displayName(district.name)
    let regionName = Locations.displayName(state.name)
    let query = [cityName, regionName == cityName || state.name == country.name ? nil : regionName, countryName]
      .compactMap { $0 }.joined(separator: ", ")
    guard let placemark = try? await CLGeocoder().geocodeAddressString(query).first else { return }
    // Başka ülkeden gelen eşleşme güvenilmez.
    if let iso = placemark.isoCountryCode, let expected = country.geo ?? country.iso, iso != expected { return }
    let id =
      placemark.timeZone?.identifier
      ?? placemark.location.flatMap {
        nearestZone(lat: $0.coordinate.latitude, lon: $0.coordinate.longitude, in: table.multi[state.countryId] ?? [])
      }
    guard let id, TimeZone(identifier: id) != nil else { return }
    LocalStore.set(id, for: cachePrefix + districtId)
    // Seçim bu arada değiştiyse yalnız sonucu sakla.
    guard districtId == Locations.selectedDistrictId else { return }
    if apply(districtId: districtId) { LocationChanges.shared.nonce += 1 }
  }
}
