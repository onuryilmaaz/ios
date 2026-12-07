import CoreLocation
import Foundation

/// Seçili yerin kıble açısı (saate gider). Koordinat sırası: bu ilçe için son GPS çözümü (`LocationWatch.Resolved`),
/// yoksa ilçe adının bir kez coğrafi kodlanması; sonuç ilçe başına saklanır (ağ yoksa sonraya kalır).
@MainActor
enum QiblaPlace {
  private static let cachePrefix = "@salah_qibla_place_"
  private static var resolving: Set<String> = []

  struct Entry: Codable, Equatable {
    let bearing: Double
    let place: String
  }

  /// Saate gidecek kıble; henüz çözülmediyse nil (çözüm arka planda başlar).
  static func current() -> WatchState.Qibla? {
    let id = Locations.selectedDistrictId
    if let cached = LocalStore.decode(Entry.self, cachePrefix + id) { return .init(bearing: cached.bearing, place: cached.place) }
    if let resolved = LocalStore.decode(LocationWatch.Resolved.self, LocationWatch.lastResolvedKey), resolved.districtId == id,
      let bearing = QiblaMath.bearing(latitude: resolved.lat, longitude: resolved.lon) {
      let entry = Entry(bearing: bearing, place: Locations.selectedDisplayName)
      LocalStore.encode(entry, for: cachePrefix + id)
      return .init(bearing: entry.bearing, place: entry.place)
    }
    Task { await resolveIfNeeded(districtId: id) }
    return nil
  }

  static func resolveIfNeeded(districtId: String) async {
    guard !DebugLaunch.isIsolated, !resolving.contains(districtId), LocalStore.string(cachePrefix + districtId) == nil,
      let district = Locations.district(districtId), let state = Locations.state(district.state_id),
      let country = Locations.country(state.countryId)
    else { return }
    resolving.insert(districtId)
    defer { resolving.remove(districtId) }
    let english = Locale(identifier: "en")
    let countryName = country.iso.flatMap { english.localizedString(forRegionCode: $0) } ?? country.name
    let cityName = Locations.displayName(district.name)
    let regionName = Locations.displayName(state.name)
    let query = [cityName, regionName == cityName || state.name == country.name ? nil : regionName, countryName]
      .compactMap { $0 }.joined(separator: ", ")
    guard let placemark = try? await CLGeocoder().geocodeAddressString(query).first, let location = placemark.location else { return }
    if let iso = placemark.isoCountryCode, let expected = country.geo ?? country.iso, iso != expected { return }
    guard let bearing = QiblaMath.bearing(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude) else { return }
    LocalStore.encode(Entry(bearing: bearing, place: Locations.displayName(district.name)), for: cachePrefix + districtId)
    if districtId == Locations.selectedDistrictId { WatchBridge.shared.push(force: true) }
  }
}
