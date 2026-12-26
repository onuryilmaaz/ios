import SwiftUI
import RevenueCat

// RevenueCat is configured only for a signed-in Salah account, never anonymously.
@MainActor
private enum StoreSession {
  static var working = false
  static var configuredKey: String?

  static func connect(id: String, key: String) async throws -> Purchases {
    guard AuthStore.shared.user?.id == id, key.hasPrefix("appl_") else { throw CancellationError() }
    if !Purchases.isConfigured {
      Purchases.configure(withAPIKey:key, appUserID:id)
      configuredKey = key
    }
    guard configuredKey == key else { throw URLError(.cannotConnectToHost) }
    let sdk = Purchases.shared
    if sdk.appUserID != id { _ = try await sdk.logIn(id) }
    guard sdk.appUserID == id, AuthStore.shared.user?.id == id else { throw CancellationError() }
    return sdk
  }
}

/// Paywall'daki bir plan kartı. `package` yalnız örnek önizlemede yoktur.
struct PlusOfferPlan: Equatable {
  var yearly: Bool
  var price: String
  var amount: Decimal
  var perMonth: String?
  var package: RevenueCat.Package?

  /// Yıllık planın aylığa göre tasarrufu (aşağı yuvarlanır). Tek plan ya da kazanç yoksa nil.
  static func saving(_ plans: [PlusOfferPlan]) -> Int? {
    guard let year = plans.first(where: \.yearly), let month = plans.first(where: { !$0.yearly }) else { return nil }
    return saving(yearly: year.amount, monthly: month.amount)
  }
  static func saving(yearly: Decimal, monthly: Decimal) -> Int? {
    guard monthly > 0, yearly > 0 else { return nil }
    let full = monthly * 12
    var value = (full - yearly) * 100 / full
    var floored = Decimal()
    NSDecimalRound(&floored, &value, 0, .down)
    let percent = NSDecimalNumber(decimal: floored).intValue
    return percent > 0 ? percent : nil
  }

  static var samples: [PlusOfferPlan] {
    [PlusOfferPlan(yearly: true, price: "₺499,99", amount: Decimal(49999) / 100, perMonth: "₺41,67"),
     PlusOfferPlan(yearly: false, price: "₺49,99", amount: Decimal(4999) / 100)]
  }
}

/// Mağaza işlemleri: paywall ve üyelik ekranı ortak kullanır.
@MainActor
@Observable
final class PlusStoreModel {
  private struct Setup: Decodable {
    struct Data: Decodable { let key: String?; let userId, preferred: String; let subscribed: Bool }
    let data: Data
  }
  private struct Verification: Decodable {
    struct Data: Decodable { let active: Bool }
    let data: Data
  }

  let id: String
  private(set) var plans: [PlusOfferPlan] = []
  var yearly = AppControlStore.shared.snapshot.plus?.preferred != "monthly"
  /// Mağaza anahtarı geldi: geri yükleme ve abonelik yönetimi açılabilir.
  private(set) var key: String?
  private(set) var loaded = false
  private(set) var working = false
  private(set) var notice = ""
  private(set) var pending = false
  /// Mağaza ya da sunucu üyeliği zaten etkin söylüyor.
  private(set) var subscribed = false

  init(id: String, preview: Bool = false) {
    self.id = id
    if preview {
      plans = PlusOfferPlan.samples
      loaded = true
    }
  }

  var selected: PlusOfferPlan? { plans.first { $0.yearly == yearly } ?? plans.first }

  func load(paid: Bool) async {
    guard !DebugLaunch.isIsolated else { loaded = true; return }
    guard !working, AuthStore.shared.user?.id == id else { return }
    working = true
    notice = ""
    defer { working = false; loaded = true }
    do {
      let config = try await APIClient.shared.get("/premium/store?platform=ios",as:Setup.self).data
      guard config.userId == id, AuthStore.shared.user?.id == id else { return }
      plans = []
      key = config.key
      subscribed = config.subscribed
      guard let key = config.key, !paid, !config.subscribed else { return }
      guard !StoreSession.working else { return }
      StoreSession.working = true
      defer { StoreSession.working = false }
      let sdk = try await StoreSession.connect(id:id,key:key)
      let offering = try await sdk.offerings().current
      let found = [offering?.annual,offering?.monthly].compactMap { $0 }.filter {
        guard let period = $0.storeProduct.subscriptionPeriod else { return false }
        return period.value == 1 && period.unit == ($0.packageType == .annual ? .year : .month)
      }
      plans = found.map {
        PlusOfferPlan(yearly: $0.packageType == .annual, price: $0.storeProduct.localizedPriceString,
          amount: $0.storeProduct.price, perMonth: $0.packageType == .annual ? $0.storeProduct.localizedPricePerMonth : nil, package: $0)
      }
      yearly = config.preferred != "monthly"
      if plans.isEmpty { notice=t("plusStore.noPlans") }
    } catch is CancellationError { return }
    catch APIError.http(status:404,body:_) { key=nil; plans=[] }
    catch { notice=t("plusStore.connectFailed", ["store": "App Store"]) }
  }

  /// Satın alma. `true`: sunucu üyeliği doğruladı.
  func purchase(_ plan: PlusOfferPlan) async -> Bool {
    guard let package = plan.package else { return false }
    return await transact(package)
  }
  func restore() async -> Bool { await transact(nil) }
  func verify() async -> Bool { await transact(nil, verifyOnly: true) }

  private func transact(_ plan: RevenueCat.Package?, verifyOnly: Bool = false) async -> Bool {
    guard !working, !StoreSession.working, let key else { return false }
    StoreSession.working=true
    working=true
    notice=""
    defer { StoreSession.working=false; working=false }
    do {
      let sdk = try await StoreSession.connect(id:id,key:key)
      if !verifyOnly {
        if let plan {
          let result = try await sdk.purchase(package:plan)
          if result.userCancelled { return false }
        } else {
          let restored = try await sdk.restorePurchases()
          guard restored.entitlements["premium"]?.isActive == true else {
            notice=t("plusStore.nothingToRestore"); return false
          }
        }
        pending=true
      }
      guard AuthStore.shared.user?.id == id, sdk.appUserID == id else { return false }
      let result = try await APIClient.shared.post("/premium/store/sync",body:.object([:]),as:Verification.self)
      if result.data.active {
        plans=[]
        pending=false
        notice=t("plusStore.verified")
        return true
      }
      notice=t("plusStore.awaiting")
    } catch is CancellationError { return false }
    catch {
      if (error as NSError).code == RevenueCat.ErrorCode.paymentPendingError.rawValue {
        pending=true; notice=t("plusStore.paymentPending")
      } else { notice = t(pending ? "plusStore.unverified" : "plusStore.failed") }
    }
    return false
  }
}
