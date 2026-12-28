import Testing
@testable import Salah

@MainActor struct NotificationOptInTests {
  @Test func onlyLegacyUsersWithSwitchOffAreAsked() {
    #expect(NotificationOptIn.initialChoice(onboarded: true, enabled: false) == .ask)
    #expect(NotificationOptIn.initialChoice(onboarded: true, enabled: true) == .auto)
    #expect(NotificationOptIn.initialChoice(onboarded: false, enabled: false) == .auto)
  }

  @Test func switchFollowsPermissionUnlessUserTurnedItOff() {
    #expect(NotificationOptIn.decide(.auto, onboarded: true, enabled: false, granted: true) == .enable)
    #expect(NotificationOptIn.decide(.ask, onboarded: true, enabled: false, granted: true) == .ask)
    #expect(NotificationOptIn.decide(.off, onboarded: true, enabled: false, granted: true) == .none)
    for c in [NotificationOptIn.Choice.auto, .ask, .off] {
      #expect(NotificationOptIn.decide(c, onboarded: true, enabled: false, granted: false) == .none)
      #expect(NotificationOptIn.decide(c, onboarded: true, enabled: true, granted: true) == .none)
      #expect(NotificationOptIn.decide(c, onboarded: false, enabled: false, granted: true) == .none)
    }
  }

  @Test func adhanIsAskedOnceAndOnlyWhenUseful() {
    var p = NotificationPreferences()
    #expect(!NotificationOptIn.asksAdhan(nil, p))
    p.enabled = true
    #expect(NotificationOptIn.asksAdhan(nil, p) && NotificationOptIn.asksAdhan("pending", p))
    #expect(!NotificationOptIn.asksAdhan("done", p))
    p.vibrateOnly = true
    #expect(!NotificationOptIn.asksAdhan(nil, p))
    p.vibrateOnly = false
    p.adhanEnabled["ogle"] = true
    #expect(!NotificationOptIn.asksAdhan(nil, p))
  }

  @Test func legacyFrequencyIsKeptOnlyForActiveUsers() {
    func after(_ start: [String: String]) -> String? {
      var m = start
      NotificationOptIn.keepLegacyFrequency(get: { start[$0] }, set: { m[$1] = $0 })
      return m["INSPIRATION_FREQUENCY"]
    }
    let on = ["PRAYER_NOTIFICATIONS_ENABLED": "true"]
    #expect(after(on) == "every2h")
    #expect(after(on.merging(["INSPIRATION_FREQUENCY": "every4h"]) { $1 }) == "every4h")
    #expect(after([:]) == nil)
    #expect(after(on.merging([NotificationOptIn.choiceKey: "auto"]) { $1 }) == nil)
    #expect(NotificationPreferences.read(get: { _ in nil }).inspirationFrequency == .daily)
  }
}
