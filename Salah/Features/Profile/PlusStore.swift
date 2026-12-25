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

struct PlusCheckout: View {
  private struct Setup: Decodable {
    struct Data: Decodable { let key: String?; let userId, preferred: String; let subscribed: Bool }
    let data: Data
  }
  private struct Verification: Decodable {
    struct Data: Decodable { let active: Bool }
    let data: Data
  }
  let id: String
  var paid = false
  let refresh: () -> Void
  @State private var setup: Setup.Data?
  @State private var plans: [RevenueCat.Package] = []
  @State private var working = false
  @State private var notice = ""
  @State private var pending = false
  @State private var failed = false

  var body: some View {
    VStack(spacing:10) {
      if setup?.key != nil {
        ForEach(plans, id: \.identifier) { plan in
          Button {
            Task { await transact(plan) }
          } label: {
            HStack(spacing:10) {
              VStack(alignment:.leading,spacing:3) {
                Text(t(plan.packageType == .annual ? "plusStore.yearly" : "plusStore.monthly")).font(.headline)
                Text(t("plusStore.allFeatures")).font(.caption).opacity(0.8)
              }
              Spacer(minLength:2)
              Text(plan.storeProduct.localizedPriceString).font(.headline)
              Image(systemName:"chevron.right").font(.caption.bold())
            }.padding(15).foregroundStyle(Color(hex:0xffe8aa))
              .background(Color(hex:0x114a42),in:RoundedRectangle(cornerRadius:18))
              .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(Color(hex:0xf3bd62).opacity(0.55)))
          }.buttonStyle(.plain).disabled(working || pending)
        }
        if !plans.isEmpty {
          Text(t("plusStore.billing", ["store": "App Store"]))
            .font(.caption).multilineTextAlignment(.center)
        }
        if working { ProgressView() }
        if !notice.isEmpty { Text(notice).font(.subheadline).multilineTextAlignment(.center) }
        if pending {
          Button(t("plusStore.verify")) { Task { await transact(nil,verifyOnly:true) } }
        } else if failed {
          Button(t("plusStore.retry")) { Task { await load() } }
        }
        Button(t("plusStore.restore")) { Task { await transact(nil) } }
          .frame(minHeight:40).disabled(working)
        Link(t("plusStore.manage"),destination:URL(string:"https://apps.apple.com/account/subscriptions")!)
        HStack(spacing:18) {
          Link(t("plusStore.privacy"),destination:URL(string:"https://salah-app.com/legal/#privacy")!)
          Link(t("plusStore.terms"),destination:URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
        }.font(.caption)
      } else if failed {
        Button(t("plusStore.reconnect")) { Task { await load() } }
      }
    }.font(.subheadline).tint(.primary).task(id:id) { await load() }
  }

  private func load() async {
    guard !DebugLaunch.isIsolated, !working, AuthStore.shared.user?.id == id else { return }
    working = true
    failed = false
    notice = ""
    defer { working = false }
    do {
      let config = try await APIClient.shared.get("/premium/store?platform=ios",as:Setup.self).data
      guard config.userId == id, AuthStore.shared.user?.id == id else { return }
      plans = []
      setup = config
      guard let key = config.key, !paid, !config.subscribed else { return }
      guard !StoreSession.working else { failed=true; return }
      StoreSession.working = true
      defer { StoreSession.working = false }
      let sdk = try await StoreSession.connect(id:id,key:key)
      let offering = try await sdk.offerings().current
      let order = config.preferred == "monthly" ? [offering?.monthly,offering?.annual] : [offering?.annual,offering?.monthly]
      plans = order.compactMap { $0 }.filter {
        guard let period = $0.storeProduct.subscriptionPeriod else { return false }
        return period.value == 1 && period.unit == ($0.packageType == .annual ? .year : .month)
      }
      if plans.isEmpty { notice=t("plusStore.noPlans"); failed=true }
    } catch is CancellationError { return }
    catch APIError.http(status:404,body:_) { setup=nil; plans=[] }
    catch { failed=true; notice=t("plusStore.connectFailed", ["store": "App Store"]) }
  }

  private func transact(_ plan: RevenueCat.Package?, verifyOnly: Bool = false) async {
    guard !working, !StoreSession.working, let key=setup?.key else { return }
    StoreSession.working=true
    working=true
    notice=""
    defer { StoreSession.working=false; working=false }
    do {
      let sdk = try await StoreSession.connect(id:id,key:key)
      if !verifyOnly {
        if let plan {
          let result = try await sdk.purchase(package:plan)
          if result.userCancelled { return }
        } else {
          let restored = try await sdk.restorePurchases()
          guard restored.entitlements["premium"]?.isActive == true else {
            notice=t("plusStore.nothingToRestore"); return
          }
        }
        pending=true
      }
      guard AuthStore.shared.user?.id == id, sdk.appUserID == id else { return }
      let result = try await APIClient.shared.post("/premium/store/sync",body:.object([:]),as:Verification.self)
      if result.data.active {
        plans=[]
        pending=false
        notice=t("plusStore.verified")
        refresh()
      } else { notice=t("plusStore.awaiting") }
    } catch is CancellationError { return }
    catch {
      if (error as NSError).code == RevenueCat.ErrorCode.paymentPendingError.rawValue {
        pending=true; notice=t("plusStore.paymentPending")
      } else { notice = t(pending ? "plusStore.unverified" : "plusStore.failed") }
    }
  }
}
