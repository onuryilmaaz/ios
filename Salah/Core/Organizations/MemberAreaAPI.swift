import Foundation
import Observation

/// Native üye alanı: tipli içerik sözleşmesi (sürüm 1) ve uçlar. Sözleşme: .orkestra/uye-alani-native.md.
/// Çözümleme toleranslıdır: eksik alan varsayılana düşer, bozuk eleman atlanır, bilinmeyen kart/işlem/bağlantı türü yok sayılır.
enum MemberArea {
  /// Tek elemanın çözülememesi listeyi düşürmesin.
  struct Failable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
  }

  enum Card: String {
    case event, activity, progress, poll, form, dues, certificate, gallery, notice, welcome, text
    /// Bilinmeyen kart türü metin kartı gibi gösterilir.
    init(raw: String?) { self = raw.flatMap(Card.init(rawValue:)) ?? .text }
  }

  enum Action: String {
    case join, leave, vote, contribute, answer, acknowledge, reportPayment, dismissWelcome
  }

  enum LinkType: String {
    case image, video, live, document, map, web
    init(raw: String?) { self = raw.flatMap(LinkType.init(rawValue:)) ?? .web }
  }

  struct Link: Decodable, Hashable, Identifiable {
    var url: String
    var type: LinkType
    var label: String
    var id: String { url }

    enum CodingKeys: String, CodingKey { case url, type, label }
    init(url: String, type: LinkType = .web, label: String = "") {
      self.url = url
      self.type = type
      self.label = label
    }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      url = try c.decode(String.self, forKey: .url)
      type = LinkType(raw: try? c.decodeIfPresent(String.self, forKey: .type))
      label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
    }
  }

  struct Mine: Decodable, Hashable {
    var answer: String?
    var position: Int?
    var attended: Bool?
    var waitlist: Int?

    enum CodingKeys: String, CodingKey { case answer, position, attended, waitlist }
    init(answer: String? = nil, position: Int? = nil, attended: Bool? = nil, waitlist: Int? = nil) {
      self.answer = answer
      self.position = position
      self.attended = attended
      self.waitlist = waitlist
    }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      answer = try? c.decodeIfPresent(String.self, forKey: .answer)
      position = try? c.decodeIfPresent(Int.self, forKey: .position)
      attended = try? c.decodeIfPresent(Bool.self, forKey: .attended)
      waitlist = try? c.decodeIfPresent(Int.self, forKey: .waitlist)
    }
  }

  struct Item: Decodable, Hashable, Identifiable {
    var id: String
    var kind: String = ""
    var card: Card = .text
    var title: String = ""
    var body: String = ""
    var pinned = false
    var start: String?
    var end: String?
    var when: String?
    var place: String?
    var teacher: String?
    /// Oluşturulma zamanı (ISO); sunucu eski ise yok.
    var created: String?
    var links: [Link] = []
    var options: [String] = []
    var anonymous = false
    var capacity: Int?
    var goal: Double?
    var progress: Double = 0
    /// İlerleme çubuğu değeri (sunucu: progress + contributed); eski yanıtta yok.
    var value: Double?
    var count: Int?
    var waiting: Int?
    var contributed: Double = 0
    var totals: [Int]?
    var closed = false
    var full = false
    var mine = Mine()
    var actions: [Action] = []

    enum CodingKeys: String, CodingKey {
      case id, kind, card, title, body, pinned, start, end, when, place, teacher, created, links, options, anonymous
      case capacity, goal, progress, value, count, waiting, contributed, totals, closed, full, mine, actions
    }

    init(id: String) { self.id = id }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      func opt<T: Decodable>(_ key: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil }
      kind = opt(.kind) ?? ""
      card = Card(raw: opt(.card))
      title = opt(.title) ?? ""
      body = opt(.body) ?? ""
      pinned = opt(.pinned) ?? false
      start = opt(.start)
      end = opt(.end)
      when = opt(.when)
      place = opt(.place)
      teacher = opt(.teacher)
      created = opt(.created)
      links = ((opt(.links) as [Failable<Link>]?) ?? []).compactMap(\.value)
      options = opt(.options) ?? []
      anonymous = opt(.anonymous) ?? false
      capacity = opt(.capacity)
      goal = opt(.goal)
      progress = opt(.progress) ?? 0
      value = opt(.value)
      count = opt(.count)
      waiting = opt(.waiting)
      contributed = opt(.contributed) ?? 0
      totals = opt(.totals)
      closed = opt(.closed) ?? false
      full = opt(.full) ?? false
      mine = opt(.mine) ?? Mine()
      // Bilinmeyen işlem değerleri yok sayılır.
      let rawActions: [String] = opt(.actions) ?? []
      actions = rawActions.compactMap(Action.init(rawValue:))
    }
  }

  struct Notice: Decodable, Hashable, Identifiable {
    var id: String
    var title: String = ""
    var body: String = ""
    var startsAt: String?
    var endsAt: String?
    var read = false

    enum CodingKeys: String, CodingKey { case id, title, body, startsAt, endsAt, read }
    init(id: String) { self.id = id }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
      body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
      startsAt = (try? c.decodeIfPresent(String.self, forKey: .startsAt)) ?? nil
      endsAt = (try? c.decodeIfPresent(String.self, forKey: .endsAt)) ?? nil
      read = (try? c.decodeIfPresent(Bool.self, forKey: .read)) ?? false
    }
  }

  struct Message: Decodable, Hashable, Identifiable {
    var id: String
    var body: String = ""
    var prayer = false
    var approved = false
    var date: String?
    var author: String?

    enum CodingKeys: String, CodingKey { case id, body, prayer, approved, date, author }
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      id = try c.decode(String.self, forKey: .id)
      body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
      prayer = (try? c.decodeIfPresent(Bool.self, forKey: .prayer)) ?? false
      approved = (try? c.decodeIfPresent(Bool.self, forKey: .approved)) ?? false
      date = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? nil
      author = (try? c.decodeIfPresent(String.self, forKey: .author)) ?? nil
    }
  }

  struct Profile: Decodable, Hashable {
    var name: String = ""
    var organization: String = ""
    var card: String = ""
    var joined: String?
    var welcomed = false
    var muted: [String] = []
    var city: String?
    var district: String?
    var logo: String?

    enum CodingKeys: String, CodingKey { case name, organization, card, joined, welcomed, muted, city, district, logo }
    init() {}
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      func opt<T: Decodable>(_ key: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil }
      name = opt(.name) ?? ""
      organization = opt(.organization) ?? ""
      card = opt(.card) ?? ""
      joined = opt(.joined)
      welcomed = opt(.welcomed) ?? false
      muted = opt(.muted) ?? []
      city = opt(.city)
      district = opt(.district)
      logo = opt(.logo)
    }
  }

  struct Area: Decodable, Hashable {
    var version = 1
    var profile = Profile()
    var announcements = true
    var events = true
    var categories: [String] = []
    var featured: [String] = []
    var items: [Item] = []
    var notices: [Notice] = []
    var messages: [Message] = []

    enum CodingKeys: String, CodingKey { case version, profile, sections, categories, featured, items, notices, messages }
    struct Sections: Decodable {
      var events: Bool?
      var announcements: Bool?
    }

    init() {}
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      func opt<T: Decodable>(_ key: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil }
      version = opt(.version) ?? 1
      profile = opt(.profile) ?? Profile()
      let sections: Sections? = opt(.sections)
      events = sections?.events ?? true
      announcements = sections?.announcements ?? true
      categories = opt(.categories) ?? []
      featured = opt(.featured) ?? []
      items = ((opt(.items) as [Failable<Item>]?) ?? []).compactMap(\.value)
      notices = ((opt(.notices) as [Failable<Notice>]?) ?? []).compactMap(\.value)
      messages = ((opt(.messages) as [Failable<Message>]?) ?? []).compactMap(\.value)
    }

    func item(_ id: String) -> Item? { items.first { $0.id == id } }
    /// Dernek sayfasında gösterilecek kartlar, sunucu sırasıyla; bulunamayan kimlik atlanır.
    var featuredItems: [Item] { featured.compactMap(item) }
  }

  /// İşlem komutları (web üye alanı `memberCommand` ile aynı).
  enum Command {
    case reply(id: String, answer: String?)
    case welcome
    case read(id: String)
    case preferences(muted: [String])
    case message(body: String, anonymous: Bool, prayer: Bool)

    var json: JSONValue {
      switch self {
      case .reply(let id, let answer): ["action": .string("reply"), "id": .string(id), "answer": answer.map(JSONValue.string) ?? .null]
      case .welcome: ["action": .string("welcome")]
      case .read(let id): ["action": .string("read"), "id": .string(id)]
      case .preferences(let muted): ["action": .string("preferences"), "muted": .array(muted.map(JSONValue.string))]
      case .message(let body, let anonymous, let prayer):
        ["action": .string("message"), "body": .string(body), "anonymous": .bool(anonymous), "prayer": .bool(prayer)]
      }
    }
  }
}

/// Saf mantık: yetenek kontrolü, filtre, katılım durumu, tarih ve bağlantı yardımcıları.
enum MemberAreaLogic {
  /// Eski sunucuda `communityNative` yok: native kapalı, WebView yolu kalır.
  static func nativeEnabled(_ communityNative: Int?) -> Bool { (communityNative ?? 0) >= 1 }

  enum Filter: String, CaseIterable, Identifiable {
    case all, events, mine, polls, goals, notices, media
    var id: String { rawValue }
    var titleKey: String { "member.filter.\(rawValue)" }
  }

  static func matches(_ item: MemberArea.Item, _ filter: Filter) -> Bool {
    switch filter {
    case .all: true
    case .events: item.card == .event || item.card == .activity
    case .mine: item.mine.answer != nil || [.dues, .certificate, .form].contains(item.card)
    case .polls: item.card == .poll
    case .goals: item.card == .progress
    case .notices: item.card == .notice
    case .media: item.card == .gallery || !item.links.isEmpty
    }
  }

  /// Panel sırası korunur; istemci yeniden sıralamaz.
  static func filtered(_ items: [MemberArea.Item], _ filter: Filter) -> [MemberArea.Item] {
    items.filter { matches($0, filter) }
  }

  /// Süzgeçte gösterilecek klasik duyurular (arşiv): yalnız Tümü ve Duyurular.
  static func showsClassicNotices(_ filter: Filter) -> Bool { filter == .all || filter == .notices }

  enum Participation: Equatable {
    case waitlist(Int)
    case approved
    case joined
  }

  /// Katılım durumu: yedek sırası önce (`mine.waitlist`, yoksa `mine.position`), sonra onay, sonra katılıyor.
  static func participation(_ item: MemberArea.Item) -> Participation? {
    guard item.mine.answer != nil else { return nil }
    if let n = item.mine.waitlist, n > 0 { return .waitlist(n) }
    return item.mine.attended == true ? .approved : .joined
  }

  static func joinTitleKey(_ item: MemberArea.Item) -> String {
    if item.full { return "member.joinWaitlist" }
    if item.card == .activity && item.kind == "volunteer" { return "member.volunteer" }
    return "member.join"
  }

  static func counterText(_ item: MemberArea.Item) -> String? {
    guard let count = item.count else { return nil }
    var text = item.capacity.map { t("member.capacity", ["count": count, "capacity": $0]) } ?? participantsText(count)
    if let waiting = item.waiting, waiting > 0 { text += " · " + t("member.waiting", ["n": waiting]) }
    return text
  }

  /// Uygulama i18n'i çoğul eki desteklemiyor: n == 1 için ayrı `*One` anahtarları.
  static func participantsText(_ n: Int) -> String { t(n == 1 ? "member.participantsOne" : "member.participants", ["count": n]) }
  static func daysLeftText(_ n: Int) -> String { t(n == 1 ? "member.daysLeftOne" : "member.daysLeft", ["n": n]) }
  static func votesText(_ n: Int) -> String { t(n == 1 ? "member.votesOne" : "member.votes", ["n": n]) }

  /// Arapça-Hint (٠-٩) ve Doğu Arapça-Hint (۰-۹) rakamlarını Latin rakama çevirir.
  static func latinDigits(_ text: String) -> String {
    String(text.unicodeScalars.map { scalar -> Character in
      switch scalar.value {
      case 0x0660...0x0669: Character(UnicodeScalar(scalar.value - 0x0660 + 0x30)!)
      case 0x06F0...0x06F9: Character(UnicodeScalar(scalar.value - 0x06F0 + 0x30)!)
      default: Character(scalar)
      }
    })
  }

  /// Katkı alanı ön değeri: yalnız kullanıcının kendi katkısı (grubun toplamı değil).
  static func contributionPrefill(_ item: MemberArea.Item) -> String {
    item.mine.answer.flatMap { Int(latinDigits($0)) }.map(String.init) ?? ""
  }

  enum Dues: Equatable { case none, reported, verified }
  static func dues(_ item: MemberArea.Item) -> Dues {
    guard item.mine.answer != nil else { return .none }
    return item.mine.attended == true ? .verified : .reported
  }

  /// Çubuk değeri: `value`; yoksa progress + contributed.
  static func progressValue(_ item: MemberArea.Item) -> Double {
    item.value ?? (item.progress + item.contributed)
  }

  static func progressFraction(_ item: MemberArea.Item) -> Double? {
    guard let goal = item.goal, goal > 0 else { return nil }
    return min(1, max(0, progressValue(item) / goal))
  }

  static func contributeKey(_ item: MemberArea.Item) -> String {
    item.kind == "reading" ? "member.contributeReading" : "member.contributeGoal"
  }

  /// Katkı girişi: 0..goal tamsayı; geçersizse nil.
  static func contribution(_ text: String, goal: Double?) -> Int? {
    guard let value = Int(latinDigits(text).trimmingCharacters(in: .whitespaces)), value >= 0 else { return nil }
    if let goal, Double(value) > goal { return nil }
    return value
  }

  static func pollFraction(_ item: MemberArea.Item, index: Int) -> Double? {
    guard let totals = item.totals, index < totals.count else { return nil }
    let sum = totals.reduce(0, +)
    return sum > 0 ? Double(totals[index]) / Double(sum) : 0
  }

  /// Geri sayım: 0 bugün, n gelecek gün; geçmişse nil.
  static func daysLeft(_ item: MemberArea.Item, now: Date = Date(), calendar: Calendar = PrayerZone.deviceCalendar) -> Int? {
    if item.closed { return nil }
    if let end = OrgLogic.date(item.end), end < now { return nil }
    guard let date = OrgLogic.date(item.when) ?? OrgLogic.date(item.start) else { return nil }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? -1
    return days >= 0 ? days : nil
  }

  /// Yalnız https bağlantıları açılır.
  static func safeURL(_ text: String) -> URL? {
    guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      url.scheme?.lowercased() == "https", url.host != nil else { return nil }
    return url
  }

  static func mapURL(_ place: String) -> URL? {
    guard let query = place.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
    return URL(string: "maps://?q=\(query)")
  }

  static let categoryKeys = ["notice", "manual", "reminder", "community"]

  /// Açık = muted'da değil.
  static func toggled(_ muted: [String], key: String, on: Bool) -> [String] {
    var set = muted.filter { $0 != key }
    if !on { set.append(key) }
    return categoryKeys.filter(set.contains) + set.filter { !categoryKeys.contains($0) }
  }

  /// Kart no: ilk 8 karakter büyük harf.
  static func shortCard(_ card: String) -> String { String(card.prefix(8)).uppercased() }

  static func validMessage(_ text: String) -> Bool {
    (3...1200).contains(text.trimmingCharacters(in: .whitespacesAndNewlines).count)
  }

  static func validAnswer(_ text: String) -> Bool {
    (1...1500).contains(text.trimmingCharacters(in: .whitespacesAndNewlines).count)
  }

  /// Duyuru ekranı satırı: klasik duyuru ya da `notice` kartı.
  struct NoticeRow: Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    let date: String?
    let unread: Bool
    let classic: Bool
  }

  static func noticeRows(_ area: MemberArea.Area) -> [NoticeRow] {
    let classic = area.notices.map { NoticeRow(id: $0.id, title: $0.title, body: $0.body, date: $0.startsAt, unread: !$0.read, classic: true) }
    let cards = area.items.filter { $0.card == .notice }.map {
      NoticeRow(id: $0.id, title: $0.title, body: $0.body, date: $0.start ?? $0.when ?? $0.created, unread: $0.mine.answer == nil, classic: false)
    }
    return (classic + cards).sorted { (OrgLogic.date($0.date) ?? .distantPast) > (OrgLogic.date($1.date) ?? .distantPast) }
  }
}

@MainActor
enum MemberAreaAPI {
  private struct Envelope: Decodable { let data: MemberArea.Area? }

  static func fetch(_ org: String) async throws -> MemberArea.Area {
    let raw = try await APIClient.shared.send("GET", "/organizations/\(org)/community/native")
    return try decode(raw)
  }

  static func send(_ org: String, _ command: MemberArea.Command) async throws -> MemberArea.Area {
    let raw = try await APIClient.shared.send("POST", "/organizations/\(org)/community/native", body: command.json, timeout: 15)
    return try decode(raw)
  }

  private static func decode(_ raw: Data) throws -> MemberArea.Area {
    guard let area = try JSONDecoder().decode(Envelope.self, from: raw).data else { throw OrganizationAPI.Empty() }
    return area
  }
}

/// Dernek başına paylaşılan üye alanı durumu: dernek sayfası, liste ve detay aynı veriyi gösterir.
@MainActor
@Observable
final class MemberAreaStore {
  private static var cache: [String: MemberAreaStore] = [:]
  /// Önbellek kullanıcıya bağlıdır: oturum değişince başka kullanıcının verisi görünmez.
  static func shared(_ org: String) -> MemberAreaStore {
    let key = (AuthStore.shared.user?.id ?? "") + "|" + org
    if let store = cache[key] { return store }
    let store = MemberAreaStore(org: org)
    cache[key] = store
    return store
  }
  /// Çıkışta tüm üye alanı verisini siler.
  static func clearAll() { cache.removeAll() }

  let org: String
  var area: MemberArea.Area?
  var loading = false
  var failed = false
  /// 404: üyelik yok, blok gizlenir.
  var hidden = false
  private(set) var busy: Set<String> = []
  /// Sıra dışı yanıtlar: yalnız en son başlatılan komut, ve komutla çakışmayan yükleme uygulanır.
  @ObservationIgnored private var commandSeq = 0
  @ObservationIgnored private var commandsInFlight = 0
  @ObservationIgnored private var mutationEpoch = 0

  private init(org: String) { self.org = org }

  func isBusy(_ key: String) -> Bool { busy.contains(key) }

  /// `userInitiated`: kullanıcı çekip yeniledi; veri varken başarısız olursa uyarı gösterilir.
  func load(userInitiated: Bool = false) async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    let epoch = mutationEpoch
    do {
      let result = try await MemberAreaAPI.fetch(org)
      if Task.isCancelled { return }
      // Yükleme sürerken bir komut başladı ya da bitti: komutun yanıtı daha günceldir.
      guard epoch == mutationEpoch, commandsInFlight == 0 else { return }
      area = result
      failed = false
      hidden = false
    } catch {
      if Task.isCancelled || error is CancellationError { return }
      if (error as? APIError)?.status == 404 {
        hidden = true
        area = nil
        failed = false
      } else if area == nil {
        failed = true
      } else if userInitiated {
        Toast.error(t("member.error"))
      }
    }
  }

  /// Komutu gönderir. Aynı anahtar meşgulken ikinci çağrı yok sayılır. Başarıda yanıttaki alan state'i değiştirir.
  @discardableResult
  func run(_ command: MemberArea.Command, key: String, silent: Bool = false) async -> Bool {
    guard !busy.contains(key) else { return false }
    busy.insert(key)
    commandSeq += 1
    let seq = commandSeq
    commandsInFlight += 1
    mutationEpoch += 1
    var finished = false
    func finish() {
      guard !finished else { return }
      finished = true
      busy.remove(key)
      commandsInFlight -= 1
      mutationEpoch += 1
    }
    defer { finish() }
    do {
      let result = try await MemberAreaAPI.send(org, command)
      // Daha yeni bir komut başladıysa onun yanıtı geçerlidir.
      if seq == commandSeq {
        area = result
        hidden = false
      }
      if !silent { Haptics.notify(.success) }
      return true
    } catch {
      if silent { return false }
      Haptics.notify(.error)
      if (error as? APIError)?.status == 404 {
        hidden = true
      } else {
        AppAlert.error(t("common.error"), t("member.actionError"))
        finish()
        await load()
      }
      return false
    }
  }
}
