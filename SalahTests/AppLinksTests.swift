import Foundation
import Testing
@testable import Salah

/// Widget URL'leri (mobile/widget-src/Extension) ve RN App.tsx `handleUrl` ile aynı eşleme.
@MainActor
struct AppLinksTests {
  func target(_ s: String) -> AppLinks.Target? { AppLinks.target(for: URL(string: s)!) }

  @Test func widgetURLs() {
    #expect(target("salah://home") == .home(nil))
    #expect(target("salah://alarms") == .home(.alarms))
    #expect(target("salah://hutbe") == .home(.hutbe))
    #expect(target("salah://qibla") == .home(.qibla))
    #expect(target("salah://istatistik") == .tracker(nil, insights: true))
    #expect(target("salah://tracker/quran") == .tracker(.quran, insights: false))
    #expect(target("com.onur6541.salah://tracker/sadaka") == .tracker(.sadaka, insights: false))
  }

  @Test func newFeatureLinks() {
    #expect(target("salah://kaza") == .home(.kaza))
    #expect(target("salah://zikir") == .home(.dhikr))
    #expect(target("salah://seri/k7m2qpxa") == .home(.circles))
    #expect(StreakCircleAPI.pendingCode == "K7M2QPXA")
    StreakCircleAPI.pendingCode = nil
  }

  @Test func organizationNotificationsOpenExactContent() {
    let org = "12345678-1234-4321-8123-123456789abc"
    let item = "22345678-1234-4321-8123-123456789abc"
    let event = OrgLogic.ActivityTarget(kind: .event, id: UUID(uuidString: item)!)
    #expect(target("salah://organizations/\(org)/event/\(item)") == .home(.orgActivity(org, event)))
    #expect(target("salah://organizations/\(org)/hatim/invalid") == nil)
    #expect(target("salah://organizations/\(org)/invite/\(item)") == nil)
  }

  @Test func unknownIgnored() {
    #expect(target("salah://tracker/unknown") == .tracker(nil, insights: false))
    #expect(target("salah://paywall") == nil)
    #expect(target("https://onur-yilmaz.com/home") == nil)
  }
}
