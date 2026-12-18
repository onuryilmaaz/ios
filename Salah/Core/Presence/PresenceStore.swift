import CoreLocation
import Foundation

/// Anonim bölge dağılımı: seçili şehir/ilçe adı ve ilçe merkezinin kaba koordinatı (2 ondalık, ~1 km) `/presence` ile
/// gönderilir (sunucu `presence` özelliğini destekliyorsa). Hesaba bağlanmaz, GPS konumu gönderilmez; kimlik yalnız
/// cihazda üretilen rastgele UUID'dir. Seçili ilçe değişince ve günde en fazla bir kez gönderilir; hata sessizce yutulur.
@MainActor
final class PresenceStore {
  static let shared = PresenceStore()
  private static let idKey = "@salah_install_id_v1"
  private static let sentKey = "@salah_presence_sent_v1"
  private static let geoKey = "@salah_presence_geo_v2"

  private struct Sent: Codable { let day: String; let districtId: String; var version: String? }
  private struct Geo: Codable { let districtId: String; let lat: Double?; let lon: Double? }

  private var running = false

  var installId: String {
    if let id = LocalStore.string(Self.idKey) { return id }
    let id = UUID().uuidString
    LocalStore.set(id, for: Self.idKey)
    return id
  }

  func sync(now: Date = Date()) async {
    guard !running, !DebugLaunch.isIsolated, AppControlStore.shared.supports("presence") else { return }
    running = true
    defer { running = false }
    let districtId = Locations.selectedDistrictId
    guard let stateId = Locations.selectedStateId, let state = Locations.state(stateId) else { return }
    let day = localDateString(now)
    let version = UpdateGate.currentVersion
    if let sent = LocalStore.decode(Sent.self, Self.sentKey), sent.day == day, sent.districtId == districtId, sent.version == version { return }

    let country = Locations.country(state.countryId)
    let city = Locations.displayName(state.name)
    let district = Locations.displayName(Locations.district(districtId)?.name ?? state.name)
    let geo = await coordinates(districtId: districtId, district: district, city: city, countryName: country?.name ?? "")
    var body: [String: JSONValue] = [
      "installId": .string(installId),
      "platform": .string("ios"),
      "country": .string(country?.iso ?? country?.name ?? "Türkiye"),
      "city": .string(city),
      "district": .string(district),
      "districtId": .string(districtId),
      "appVersion": .string(version),
    ]
    if let lat = geo?.lat, let lon = geo?.lon {
      body["lat"] = .number(lat)
      body["lon"] = .number(lon)
    }
    do {
      try await APIClient.shared.send("POST", "/presence", body: .object(body))
      LocalStore.encode(Sent(day: day, districtId: districtId, version: version), for: Self.sentKey)
    } catch {
      // Sessiz: kuyruk yok, sonraki öne gelişte yeniden denenir.
    }
  }

  /// Seçili ülke (ISO, yoksa ad) ve il: bildirim kaydı da aynı değerleri gönderir, panel bölge hedeflemesi eşleşsin diye.
  static var region: (country: String, city: String)? {
    guard let stateId = Locations.selectedStateId, let state = Locations.state(stateId) else { return nil }
    let country = Locations.country(state.countryId)
    return (country?.iso ?? country?.name ?? "Türkiye", Locations.displayName(state.name))
  }

  /// İlçe merkezi (CLGeocoder, ileri kodlama): önce "ilçe, il, ülke", olmazsa "il, ülke"; sonuç ilçe başına
  /// önbelleğe alınır. GPS kullanılmaz.
  private func coordinates(districtId: String, district: String, city: String, countryName: String) async -> (lat: Double, lon: Double)? {
    if let c = LocalStore.decode(Geo.self, Self.geoKey), c.districtId == districtId {
      if let lat = c.lat, let lon = c.lon { return (lat, lon) }
      return nil
    }
    let suffix = countryName.isEmpty ? "" : ", \(countryName)"
    var loc = try? await CLGeocoder().geocodeAddressString("\(district), \(city)\(suffix)").first?.location
    if loc == nil { loc = try? await CLGeocoder().geocodeAddressString("\(city)\(suffix)").first?.location }
    guard let loc else { return nil }
    let r = { (v: Double) in (v * 100).rounded() / 100 }
    let result = (lat: r(loc.coordinate.latitude), lon: r(loc.coordinate.longitude))
    LocalStore.encode(Geo(districtId: districtId, lat: result.lat, lon: result.lon), for: Self.geoKey)
    return result
  }
}
