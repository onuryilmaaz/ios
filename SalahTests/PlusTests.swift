import Foundation
import Testing
@testable import Salah

@MainActor
struct PlusTests {
  private var config: PlusSettings {
    var value = PlusSettings()
    value.audience = "pilot"
    return value
  }

  @Test func lockDecision() {
    for feature in [PlusFeature.academy, .assistant, .insights, .studio, .program] {
      #expect(feature.required(config, admin: false))
    }
    #expect(!PlusFeature.learn.required(config, admin: false))
    var learn = config
    learn.learnPremium = true
    #expect(PlusFeature.learn.required(learn, admin: false))
    var free = config
    free.studioPlusOnly = false
    free.program = false
    free.assistantPlus = false
    #expect(!PlusFeature.studio.required(free, admin: false))
    #expect(!PlusFeature.program.required(free, admin: false))
    #expect(!PlusFeature.assistant.required(free, admin: false))
    var admin = config
    admin.audience = "admin"
    #expect(!PlusFeature.academy.required(admin, admin: false))
    #expect(PlusFeature.academy.required(admin, admin: true))
    #expect(!PlusFeature.academy.required(nil, admin: true))
  }

  @Test func routes() {
    #expect(PlusRoute.require(locked: false, signedIn: false) == .run)
    #expect(PlusRoute.require(locked: true, signedIn: false) == .signIn)
    #expect(PlusRoute.require(locked: true, signedIn: true) == .paywall)
    // Ücretli üye ve deneme paywall görmez.
    #expect(PlusRoute.membership(visible: true, signedIn: true, active: true) == .membership)
    #expect(PlusRoute.membership(visible: true, signedIn: true, active: false) == .paywall)
    #expect(PlusRoute.membership(visible: true, signedIn: false, active: false) == .signIn)
    #expect(PlusRoute.membership(visible: false, signedIn: true, active: false) == .nothing)
  }

  @Test func pendingRunsOnceAndNeverForAnotherAccount() {
    var count = 0
    var pending = PlusPending(owner: "a") { count += 1 }
    pending.take(user: "a")?()
    pending.take(user: "a")?()
    #expect(count == 1)
    var other = PlusPending(owner: "a") { count += 1 }
    other.take(user: "b")?()
    other.take(user: "a")?()
    #expect(count == 1)
  }

  @Test func scenesFollowConfigAndPrayerOrder() {
    #expect(PlusSceneItem.list(config).map(\.feature) == [.academy, .assistant, .insights, .studio, .program])
    #expect(PlusSceneItem.list(config).map(\.sky) == [0, 1, 2, 3, 4])
    #expect(PlusSceneItem.list(config, on: { $0 != "learn" }).map(\.feature) == [.assistant, .insights, .studio, .program])
    #expect(PlusSceneItem.list(config, on: { $0 != "quran" }).map(\.feature) == [.academy, .assistant, .insights])
    var value = config
    value.academyPlus = false
    value.learnPremium = true
    value.insightsPlus = false
    value.program = false
    let items = PlusSceneItem.list(value)
    #expect(items.map(\.feature) == [.learn, .assistant, .studio])
    #expect(items.map(\.sky) == [0, 1, 3])
    #expect(PlusSceneItem.start(items, .studio) == 2)
    #expect(PlusSceneItem.start(items, .program) == 0)
    value.learnPremium = false
    value.assistantPlus = false
    var studio = StudioPolicy()
    studio.enabled = false
    value.studio = studio
    #expect(PlusSceneItem.list(value) == [PlusSceneItem(sky: 4, feature: nil)])
    #expect(PlusSceneItem.start(PlusSceneItem.list(config), .learn) == 0)
  }

  @Test func savingIsFlooredAndOnlyWithTwoPlans() {
    #expect(PlusOfferPlan.saving(PlusOfferPlan.samples) == 16)
    #expect(PlusOfferPlan.saving([PlusOfferPlan.samples[0]]) == nil)
    #expect(PlusOfferPlan.saving(yearly: 120, monthly: 10) == nil)
    #expect(PlusOfferPlan.saving(yearly: 200, monthly: 10) == nil)
    #expect(PlusOfferPlan.saving(yearly: 60, monthly: 10) == 50)
  }

  @Test func accessPersistsExpiresAndLocksOnZero() {
    let store = AppControlStore.shared
    let id = "plus-test-" + UUID().uuidString
    defer { LocalStore.remove(PlusAccess.key(id)); store.forgetPlus() }
    let now = Date()
    store.applyPlus(.init(seconds: 600, used: true, paid: true), for: id, now: now)
    // Kalıcı kayıt soğuk açılışta okunur; ağ hatasında hiçbir şey uygulanmaz, erişim kalır.
    let saved = PlusAccess.load(id)
    #expect(saved?.active(at: now) == true)
    #expect(saved?.paid == true && saved?.used == true)
    #expect(saved?.active(at: now.addingTimeInterval(601)) == false)
    #expect(PlusAccess.load("someone-else") == nil)
    store.applyPlus(.init(seconds: 0, used: true, paid: true), for: id, now: now)
    #expect(PlusAccess.load(id)?.active(at: now) == false)
    #expect(PlusAccess.load(id)?.paid == false)
    // Oturum yokken erişim okunmaz.
    #expect(AuthStore.shared.user != nil || store.plusAccess == nil)
  }

  @Test func oneDayAnswerMeansUnknownEnd() {
    func unknown(_ seconds: Int, paid: Bool = true) -> Bool {
      PlusAccess.make(id: "x", data: .init(seconds: seconds, used: false, paid: paid), now: Date()).unknownEnd
    }
    #expect(unknown(86_400))
    #expect(unknown(86_300))
    #expect(!unknown(86_299))
    #expect(!unknown(86_401))
    #expect(!unknown(86_400, paid: false))
  }
}
