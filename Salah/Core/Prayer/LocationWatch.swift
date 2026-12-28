import CoreLocation
import Foundation

/// Kullanıcı şehir değiştirdiğinde namaz vakitlerinin kendiliğinden güncellenmesi.
/// Android `LocationWatch.kt` ile aynı kurallar (RN services/locationWatch.service.ts).
///
/// Arka planda konum izlenmez; uygulama öne geldiğinde ve ana sayfaya dönüldüğünde ucuz bir kontrol yapılır:
/// en fazla 30 dakikada bir, yalnız izin ZATEN verilmişse (sormadan), 25 km'den az hareket
/// ve aynı ilçede ters coğrafi kodlama bile yapılmaz. İlçe değiştiyse: otomatik seçilmişse
/// sessizce güncellenir, elle seçilmişse sorulur. Elle başka ilçe seçilince sınır sıfırlanır: ana sayfaya
/// dönüldüğünde gerçek konum farklıysa hemen sorulur (daha önce reddedilen öneri dahil).
@MainActor
enum LocationWatch {
  static let lastCheckKey = "@salah_location_last_check"
  /// Son ters coğrafi kodlamanın sonucu: {lat, lon, districtId}.
  static let lastResolvedKey = "@salah_location_last_resolved"
  /// Reddedilen öneriyi tekrar tekrar sormamak için.
  static let declinedDistrictKey = "@salah_location_declined_district"
  static let checkInterval: TimeInterval = 30 * 60
  nonisolated static let minMoveKm = 25.0

  struct Resolved: Codable, Equatable {
    let lat: Double
    let lon: Double
    let districtId: String
  }

  enum Action: Equatable { case none, silentUpdate, ask }

  /// İki koordinat arası kuş uçuşu mesafe (km).
  nonisolated static func distanceKm(_ aLat: Double, _ aLon: Double, _ bLat: Double, _ bLon: Double) -> Double {
    let r = 6371.0
    let dLat = (bLat - aLat) * .pi / 180
    let dLon = (bLon - aLon) * .pi / 180
    let h = pow(sin(dLat / 2), 2) + pow(sin(dLon / 2), 2) * cos(aLat * .pi / 180) * cos(bLat * .pi / 180)
    return 2 * r * asin(sqrt(h))
  }

  /// Pahalı ters coğrafi kodlama gerekli mi? İkisi birden gerekir ki atlansın: kayda değer hareket yok
  /// VE seçili ilçe en son çözümlenenle aynı (kullanıcı yerinden kıpırdamadan başka şehir seçtiyse fark edilir).
  nonisolated static func needsResolve(_ prev: Resolved?, lat: Double, lon: Double, currentDistrictId: String?) -> Bool {
    guard let prev else { return true }
    let moved = distanceKm(prev.lat, prev.lon, lat, lon) >= minMoveKm
    return moved || currentDistrictId != prev.districtId
  }

  // A failed silent geocode must not replace a recently matched city at the same point.
  static func keepCity(_ current: String?, _ resolved: String, _ stored: Locations.GPSPoint?, _ lat: Double, _ lon: Double) -> Bool {
    guard let current, current != Locations.gpsId, resolved == Locations.gpsId,
      let stored, stored.districtId == current else { return false }
    return distanceKm(stored.lat, stored.lon, lat, lon) < minMoveKm
  }

  /// Kaynağı bilinmeyen eski kurulumlar elle seçilmiş sayılır (RN `getDistrictSource`).
  nonisolated static func decide(currentDistrictId: String?, resolvedDistrictId: String, source: String?, declinedDistrictId: String?) -> Action {
    if currentDistrictId == resolvedDistrictId { return .none }
    if source == "auto" { return .silentUpdate }
    if declinedDistrictId == resolvedDistrictId { return .none }
    return .ask
  }

  /// Kullanıcı elle başka bir ilçe seçti mi? (İlk seçim de sayılır.)
  nonisolated static func isManualChange(previousDistrictId: String?, districtId: String, source: String) -> Bool {
    source == "manual" && previousDistrictId != districtId
  }

  static func resetAfterManualChange() {
    LocalStore.set(nil, for: lastCheckKey)
    LocalStore.set(nil, for: declinedDistrictKey)
  }

  private static var running = false

  static func check() async {
    guard LocalStore.string("trip.origin") == nil else { return }
    guard !DebugLaunch.isIsolated, !running else { return }
    running = true
    defer { running = false }

    let lastCheck = LocalStore.string(lastCheckKey).flatMap(Double.init) ?? 0
    guard Date().timeIntervalSince1970 * 1000 - lastCheck >= checkInterval * 1000 else { return }
    // İzin istemeden yalnız mevcut durum: bu kontrol kullanıcıya görünmez olmalı.
    let service = LocationService.shared
    guard service.hasPermission, let location = await service.currentLocation() else { return }
    // Damga konum GERÇEKTEN alındıktan sonra: alınamazsa bir sonraki açılışta yeniden denenir.
    LocalStore.set(String(Int64(Date().timeIntervalSince1970 * 1000)), for: lastCheckKey)

    // Ham değer: hiç seçilmemişse nil (varsayılan ilçe sayılmaz).
    let currentId = LocalStore.string(Locations.districtIdKey)
    let lat = location.coordinate.latitude
    let lon = location.coordinate.longitude
    guard needsResolve(LocalStore.decode(Resolved.self, lastResolvedKey), lat: lat, lon: lon, currentDistrictId: currentId),
      let found = await service.resolve(location)
    else { return }
    let (state, district) = (found.state, found.district)
    guard LocalStore.string(Locations.districtIdKey) == currentId,
      !keepCity(currentId, district._id, Locations.gpsPoint, lat, lon) else { return }
    LocalStore.encode(Resolved(lat: lat, lon: lon, districtId: district._id), for: lastResolvedKey)

    guard LocalStore.string("trip.origin") == nil else { return }
    switch decide(
      currentDistrictId: currentId, resolvedDistrictId: district._id,
      source: LocalStore.string(Locations.sourceKey), declinedDistrictId: LocalStore.string(declinedDistrictKey)
    ) {
    case .none:
      // İlçe aynı: GPS noktası yerinden oynadıysa yenilenir, artık adıyla bulunuyorsa silinir.
      guard currentId == district._id else { break }
      let stored = Locations.gpsPoint.flatMap { $0.districtId == district._id ? $0 : nil }
      switch pointAction(stored: stored, found: found.gps, source: LocalStore.string(Locations.sourceKey)) {
      case .keep: break
      case .save: Locations.select(stateId: state._id, districtId: district._id, source: LocalStore.string(Locations.sourceKey) ?? "manual", gps: found.gps)
      case .clear: Locations.setGPSPoint(nil, districtId: district._id); LocationChanges.shared.nonce += 1
      }
    case .silentUpdate:
      apply(stateId: state._id, districtId: district._id, source: "auto", gps: found.gps)
      Toast.info(t("location.updatedTitle"), t("location.updatedBody", ["name": Locations.displayName(state.name)]))
    case .ask:
      await waitForNoAlert()
      // Beklerken ilçe değiştiyse öneri eskidi.
      guard LocalStore.string(Locations.districtIdKey) == currentId else { return }
      ask(currentId: currentId, next: state, district: district, gps: found.gps)
    }
  }

  enum PointAction: Equatable { case keep, save, clear }

  /// Aynı ilçede GPS noktası: 25 km'den fazla oynadıysa (ya da otomatik seçimde henüz yoksa) kaydedilir.
  nonisolated static func pointAction(stored: Locations.GPSPoint?, found: PrayerCalc.Coordinates?, source: String?) -> PointAction {
    guard let found else { return stored == nil ? .keep : .clear }
    guard let stored else { return source == "auto" ? .save : .keep }
    return distanceKm(stored.lat, stored.lon, found.lat, found.lon) > minMoveKm ? .save : .keep
  }

  /// Yeni uyarı ekrandakinin yerine geçer: açık soru (ör. bildirim) yanıtlanıp ardından yenisi gelmeyene dek bekler.
  private static func waitForNoAlert() async {
    var quiet = 0
    while quiet < 5, !Task.isCancelled {
      quiet = AlertCenter.shared.current == nil ? quiet + 1 : 0
      try? await Task.sleep(for: .milliseconds(300))
    }
  }

  private static func apply(stateId: String, districtId: String, source: String, gps: PrayerCalc.Coordinates?) {
    Locations.select(stateId: stateId, districtId: districtId, source: source, gps: gps)
    LocalStore.set(nil, for: declinedDistrictKey)
  }

  private static func ask(currentId: String?, next: Locations.State, district: Locations.District, gps: PrayerCalc.Coordinates?) {
    let currentName = (currentId.flatMap { Locations.district($0)?.name } ?? Locations.selectedStateId.flatMap { Locations.state($0)?.name })
      .map(Locations.displayName) ?? t("location.currentFallback")
    let nextName = Locations.displayName(next.name)
    AppAlert.show(.confirm, t("location.changedTitle"), t("location.changedBody", ["current": currentName, "next": nextName]), buttons: [
      .init(text: t("location.keep"), style: .cancel) { LocalStore.set(district._id, for: declinedDistrictKey) },
      .init(text: t("location.update")) {
        apply(stateId: next._id, districtId: district._id, source: "manual", gps: gps)
        Toast.success(t("location.updated"), t("location.updatedBody", ["name": nextName]))
      },
    ])
  }
}
