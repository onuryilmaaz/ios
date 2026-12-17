import Foundation

/// Dernekler: üyelikler, dernek sayfası, davet ve yönetim uçları (`/organizations`). Yalnız çevrimiçi, kaynak sunucu.
/// Sözleşme: DERNEK-PLAN.md.
enum OrgModels {
  struct Summary: Codable, Identifiable, Hashable {
    var id: String
    var slug: String
    var name: String
    var logoUrl: String?
    var color: String
    var city: String?
    var district: String?
    var joinMode: String
    /// Geniş banner (isteğe bağlı; eski yanıtlarda yok). Varsa logonun yerine her yerde banner kullanılır.
    var bannerUrl: String?
    /// Görünüm ayarı (açık/koyu tema için ayrı; null olabilir, bilinmeyen değerler varsayılana düşer).
    var display: OrgDisplay?
    /// İletişim bilgileri (eski yanıtlarda yok; bozuksa boş).
    var contact: OrgContact?
  }
  struct Membership: Codable, Identifiable, Hashable {
    var org: Summary
    var role: String
    var status: String
    var shareLearn: Bool
    var joinedAt: String?
    var id: String { org.id }
    var isActive: Bool { status == "active" }
  }
  struct Announcement: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var body: String
    var startsAt: String?
    var endsAt: String?
  }
  struct Event: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var description: String?
    var startsAt: String
    var place: String?
    var kind: String
  }
  struct Hatim: Codable, Identifiable, Hashable {
    var name: String? = nil
    var id: String
    var inviteCode: String
    var takenJuz: Int
    var completedJuz: Int
    var myPendingJuz: [Int]? = nil
  }
  struct Stats: Codable, Hashable {
    var members: Int
    var todayPrayers: Int?
    var weekPrayers: Int?
  }
  struct Chain: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var kindLabel: String? = nil
    var title: String
    var description: String?
    var goal: Int
    var total: Int
    var myTotal: Int
    var participants: Int
    var closed: Bool
  }
  struct Leader: Codable, Identifiable, Hashable {
    var userId: String
    var name: String?
    var title: String
    var id: String { userId }
  }
  struct DirectoryLeader: Codable, Identifiable, Hashable {
    let id: String
    let name: String?
    let title: String
    var titleLabel: String? = nil
  }
  struct PageSection: Codable, Identifiable, Hashable {
    struct Action: Codable, Hashable { let label: String; let url: String }
    let id: String
    let type: String
    var heading: String? = nil
    var body: String? = nil
    var link: Action? = nil

    static let defaults = ["about", "week", "leadership", "contact", "announcements", "events", "hatims", "chains"]
      .map { Self(id: $0, type: $0) }
  }
  struct Page: Codable, Hashable {
    var membership: Membership
    var announcements: [Announcement]
    var events: [Event]
    var hatims: [Hatim]
    var chains: [Chain]? = nil
    var stats: Stats
    var pendingCount: Int?
    var leadership: [Leader]? = nil
    var leadershipDirectory: [DirectoryLeader]? = nil
    var communityEnabled: Bool? = nil
    /// Sunucunun native üye alanı sürümü (eski sunucuda yok).
    var communityNative: Int? = nil
    var pageSections: [PageSection]? = nil

    var displayedSections: [PageSection] { pageSections ?? PageSection.defaults }
    var feedSections: [PageSection] {
      displayedSections.filter { $0.type != "about" && $0.type != "leadership" }
    }
    var aboutText: String? {
      displayedSections.first { $0.type == "about" }?.body?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var hasAbout: Bool { aboutText?.isEmpty == false || !displayedLeaders.isEmpty }
    var displayedLeaders: [DirectoryLeader] {
      guard displayedSections.contains(where: { $0.type == "leadership" }) else { return [] }
      return leadershipDirectory ?? (leadership ?? []).map { DirectoryLeader(id: $0.id, name: $0.name, title: $0.title) }
    }
  }
  struct PublicInfo: Decodable {
    var name: String
  }
  struct Preview: Codable, Hashable {
    var org: Summary
    var inviteValid: Bool
  }
  struct Member: Codable, Identifiable, Hashable {
    var userId: String
    var name: String?
    var role: String
    var status: String
    var joinedAt: String?
    var shareLearn: Bool?
    var id: String { userId }
  }
  struct Invite: Codable, Identifiable, Hashable {
    var code: String
    var role: String
    var expiresAt: String?
    var maxUses: Int?
    var usedCount: Int
    var revoked: Bool
    var id: String { code }
  }
  struct Learner: Codable, Identifiable, Hashable {
    var userId: String
    var name: String?
    var completedLessons: Int
    var lastStudiedAt: String?
    var id: String { userId }
  }
}

@MainActor
enum OrganizationAPI {
  private struct Envelope<T: Decodable>: Decodable { let data: T? }
  struct Empty: Error {}

  /// Ekran ve giriş noktaları yalnız bu doğruysa görünür (uzak ayar modülü `organizations`).
  static var available: Bool {
    AppControlStore.shared.supports("organizations") && AppControlStore.shared.isOn("organizations")
  }

  private static func value<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
    guard let data = try await APIClient.shared.get(path, as: Envelope<T>.self).data else { throw Empty() }
    return data
  }

  private static func value<T: Decodable>(_ method: String, _ path: String, body: JSONValue? = nil, as type: T.Type = T.self) async throws -> T {
    let raw = try await APIClient.shared.send(method, path, body: body)
    guard let data = try JSONDecoder().decode(Envelope<T>.self, from: raw).data else { throw Empty() }
    return data
  }

  static func list() async throws -> [OrgModels.Membership] {
    try await value("/organizations")
  }

  static func publicInfo(slug: String) async throws -> OrgModels.PublicInfo {
    try await value("/organizations/public/\(slug)")
  }

  static func preview(code: String?, slug: String?) async throws -> OrgModels.Preview {
    var query: [String] = []
    if let code, !code.isEmpty { query.append("code=\(code)") }
    if let slug { query.append("slug=\(slug)") }
    return try await value("/organizations/preview?\(query.joined(separator: "&"))")
  }

  static func join(code: String) async throws -> OrgModels.Membership {
    try await value("POST", "/organizations/join", body: ["code": .string(code)])
  }

  static func page(_ id: String, eventId: UUID? = nil, announcementId: UUID? = nil) async throws -> OrgModels.Page {
    let query = eventId.map { "?eventId=\($0.uuidString.lowercased())" }
      ?? announcementId.map { "?announcementId=\($0.uuidString.lowercased())" } ?? ""
    return try await value("/organizations/\(id)\(query)")
  }

  static func setShareLearn(_ id: String, _ on: Bool) async throws -> OrgModels.Membership {
    try await value("PATCH", "/organizations/\(id)/me", body: ["shareLearn": .bool(on)])
  }

  static func leave(_ id: String) async throws {
    try await APIClient.shared.send("DELETE", "/organizations/\(id)/members/me")
  }

  // MARK: Yönetim

  static func members(_ id: String, status: String) async throws -> [OrgModels.Member] {
    try await value("/organizations/\(id)/members?status=\(status)")
  }

  static func approve(_ id: String, userId: String) async throws {
    try await APIClient.shared.send("POST", "/organizations/\(id)/members/\(userId)/approve")
  }

  static func removeMember(_ id: String, userId: String) async throws {
    try await APIClient.shared.send("DELETE", "/organizations/\(id)/members/\(userId)")
  }

  static func invites(_ id: String) async throws -> [OrgModels.Invite] {
    try await value("/organizations/\(id)/invites")
  }

  static func createInvite(_ id: String, role: String, expiresInDays: Int) async throws -> OrgModels.Invite {
    try await value("POST", "/organizations/\(id)/invites", body: ["role": .string(role), "expiresInDays": .number(Double(expiresInDays))])
  }

  static func revokeInvite(_ id: String, code: String) async throws {
    try await APIClient.shared.send("DELETE", "/organizations/\(id)/invites/\(code)")
  }

  static func createHatim(_ id: String) async throws -> OrgModels.Hatim {
    try await value("POST", "/organizations/\(id)/hatims")
  }

  static func contribute(_ org: String, to chain: String, amount: Int, operation: UUID) async throws -> OrgModels.Chain {
    try await value("PUT", "/organizations/\(org)/chains/\(chain)/contributions", body: [
      "operationId": .string(operation.uuidString), "amount": .number(Double(amount)),
    ])
  }

  static func learners(_ id: String) async throws -> [OrgModels.Learner] {
    try await value("/organizations/\(id)/learners")
  }

  /// Sunucu hata kodu → kullanıcı metni.
  static func errorText(_ error: Error) -> String {
    var body = ""
    if case .http(_, let data)? = error as? APIError { body = String(decoding: data, as: UTF8.self) }
    let known = ["invalid_code": "invalidCode", "org_suspended": "suspended", "already_member": "alreadyMember", "already_in_org": "alreadyInOrg",
      "not_found": "notFound", "forbidden": "forbidden", "owner_cannot_leave": "ownerCannotLeave"]
    for (code, key) in known where body.contains(code) { return t("orgs.error.\(key)") }
    return t("orgs.error.failed")
  }
}

/// Saf mantık: rol yetkisi, renk seçimi, bağlantı ayrıştırma, konum eşleme.
enum OrgLogic {
  static let codeAlphabet = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
  static let linkHosts = ["salah-app.com", "www.salah-app.com"]

  /// Davet kodları, bekleyen üyeler (owner ve admin).
  static func canManage(_ role: String) -> Bool { role == "owner" || role == "admin" }
  /// Dernek hatmi başlatma (owner, admin, hoca).
  static func canCreateHatim(_ role: String) -> Bool { role == "teacher" || canManage(role) }
  /// Öğrencilerim listesi (hoca, owner, admin).
  static func canSeeLearners(_ role: String) -> Bool { role == "teacher" || canManage(role) }
  /// Owner dernekten ayrılamaz.
  static func canLeave(_ role: String) -> Bool { role != "owner" }

  /// Derneğin rengi yalnız dört hazır renkten biri olabilir.
  static func color(_ raw: String) -> AppColor? {
    AppColor(rawValue: raw).flatMap { AppColor.presets.contains($0) ? $0 : nil }
  }

  /// Ramazan kuralı önce; sonra (dernek görünümü açıksa) derneğin rengi; yoksa kullanıcının seçimi.
  static func effectiveColor(choice: AppColor, org: AppColor?, viewOn: Bool, ramadan: AppColor?) -> AppColor {
    ramadan ?? (viewOn ? org : nil) ?? choice
  }

  /// Tek üyelik: bir hesap yalnız bir derneğe üye olabilir (bekleyen dahil). Listede birden fazla gelirse aktif olan öne geçer.
  static func current(_ list: [OrgModels.Membership]) -> OrgModels.Membership? {
    list.first { $0.isActive } ?? list.first
  }

  /// Ana sayfa logosu, widget ve paylaşım kartları yalnız aktif üyelikte kullanılır (bekleyen üyelikte yok).
  static func active(_ list: [OrgModels.Membership]) -> OrgModels.Membership? {
    current(list).flatMap { $0.isActive ? $0 : nil }
  }

  /// Katılma: zaten üyeliği (bekleyen dahil) olan kullanıcı ikinci derneğe katılamaz.
  static func canJoin(_ list: [OrgModels.Membership]) -> Bool { list.isEmpty }

  struct ActivityTarget: Hashable {
    enum Kind: String, Hashable { case event, hatim, chain, announcement }
    let kind: Kind
    let id: UUID

    var key: String { id.uuidString.lowercased() }
    var eventId: UUID? { kind == .event ? id : nil }
    var announcementId: UUID? { kind == .announcement ? id : nil }

    static func parse(_ parts: [String]) -> (String, ActivityTarget)? {
      guard parts.count == 3, let org = UUID(uuidString: parts[0]),
            let kind = Kind(rawValue: parts[1]), let id = UUID(uuidString: parts[2]) else { return nil }
      return (org.uuidString.lowercased(), ActivityTarget(kind: kind, id: id))
    }
  }

  struct Link: Equatable {
    var slug: String?
    var code: String?
  }

  /// 8 karakterli geçerli kod (büyük harf), değilse nil.
  static func normalizedCode(_ text: String) -> String? {
    let clean = String(text.uppercased().filter { $0.isLetter || $0.isNumber })
    return clean.count == 8 && clean.allSatisfy { codeAlphabet.contains($0) } ? clean : nil
  }

  static func inviteLink(slug: String, code: String) -> String {
    "https://salah-app.com/d/\(slug)?c=\(code)"
  }

  /// `https://salah-app.com/d/<slug>?c=<KOD>` bağlantısı ya da yalın kod (QR içeriği).
  static func parse(_ text: String) -> Link? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
      return parse(url: url)
    }
    return normalizedCode(trimmed).map { Link(slug: nil, code: $0) }
  }

  static func parse(url: URL) -> Link? {
    guard let host = url.host?.lowercased() else { return nil }
    let path = url.pathComponents.filter { $0 != "/" }
    let parts: [String]
    switch url.scheme?.lowercased() {
    case "https" where linkHosts.contains(host): parts = path
    case "salah" where host == "d": parts = [host] + path
    default: return nil
    }
    guard parts.count == 2, parts[0] == "d" else { return nil }
    let slug = parts[1].lowercased()
    guard slug.count >= 3, slug.count <= 40, slug.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
    let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "c" }?.value.flatMap(normalizedCode)
    return Link(slug: slug, code: code)
  }

  /// Derneğin il ve ilçesinin vakit konumundaki karşılığı. İlçe bulunamazsa ilin merkezi.
  @MainActor
  static func location(city: String?, district: String?) -> (stateId: String, districtId: String)? {
    guard let city, !city.trimmingCharacters(in: .whitespaces).isEmpty, let state = Locations.state(matching: city) else { return nil }
    let list = Locations.districts(ofState: state._id)
    if let district, !district.isEmpty {
      let key = Locations.foldKey(district)
      if let match = list.first(where: { Locations.foldKey($0.name) == key }) { return (state._id, match._id) }
    }
    return Locations.defaultDistrict(ofState: state._id).map { (state._id, $0._id) }
  }

  /// ISO tarih metni → Date.
  static func date(_ text: String?) -> Date? { text.flatMap(AppControlLogic.date) }
}
