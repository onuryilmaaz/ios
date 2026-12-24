import Foundation
import Testing
@testable import Salah

@MainActor
struct HomeLayoutReconcileTests {
  @Test func recentSearchPromotesReopenedEntriesAndKeepsSix() {
    let keys = ["tabs.learn", "qibla.title", "surah.1", "dua.title", "calendar.title", "tabs.quran"]
    let next = Directory.updated(keys, with: "surah.1")
    #expect(next == ["surah.1", "tabs.learn", "qibla.title", "dua.title", "calendar.title", "tabs.quran"])
    #expect(Directory.updated(next, with: "toolsHub.library") == ["toolsHub.library"] + Array(next.prefix(5)))
  }

  typealias S = HomeLayoutStore.Section

  @Test func discoverFollowsLocalPrayerTimes() {
    let times = PrayerTimes(imsak: "05:30", gunes: "07:00", ogle: "12:30", ikindi: "16:00", aksam: "19:00", yatsi: "20:30")
    let cases: [(String, String)] = [
      ("00:00", "stories"), ("05:29", "stories"), ("05:30", "ezkar"), ("07:00", "ezkar"),
      ("12:30", "daily"), ("16:00", "topics"), ("19:00", "ezkar"), ("20:30", "stories")
    ]
    for (time, suggestion) in cases { #expect(HomeDiscoverCard.suggestion(at: time, times: times) == suggestion) }
  }

  @Test func studioMigratesOnceAndKeepsCustomPosition() {
    let existing=HomeLayoutStore.defaults.filter { $0.key != .studio }
    let layout=HomeLayoutStore.reconcile(existing)
    #expect(layout.firstIndex { $0.key == .studio } == layout.firstIndex { $0.key == .quickActions }! + 1)
    let hidden=[S(key:.studio,visible:false)]+existing
    #expect(HomeLayoutStore.reconcile(hidden)==hidden)
  }

  @Test func keepsUserOrderAndVisibility() {
    let stored = HomeLayoutStore.defaults.reversed().map { S(key: $0.key, visible: $0.key != .streak) }
    let result = HomeLayoutStore.reconcile(Array(stored))
    #expect(result.map(\.key) == HomeLayoutStore.defaults.reversed().map(\.key))
    #expect(result.first { $0.key == .streak }?.visible == false)
  }

  /// Güncellemeyle gelen kart, varsayılan sırada kendinden önceki kartın arkasına girer.
  @Test func insertsNewKeyAfterItsDefaultPredecessor() {
    let stored = [S(key: .streak, visible: true), S(key: .prayerTracker, visible: true)]
    let keys = HomeLayoutStore.reconcile(stored).map(\.key)
    // alarms varsayılanda prayerTracker'dan sonra gelir.
    #expect(keys.firstIndex(of: .alarms) == keys.firstIndex(of: .prayerTracker)! + 1)
    #expect(Set(keys) == Set(HomeLayoutStore.Key.allCases))
  }

  /// Eski kayıtlı düzende olmayan Keşfet kartı, varsayılandaki yerine (günün ilhamından önce) eklenir.
  @Test func insertsDiscoverBeforeDailyInspiration() {
    let stored = HomeLayoutStore.defaults.filter { $0.key != .discover }
    let keys = HomeLayoutStore.reconcile(stored).map(\.key)
    #expect(keys.firstIndex(of: .discover)! + 1 == keys.firstIndex(of: .dailyInspiration)!)
    #expect(HomeLayoutStore.reconcile(stored).first { $0.key == .discover }?.visible == true)
    #expect(HomeLayoutStore.Key(rawValue: "discover") == .discover)
  }

  @Test func dropsDuplicates() {
    let stored = [S(key: .streak, visible: true), S(key: .streak, visible: false)]
    let result = HomeLayoutStore.reconcile(stored)
    #expect(result.filter { $0.key == .streak }.count == 1)
    #expect(result.first { $0.key == .streak }?.visible == true)
  }
}

@MainActor
struct NarrationTextTests {
  @Test func removesCitationTailAndFootnotes() {
    let raw = "Resulullah buyurdu ki [61] amel niyete göredir. Diğer tahric: Müslim 4/1713 (2176), Buhari"
    #expect(cleanNarrationText(raw) == "Resulullah buyurdu ki amel niyete göredir.")
  }

  /// "tekrar:" ardından sayı gelmiyorsa hadisin kendi metnidir, kesilmez.
  @Test func keepsRepeatWordWithoutNumbers() {
    let raw = "Üç kere tekrar: \"Ey Muaz\" dedi."
    #expect(cleanNarrationText(raw) == raw)
  }

  @Test func removesRepeatReferences() {
    #expect(cleanNarrationText("Metin. Tekrar: 54, 2529, 3898.") == "Metin.")
  }

  @Test func keepsTranslatorBraces() {
    let raw = "Yetim {bakıma muhtaç} çocuk {...} korunur."
    #expect(cleanNarrationText(raw) == "Yetim {bakıma muhtaç} çocuk … korunur.")
  }
}

@MainActor
struct WeekDaysTests {
  let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

  /// 18 Ekim 2026 Pazar.
  var now: Date { Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 12))! }

  @Test func lastSevenDaysEndWithToday() {
    let days = WeekDay.build(daily: nil, dayNames: names, now: now)
    #expect(days.map(\.label) == ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"])
    #expect(days.last?.isToday == true)
  }

  @Test func matchesCountsByLocalDay() {
    let daily: JSONValue = .array([
      ["date": "2026-10-18", "prayer_count": .number(5)],
      ["date": "2026-10-16", "prayer_count": "3"],
    ])
    let days = WeekDay.build(daily: daily, dayNames: names, now: now)
    #expect(days[6].full)
    #expect(days[4].partial && days[4].count == 3)
    #expect(days[5].count == 0)
  }
}

@MainActor
struct SVGPathTests {
  @MainActor @Test func sharedIcons() {
    let icons = SalahIcons.paths
    for key in ["sabah", "gunes", "ogle", "ikindi", "aksam", "yatsi"] {
      #expect(prayerIcon(key) == "prayer-" + key)
    }
    #expect(prayerIcon("fajr") == prayerIcon("İmsak"))
    for type in ActivityType.allCases { #expect(icons[type.activitySymbol] != nil) }
    for (name, paths) in icons {
      #expect((1...2).contains(paths.count))
      for path in paths {
        #expect(!path.isEmpty)
        let bounds = path.cgPath.boundingBoxOfPath
        #expect(bounds.minX >= 0 && bounds.minY >= 0 && bounds.maxX <= 24 && bounds.maxY <= 24, "Outside icon grid: \(name)")
      }
    }
  }

  /// Google logosunun parçaları 48×48 kutuyu doldurmalı (sıkışık yazım: "-.15", "s.27-3.14.76").
  @Test func parsesCompactSyntaxWithinViewBox() {
    let p = SVGPath.parse("M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z")
    let b = p.boundingRect
    #expect(b.minX >= -0.01 && b.maxX <= 10.6)
    #expect(abs(b.minY - 13.22) < 0.1)
    #expect(abs(b.maxY - 34.78) < 0.1)
  }

  @Test func horizontalAndVerticalCommands() {
    let b = SVGPath.parse("M0 0H10V5h-4v5z").boundingRect
    #expect(b == CGRect(x: 0, y: 0, width: 10, height: 10))
  }
}

@MainActor
struct LocationsTests {
  @Test(arguments: ["İstanbul", "ISTANBUL", "Istanbul", "istanbul "])
  func matchesStateIgnoringTurkishCase(region: String) {
    #expect(Locations.state(matching: region)?.name == "İSTANBUL")
  }

  @Test func defaultDistrictIsProvinceCenter() {
    let ankara = Locations.state(matching: "Ankara")!
    #expect(Locations.defaultDistrict(ofState: ankara._id)?.name == "ANKARA")
  }

  @Test func unknownRegionIsNil() {
    #expect(Locations.state(matching: "Bavaria") == nil)
  }
}
