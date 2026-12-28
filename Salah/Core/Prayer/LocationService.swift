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
    guard let found = await resolve(location, allowNearbyLookup: true) else { throw Failure.notRecognized }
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
  func resolve(_ location: CLLocation, allowNearbyLookup: Bool = false) async -> Locations.Found? {
    guard CLLocationCoordinate2DIsValid(location.coordinate), location.horizontalAccuracy >= 0,
      abs(location.timestamp.timeIntervalSinceNow) <= 600 else { return nil }
    let lat = location.coordinate.latitude, lon = location.coordinate.longitude
    let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "tr_TR"))
    func finish(_ local: Locations.Found?) async -> Locations.Found? {
      guard allowNearbyLookup else { return local }
      return await NearbyDistricts.shared.resolve(local, lat: lat, lon: lon, iso: placemarks?.first?.isoCountryCode)
    }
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
      return await finish(Locations.locate(iso: iso, names: names, lat: lat, lon: lon))
    }
    // Ters kodlama boş ya da çevrimdışı: koordinata en yakın yurt dışı şehri (Türkiye kutusu içinde değil).
    guard let place = placemarks?.first else { return await finish(Locations.locate(iso: nil, names: [], lat: lat, lon: lon)) }
    guard let region = place.administrativeArea ?? place.locality,
      let state = Locations.state(matching: region),
      let district = Locations.turkishDistrict(ofState: state._id, matching: [place.subAdministrativeArea, place.locality].compactMap { $0 })
    else {
      // Ülke kodu yoksa (TR denmediyse) en yakın şehre düş.
      return await finish(place.isoCountryCode == nil ? Locations.locate(iso: nil, names: [], lat: lat, lon: lon) : Locations.standalone(lat: lat, lon: lon))
    }
    return Locations.Found(state: state, district: district, gps: .init(lat: lat, lon: lon))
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

/// Only the last rounded query is kept in memory. Selection persists via Locations.
@MainActor
final class NearbyDistricts {
  private struct Response: Decodable { let success: Bool; let data: [City] }
  private struct City: Decodable {
    struct Country: Decodable { let iso2: String }
    struct Point: Decodable { let lat, lon: Double }
    let district_id: String
    let country: Country
    let coordinates: Point
  }
  private var cache: (url: URL, time: Date, cities: [City])?
  private let fetch: @MainActor (URL) async throws -> Data?
  init(fetch: @escaping @MainActor (URL) async throws -> Data?) { self.fetch = fetch }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
      completionHandler(nil)
    }
  }

  static let shared = NearbyDistricts(fetch: download)

  private static func download(_ url: URL) async throws -> Data? {
    guard !DebugLaunch.isIsolated else { return nil }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForResource = 4
    config.httpCookieStorage = nil
    config.urlCache = nil
    let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return data
  }

  func resolve(_ local: Locations.Found?, lat: Double, lon: Double, iso: String?) async -> Locations.Found? {
    guard local?.district._id == Locations.gpsId, !Task.isCancelled else { return local }
    func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }
    guard let url = URL(string: "https://ezanvakti.imsakiyem.com/api/v2/locations/nearest?lat=\(rounded(lat))&lon=\(rounded(lon))&limit=5&radius_km=30") else { return local }
    let cities: [City]
    if let cache, cache.url == url, (0..<86400).contains(-cache.time.timeIntervalSinceNow) {
      cities = cache.cities
    } else {
      guard let data = try? await fetch(url), !Task.isCancelled,
        let result = try? JSONDecoder().decode(Response.self, from: data), result.success else { return local }
      cities = result.data
      cache = (url, Date(), cities)
    }
    var best = local
    var closest = PrayerTimesService.gpsThresholdKm
    for city in cities {
      let c = city.coordinates
      guard let district = Locations.district(city.district_id),
        let state = Locations.state(district.state_id), let country = Locations.country(state.countryId),
        let code = country.geo ?? country.iso, code == city.country.iso2, iso == nil || iso == code,
        (-90...90).contains(c.lat), (-180...180).contains(c.lon) else { continue }
      let km = LocationWatch.distanceKm(lat, lon, c.lat, c.lon)
      guard km <= closest else { continue }
      closest = km
      best = Locations.Found(state: state, district: district, gps: .init(lat: lat, lon: lon))
    }
    return best
  }
}
