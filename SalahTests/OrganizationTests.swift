import Foundation
import Testing
@testable import Salah

/// Dernekler: rol yetkisi, renk seçimi, bağlantı ayrıştırma, konum eşleme, model çözümleme.
@MainActor
struct OrganizationTests {
  func membership(role: String = "member", status: String = "active", showcase: Bool = false, color: String = "navy") -> OrgModels.Membership {
    .init(
      org: .init(id: "o1", slug: "yildiz", name: "Yıldız Derneği", logoUrl: nil, color: color, city: "Kocaeli", district: "Gebze", joinMode: "open"),
      role: role, status: status, isShowcase: showcase, shareLearn: false, joinedAt: nil)
  }

  @Test func rolePermissions() {
    #expect(OrgLogic.canManage("owner") && OrgLogic.canManage("admin"))
    #expect(!OrgLogic.canManage("teacher") && !OrgLogic.canManage("member"))
    #expect(OrgLogic.canSeeLearners("teacher") && OrgLogic.canSeeLearners("owner") && OrgLogic.canSeeLearners("admin"))
    #expect(!OrgLogic.canSeeLearners("member"))
    #expect(OrgLogic.canCreateHatim("teacher") && OrgLogic.canCreateHatim("owner") && OrgLogic.canCreateHatim("admin"))
    #expect(!OrgLogic.canCreateHatim("member"))
    #expect(!OrgLogic.canLeave("owner") && OrgLogic.canLeave("member"))
  }

  @Test func colorChoice() {
    #expect(OrgLogic.color("burgundy") == .burgundy)
    #expect(OrgLogic.color("custom") == nil)
    #expect(OrgLogic.color("red") == nil)
    // Görünüm kapalı: kullanıcının seçimi. Açık: vitrin rengi. Ramazan her ikisinden önce.
    #expect(OrgLogic.effectiveColor(choice: .forest, showcase: .navy, viewOn: false, ramadan: nil) == .forest)
    #expect(OrgLogic.effectiveColor(choice: .forest, showcase: .navy, viewOn: true, ramadan: nil) == .navy)
    #expect(OrgLogic.effectiveColor(choice: .forest, showcase: .navy, viewOn: true, ramadan: .burgundy) == .burgundy)
    #expect(OrgLogic.effectiveColor(choice: .custom, showcase: nil, viewOn: true, ramadan: nil) == .custom)
  }

  @Test func showcasePicksFlaggedActive() {
    var a = membership(showcase: false), b = membership(showcase: true)
    a.org.id = "a"
    b.org.id = "b"
    #expect(OrgLogic.showcase([a, b])?.id == "b")
    #expect(OrgLogic.showcase([a])?.id == "a")
    var pending = membership(status: "pending", showcase: true)
    pending.org.id = "p"
    #expect(OrgLogic.showcase([pending]) == nil)
    #expect(OrgLogic.showcase([]) == nil)
  }

  @Test func parsesLinksAndCodes() {
    #expect(OrgLogic.parse("https://salah-app.com/d/yildiz?c=k7m2qpxa") == .init(slug: "yildiz", code: "K7M2QPXA"))
    #expect(OrgLogic.parse("https://salah-app.com/d/yildiz") == .init(slug: "yildiz", code: nil))
    #expect(OrgLogic.parse("https://www.salah-app.com/d/yildiz-2?c=BADCODE0") == .init(slug: "yildiz-2", code: nil))
    #expect(OrgLogic.parse("k7m2qpxa") == .init(slug: nil, code: "K7M2QPXA"))
    #expect(OrgLogic.parse("  K7M2-QPXA ") == .init(slug: nil, code: "K7M2QPXA"))
    #expect(OrgLogic.parse("https://example.com/d/yildiz?c=K7M2QPXA") == nil)
    #expect(OrgLogic.parse("https://salah-app.com/legal") == nil)
    #expect(OrgLogic.parse("http://salah-app.com/d/yildiz") == nil || OrgLogic.parse("http://salah-app.com/d/yildiz")?.slug == nil)
    #expect(OrgLogic.parse("hello") == nil)
    #expect(OrgLogic.inviteLink(slug: "yildiz", code: "K7M2QPXA") == "https://salah-app.com/d/yildiz?c=K7M2QPXA")
  }

  @Test func universalLinkRoutesToOrganizations() {
    let store = OrganizationStore.shared
    store.pendingLink = nil
    #expect(AppLinks.target(for: URL(string: "https://salah-app.com/d/yildiz?c=K7M2QPXA")!) == .home(.organizations))
    #expect(store.pendingLink == .init(slug: "yildiz", code: "K7M2QPXA"))
    store.pendingLink = nil
    #expect(AppLinks.target(for: URL(string: "https://salah-app.com/legal")!) == nil)
  }

  @Test func locationMatchesProvinceAndDistrict() throws {
    let match = try #require(OrgLogic.location(city: "Kocaeli", district: "Gebze"))
    #expect(Locations.state(match.stateId) != nil)
    #expect(Locations.district(match.districtId)?.state_id == match.stateId)
    #expect(Locations.foldKey(Locations.district(match.districtId)?.name ?? "") == "GEBZE")
    // İlçe bilinmiyorsa ilin merkezi.
    let center = try #require(OrgLogic.location(city: "Kocaeli", district: "Yok"))
    #expect(center.stateId == match.stateId)
    #expect(OrgLogic.location(city: nil, district: "Gebze") == nil)
    #expect(OrgLogic.location(city: "Atlantis", district: nil) == nil)
  }

  @Test func decodesContractPayloads() throws {
    let json = """
      {"membership":{"org":{"id":"o1","slug":"yildiz","name":"Yıldız","logoUrl":null,"color":"navy","city":null,"district":null,"joinMode":"approval"},
      "role":"admin","status":"active","isShowcase":true,"shareLearn":false,"joinedAt":"2026-12-07T10:00:00.000Z"},
      "announcements":[{"id":"a","title":"T","body":"B","startsAt":"2026-12-07T10:00:00.000Z","endsAt":null}],
      "events":[{"id":"e","title":"Sohbet","description":null,"startsAt":"2026-12-10T18:00:00.000Z","place":null,"kind":"sohbet"}],
      "hatims":[{"id":"h","inviteCode":"K7M2QPXA","takenJuz":3,"completedJuz":1}],
      "stats":{"members":12,"todayPrayers":40,"weekPrayers":200},"pendingCount":2}
      """
    let page = try JSONDecoder().decode(OrgModels.Page.self, from: Data(json.utf8))
    #expect(page.membership.role == "admin" && page.membership.org.joinMode == "approval")
    #expect(page.events.first?.kind == "sohbet" && page.hatims.first?.takenJuz == 3)
    #expect(page.stats.members == 12 && page.pendingCount == 2)
    #expect(OrgLogic.date(page.membership.joinedAt) != nil)
  }

  @Test func qrImageIsGenerated() {
    #expect(OrgQR.image(OrgLogic.inviteLink(slug: "yildiz", code: "K7M2QPXA")) != nil)
  }
}
