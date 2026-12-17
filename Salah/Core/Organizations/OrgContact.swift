import Foundation

/// Dernek iletişim bilgileri (`contact`). Bozuk ya da eksik veri boş sayılır. Sözleşme: DERNEK-PLAN.md "İletişim bilgileri".
nonisolated struct OrgContact: Codable, Hashable {
  var address: String?
  var phone: String?
  var whatsapp: String?
  var email: String?
  var website: String?
  var instagram: String?
  var x: String?
  var facebook: String?
  var youtube: String?
  var tiktok: String?
  var telegram: String?
  /// Harita konumu: "enlem,boylam".
  var location: String?

  enum CodingKeys: String, CodingKey {
    case address, phone, whatsapp, email, website, instagram, x, facebook, youtube, tiktok, telegram, location
  }

  init(
    address: String? = nil, phone: String? = nil, whatsapp: String? = nil, email: String? = nil, website: String? = nil,
    instagram: String? = nil, x: String? = nil, facebook: String? = nil, youtube: String? = nil, tiktok: String? = nil,
    telegram: String? = nil, location: String? = nil
  ) {
    self.address = address
    self.phone = phone
    self.whatsapp = whatsapp
    self.email = email
    self.website = website
    self.instagram = instagram
    self.x = x
    self.facebook = facebook
    self.youtube = youtube
    self.tiktok = tiktok
    self.telegram = telegram
    self.location = location
  }

  init(from decoder: Decoder) throws {
    guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
    func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
    address = text(.address)
    phone = text(.phone)
    whatsapp = text(.whatsapp)
    email = text(.email)
    website = text(.website)
    instagram = text(.instagram)
    x = text(.x)
    facebook = text(.facebook)
    youtube = text(.youtube)
    tiktok = text(.tiktok)
    telegram = text(.telegram)
    location = text(.location)
  }
}

enum OrgContactKind: String, CaseIterable {
  case address, phone, whatsapp, email, website, instagram, x, facebook, youtube, tiktok, telegram

  /// Dil dosyası anahtarı (`orgs.contact*`).
  var titleKey: String {
    switch self {
    case .address: "orgs.contactAddress"
    case .phone: "orgs.contactPhone"
    case .whatsapp: "orgs.contactWhatsapp"
    case .email: "orgs.contactEmail"
    case .website: "orgs.contactWebsite"
    case .instagram: "orgs.contactInstagram"
    case .x: "orgs.contactX"
    case .facebook: "orgs.contactFacebook"
    case .youtube: "orgs.contactYoutube"
    case .tiktok: "orgs.contactTiktok"
    case .telegram: "orgs.contactTelegram"
    }
  }

  /// Ionicons simgesi (marka logoları dahil). Telegram logosu pakette yok: en yakın genel simge.
  var icon: String {
    switch self {
    case .address: "location-outline"
    case .phone: "call-outline"
    case .whatsapp: "logo-whatsapp"
    case .email: "mail-outline"
    case .website: "globe-outline"
    case .instagram: "logo-instagram"
    case .x: "logo-x"
    case .facebook: "logo-facebook"
    case .youtube: "logo-youtube"
    case .tiktok: "logo-tiktok"
    case .telegram: "paper-plane-outline"
    }
  }

  /// Sosyal ağ mı (alttaki yuvarlak düğme dizisi).
  var isSocial: Bool {
    switch self {
    case .instagram, .x, .facebook, .youtube, .tiktok, .telegram: true
    default: false
    }
  }
}

struct OrgContactItem: Equatable, Identifiable {
  var kind: OrgContactKind
  /// Görünen metin (kopyalanan da bu).
  var text: String
  var url: URL
  var id: String { kind.rawValue }
}

enum OrgContactLogic {
  /// Adres, telefon, WhatsApp, e-posta, web sitesi, Instagram, X, Facebook, YouTube, TikTok, Telegram sırasıyla; boş alanlar atlanır.
  static func contactItems(_ contact: OrgContact?) -> [OrgContactItem] {
    guard let contact else { return [] }
    var items: [OrgContactItem] = []
    func add(_ kind: OrgContactKind, _ raw: String?, text: (String) -> String = { $0 }, url: (String) -> String?) {
      guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
        let link = url(value).flatMap({ URL(string: $0) })
      else { return }
      items.append(.init(kind: kind, text: text(value), url: link))
    }
    let social: (String) -> String = { "@" + $0 }
    if let coordinate = coordinate(contact.location) {
      // Konum varsa yol tarifi iğneye açılır; adres yoksa da öğe eklenir.
      let address = contact.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if let link = URL(string: "https://www.google.com/maps/search/?api=1&query=" + coordinate) {
        items.append(.init(kind: .address, text: address.isEmpty ? t("orgs.contactDirections") : address, url: link))
      }
    } else {
      add(.address, contact.address) { "https://www.google.com/maps/search/?api=1&query=" + encode($0) }
    }
    add(.phone, contact.phone) { "tel:" + $0 }
    add(.whatsapp, contact.whatsapp) { value in
      let digits = value.filter(\.isASCII).filter(\.isNumber)
      return digits.isEmpty ? nil : "https://wa.me/" + digits
    }
    add(.email, contact.email) { "mailto:" + $0 }
    add(.website, contact.website) { $0 }
    add(.instagram, contact.instagram, text: social) { "https://instagram.com/" + $0 }
    add(.x, contact.x, text: social) { "https://x.com/" + $0 }
    add(.facebook, contact.facebook, text: social) { "https://facebook.com/" + $0 }
    add(.youtube, contact.youtube, text: social) { "https://youtube.com/@" + $0 }
    add(.tiktok, contact.tiktok, text: social) { "https://tiktok.com/@" + $0 }
    add(.telegram, contact.telegram, text: social) { "https://t.me/" + $0 }
    return items
  }

  /// "enlem,boylam" geçerliyse (aralık içinde) "enlem,boylam" döner, değilse nil.
  static func coordinate(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let parts = raw.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2, let lat = Double(parts[0]), let lng = Double(parts[1]),
      abs(lat) <= 90, abs(lng) <= 180
    else { return nil }
    return "\(parts[0]),\(parts[1])"
  }

  private static func encode(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? text
  }
}
