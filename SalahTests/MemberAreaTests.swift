import Foundation
import Testing
@testable import Salah

/// Native üye alanı: toleranslı çözümleme, yetenek kontrolü, filtre ve katılım durumu.
@MainActor
struct MemberAreaTests {
  func area(_ json: String) throws -> MemberArea.Area {
    try JSONDecoder().decode(MemberArea.Area.self, from: Data(json.utf8))
  }

  @Test func unknownCardActionAndLinkTypeAreTolerated() throws {
    let a = try area(#"""
    {"version":2,"items":[{"id":"1","card":"hologram","actions":["join","teleport","leave"],
      "links":[{"url":"https://a.com/x","type":"hologram","label":"a.com"}]}],"futureField":{"x":1}}
    """#)
    #expect(a.version == 2)
    #expect(a.items.count == 1)
    #expect(a.items[0].card == .text)
    #expect(a.items[0].actions == [.join, .leave])
    #expect(a.items[0].links.first?.type == .web)
  }

  @Test func brokenItemDoesNotDropList() throws {
    let a = try area(#"""
    {"items":[{"id":"1","title":"A"},{"title":"kimliksiz"},{"id":"2","card":"poll","options":"bozuk","capacity":"x"},42,{"id":"3"}],
     "featured":["3","yok","1"]}
    """#)
    #expect(a.items.map(\.id) == ["1", "2", "3"])
    #expect(a.items[1].options.isEmpty && a.items[1].capacity == nil)
    #expect(a.featuredItems.map(\.id) == ["3", "1"])
  }

  @Test func missingOptionalFieldsUseDefaults() throws {
    let a = try area(#"{"items":[{"id":"1"}]}"#)
    let item = a.items[0]
    #expect(item.title.isEmpty && item.body.isEmpty && !item.pinned && !item.closed && !item.full)
    #expect(item.mine.answer == nil && item.actions.isEmpty && item.links.isEmpty && item.totals == nil)
    #expect(a.announcements && a.events && a.profile.muted.isEmpty && a.notices.isEmpty)
    let empty = try area("{}")
    #expect(empty.items.isEmpty && empty.version == 1)
  }

  @Test func oldServerDisablesNative() throws {
    #expect(!MemberAreaLogic.nativeEnabled(nil))
    #expect(!MemberAreaLogic.nativeEnabled(0))
    #expect(MemberAreaLogic.nativeEnabled(1) && MemberAreaLogic.nativeEnabled(2))
    let old = Data(#"{"membership":{"org":{"id":"o","slug":"s","name":"N","color":"navy","joinMode":"open"},"role":"member","status":"active","shareLearn":false},"announcements":[],"events":[],"hatims":[],"stats":{"members":1},"communityEnabled":true}"#.utf8)
    let page = try JSONDecoder().decode(OrgModels.Page.self, from: old)
    #expect(page.communityNative == nil && !MemberAreaLogic.nativeEnabled(page.communityNative))
  }

  @Test func filters() throws {
    let a = try area(#"""
    {"items":[{"id":"e","card":"event"},{"id":"a","card":"activity"},{"id":"p","card":"poll"},
      {"id":"g","card":"progress"},{"id":"n","card":"notice"},{"id":"d","card":"dues"},{"id":"f","card":"form"},
      {"id":"c","card":"certificate"},{"id":"v","card":"poll","mine":{"answer":"Evet"}},
      {"id":"m","card":"text","links":[{"url":"https://a.com","type":"video"}]},{"id":"gal","card":"gallery"},{"id":"t","card":"text"}]}
    """#)
    func ids(_ f: MemberAreaLogic.Filter) -> [String] { MemberAreaLogic.filtered(a.items, f).map(\.id) }
    #expect(ids(.all).count == 12)
    #expect(ids(.events) == ["e", "a"])
    #expect(ids(.mine) == ["d", "f", "c", "v"])
    #expect(ids(.polls) == ["p", "v"])
    #expect(ids(.goals) == ["g"])
    #expect(ids(.notices) == ["n"])
    #expect(ids(.media) == ["m", "gal"])
  }

  @Test func participationStatusOrder() throws {
    func item(_ mine: String) throws -> MemberArea.Item {
      try area(#"{"items":[{"id":"1","card":"event","mine":\#(mine)}]}"#).items[0]
    }
    #expect(MemberAreaLogic.participation(try item("{}")) == nil)
    #expect(MemberAreaLogic.participation(try item(#"{"answer":"yes"}"#)) == .joined)
    #expect(MemberAreaLogic.participation(try item(#"{"answer":"yes","attended":true}"#)) == .approved)
    // Yedek sırası, onaydan ve katılımdan önce gelir.
    #expect(MemberAreaLogic.participation(try item(#"{"answer":"yes","waitlist":2,"attended":true}"#)) == .waitlist(2))
    #expect(MemberAreaLogic.participation(try item(#"{"answer":"yes","waitlist":0}"#)) == .joined)
  }

  @Test func joinTitleAndDues() throws {
    var item = try area(#"{"items":[{"id":"1","card":"activity","kind":"volunteer"}]}"#).items[0]
    #expect(MemberAreaLogic.joinTitleKey(item) == "member.volunteer")
    item.full = true
    #expect(MemberAreaLogic.joinTitleKey(item) == "member.joinWaitlist")
    #expect(MemberAreaLogic.joinTitleKey(.init(id: "x")) == "member.join")
    var dues = MemberArea.Item(id: "d")
    #expect(MemberAreaLogic.dues(dues) == .none)
    dues.mine = .init(answer: "yes")
    #expect(MemberAreaLogic.dues(dues) == .reported)
    dues.mine.attended = true
    #expect(MemberAreaLogic.dues(dues) == .verified)
  }

  @Test func progressAndContribution() throws {
    var goal = MemberArea.Item(id: "g")
    goal.kind = "reading"; goal.goal = 100; goal.contributed = 30; goal.progress = 10
    // value yoksa progress + contributed
    #expect(MemberAreaLogic.progressValue(goal) == 40 && MemberAreaLogic.progressFraction(goal) == 0.4)
    goal.value = 50
    #expect(MemberAreaLogic.progressValue(goal) == 50 && MemberAreaLogic.progressFraction(goal) == 0.5)
    goal.goal = nil
    #expect(MemberAreaLogic.progressFraction(goal) == nil)
    #expect(MemberAreaLogic.contribution("12", goal: 100) == 12)
    #expect(MemberAreaLogic.contribution("101", goal: 100) == nil)
    #expect(MemberAreaLogic.contribution("-1", goal: nil) == nil && MemberAreaLogic.contribution("x", goal: nil) == nil)
  }

  @Test func pollFractionAndPreferences() {
    var poll = MemberArea.Item(id: "p")
    poll.options = ["a", "b"]
    #expect(MemberAreaLogic.pollFraction(poll, index: 0) == nil)
    poll.totals = [3, 1]
    #expect(MemberAreaLogic.pollFraction(poll, index: 0) == 0.75)
    poll.totals = [0, 0]
    #expect(MemberAreaLogic.pollFraction(poll, index: 1) == 0)
    #expect(MemberAreaLogic.toggled([], key: "notice", on: false) == ["notice"])
    #expect(MemberAreaLogic.toggled(["reminder", "notice"], key: "notice", on: true) == ["reminder"])
    #expect(MemberAreaLogic.toggled(["reminder"], key: "notice", on: false) == ["notice", "reminder"])
  }

  @Test func linksAndCard() {
    #expect(MemberAreaLogic.safeURL("https://a.com/x") != nil)
    #expect(MemberAreaLogic.safeURL("http://a.com") == nil && MemberAreaLogic.safeURL("javascript:alert(1)") == nil)
    #expect(MemberAreaLogic.shortCard("abcd1234-ffff") == "ABCD1234")
    #expect(MemberAreaLogic.validMessage("abc") && !MemberAreaLogic.validMessage(" ab "))
    #expect(MemberAreaLogic.validAnswer("x") && !MemberAreaLogic.validAnswer("   "))
  }

  @Test func daysLeft() {
    let calendar = Calendar(identifier: .gregorian)
    let now = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
    var item = MemberArea.Item(id: "e")
    item.when = "2026-12-17T20:00:00Z"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == 0)
    item.when = "2026-12-20T20:00:00Z"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == 3)
    item.when = "2026-12-10T20:00:00Z"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == nil)
    item.when = "Cuma akşamı"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == nil)
  }

  @Test func noticeRowsMergeAndSort() throws {
    let a = try area(#"""
    {"notices":[{"id":"n1","title":"Eski","startsAt":"2026-01-01T00:00:00Z","read":true}],
     "items":[{"id":"c1","card":"notice","title":"Yeni","start":"2026-06-01T00:00:00Z"}]}
    """#)
    let rows = MemberAreaLogic.noticeRows(a)
    #expect(rows.map(\.id) == ["c1", "n1"])
    #expect(rows[0].unread && !rows[0].classic && !rows[1].unread && rows[1].classic)
  }

  @Test func contributionPrefillIsOwnNotGroupTotal() {
    var item = MemberArea.Item(id: "g")
    item.contributed = 250
    #expect(MemberAreaLogic.contributionPrefill(item) == "")
    item.mine.answer = "yes"
    #expect(MemberAreaLogic.contributionPrefill(item) == "")
    item.mine.answer = "20"
    #expect(MemberAreaLogic.contributionPrefill(item) == "20")
  }

  @Test func noticeDateFallsBackToCreated() throws {
    let a = try area(#"""
    {"items":[{"id":"a","card":"notice","created":"2026-03-01T00:00:00Z"},
      {"id":"b","card":"notice","created":"2026-01-01T00:00:00Z","when":"2026-05-01T00:00:00Z"},
      {"id":"c","card":"notice","created":"2026-01-01T00:00:00Z","start":"2026-02-01T00:00:00Z","when":"2026-09-01T00:00:00Z"}]}
    """#)
    let rows = MemberAreaLogic.noticeRows(a)
    #expect(rows.map(\.id) == ["b", "a", "c"])
    #expect(rows.first { $0.id == "a" }?.date == "2026-03-01T00:00:00Z")
    #expect(rows.first { $0.id == "c" }?.date == "2026-02-01T00:00:00Z")
  }

  @Test func arabicIndicDigitsParse() {
    #expect(MemberAreaLogic.latinDigits("٠١٢٣٤٥٦٧٨٩") == "0123456789")
    #expect(MemberAreaLogic.latinDigits("۰۱۲۳۴۵۶۷۸۹") == "0123456789")
    #expect(MemberAreaLogic.contribution("١٢", goal: 100) == 12)
    #expect(MemberAreaLogic.contribution("۱۰۱", goal: 100) == nil)
  }

  @Test func daysLeftHiddenWhenClosedOrEnded() {
    let calendar = Calendar(identifier: .gregorian)
    let now = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!
    var item = MemberArea.Item(id: "e")
    item.when = "2026-12-17T20:00:00Z"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == 0)
    item.closed = true
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == nil)
    item.closed = false
    item.end = "2026-12-17T09:00:00Z"
    #expect(MemberAreaLogic.daysLeft(item, now: now, calendar: calendar) == nil)
  }

  @Test func pluralOneKeys() {
    #expect(MemberAreaLogic.daysLeftText(1) == t("member.daysLeftOne", ["n": 1]))
    #expect(MemberAreaLogic.daysLeftText(3) == t("member.daysLeft", ["n": 3]))
    #expect(MemberAreaLogic.participantsText(1) == t("member.participantsOne", ["count": 1]))
    #expect(MemberAreaLogic.votesText(1) == t("member.votesOne", ["n": 1]))
    #expect(MemberAreaLogic.votesText(2) == t("member.votes", ["n": 2]))
    #expect(MemberAreaLogic.daysLeftText(1) != "member.daysLeftOne")
  }
}
