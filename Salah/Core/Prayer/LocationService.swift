import CoreLocation

/// Konum izni + tek seferlik konum + ters coğrafi kodlamayla il tespiti.
/// RN: services/districtResolver.ts (expo-location yerine CoreLocation).
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
  static let shared = LocationService()

  enum Failure: Error { case denied, unavailable, notRecognized }

  private let manager = CLLocationManager()
  private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
  private var locationContinuation: CheckedContinuation<CLLocation, Error>?

  override private init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyKilometer
  }

  /// İzin ister, konumu alır, ili ve o ilin varsayılan ilçesini döndürür.
  func detectDistrict() async throws -> Locations.Found {
    var status = manager.authorizationStatus
    if status == .notDetermined {
      status = await withCheckedContinuation { continuation in
        authContinuation = continuation
        manager.requestWhenInUseAuthorization()
      }
    }
    guard status == .authorizedWhenInUse || status == .authorizedAlways else { throw Failure.denied }

    guard locationContinuation == nil else { throw Failure.unavailable }
    let location = try await withCheckedThrowingContinuation { continuation in
      locationContinuation = continuation
      manager.requestLocation()
    }
    guard let found = await resolve(location) else { throw Failure.notRecognized }
    return found
  }

  /// İzin zaten verilmiş mi (sormadan).
  var hasPermission: Bool {
    let status = manager.authorizationStatus
    return status == .authorizedWhenInUse || status == .authorizedAlways
  }

  /// İzin istemeden tek seferlik konum; izin yoksa ya da alınamazsa nil.
  /// Son 10 dakikadaki bilinen konum il tespiti için yeterli (Android `currentLocation`).
  func currentLocation() async -> CLLocation? {
    guard hasPermission else { return nil }
    if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 10 * 60 { return last }
    // Başka bir istek sürüyorsa (ör. Ayarlar'daki konum bulma) çakıştırma; bir sonraki açılışta denenir.
    guard locationContinuation == nil else { return nil }
    return try? await withCheckedThrowingContinuation { continuation in
      locationContinuation = continuation
      manager.requestLocation()
    }
  }

  /// Koordinat → il ve ilçe; bulunamazsa nil.
  func resolve(_ location: CLLocation) async -> Locations.Found? {
    let lat = location.coordinate.latitude, lon = location.coordinate.longitude
    let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "tr_TR"))
    // Yurtdışı: Diyanet'in o ülkedeki şehir/eyalet listesinden.
    if let pm = placemarks?.first, let iso = pm.isoCountryCode, iso != "TR" {
      // Diyanet adları yerel yazımla ("Munchen", "Bayern"): ülkenin kendi diliyle de çözümlenir.
      var marks = [pm]
      if let native = Self.nativeLocale(iso),
        let local = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: native).first
      {
        marks.insert(local, at: 0)
      }
      let names = marks.flatMap { [$0.locality, $0.subAdministrativeArea, $0.administrativeArea] }.compactMap { $0 }
      return Locations.locate(iso: iso, names: names, lat: lat, lon: lon)
    }
    // Ters kodlama boş ya da çevrimdışı: koordinata en yakın yurt dışı şehri (Türkiye kutusu içinde değil).
    guard let place = placemarks?.first else { return Locations.locate(iso: nil, names: [], lat: lat, lon: lon) }
    guard let region = place.administrativeArea ?? place.locality,
      let state = Locations.state(matching: region),
      let district = Locations.turkishDistrict(ofState: state._id, matching: [place.subAdministrativeArea, place.locality].compactMap { $0 })
    else {
      // Ülke kodu yoksa (TR denmediyse) en yakın şehre düş.
      return place.isoCountryCode == nil ? Locations.locate(iso: nil, names: [], lat: lat, lon: lon) : nil
    }
    return Locations.Found(state: state, district: district)
  }

  /// Ülkenin yerel dili (DE → de_DE); bulunamazsa ülkedeki ilk dil.
  private static func nativeLocale(_ iso: String) -> Locale? {
    let ids = Locale.availableIdentifiers.filter { $0.hasSuffix("_\(iso)") }.sorted()
    let id = ids.first { $0 == "\(iso.lowercased())_\(iso)" } ?? ids.first { !$0.hasPrefix("en_") } ?? ids.first
    return id.map(Locale.init(identifier:))
  }

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    Task { @MainActor in
      guard status != .notDetermined, let c = self.authContinuation else { return }
      self.authContinuation = nil
      c.resume(returning: status)
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last else { return }
    Task { @MainActor in
      self.locationContinuation?.resume(returning: location)
      self.locationContinuation = nil
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in
      self.locationContinuation?.resume(throwing: Failure.unavailable)
      self.locationContinuation = nil
    }
  }
}
