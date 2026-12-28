import Foundation
import Testing
@testable import Salah

/// Android LocationWatchTest ile aynı kararlar (RN services/locationWatch.service.ts).
@MainActor
struct LocationWatchTests {
  @Test func kocaeliAdministrativeDistrictsUseThePublishedCenterTimetable() {
    let names = Set(Locations.districts(ofState: "551").map(\.name))
    #expect(names.isSuperset(of: ["BAŞİSKELE", "DERİNCE", "GÖLCÜK", "İZMİT", "GEBZE"]))
    #expect(Locations.district("kocaeli-golcuk")?.name == "GÖLCÜK")
    for slug in ["basiskele", "derince", "golcuk", "izmit"] {
      #expect(Locations.prayerDistrictId("kocaeli-" + slug) == "9654")
    }
    #expect(Locations.prayerDistrictId("9651") == "9651")
  }

  @Test func administrativeDistrictSearchKeepsThePublishedTimetable() {
    for (state, search, id, timetable) in [
      ("539", "Kadikoy", "100059", "9541"),
      ("506", "Cankaya", "100014", "9206"),
      ("540", "Bornova", "100068", "9560"),
      ("551", "Golcuk", "kocaeli-golcuk", "9654"),
      ("572", "Marmaraereğlisi", "9875", "9875"),
    ] {
      let district = Locations.turkishDistrict(ofState: state, matching: [search])
      #expect(district?._id == id)
      #expect(Locations.prayerDistrictId(id) == timetable)
      #expect(district.map { Locations.districtMatches($0, foldedQuery: Locations.foldKey(search)) } == true)
    }
    #expect(Locations.turkishDistrict(ofState: "551", matching: ["Unknown"])?._id == "9654")
    #expect(Locations.turkishDistrict(ofState: "503", matching: ["Doğubeyazıt"])?._id == "9187")
  }

  @Test func internationalCityNamesShareOneTimetable() {
    for name in ["Munich", "München", "Münih"] {
      #expect(Locations.foreignMatch(iso: "DE", names: [name])?.district._id == "11022")
      let district = Locations.district("11022")
      #expect(district.map { Locations.districtMatches($0, foldedQuery: Locations.foldKey(name)) } == true)
    }
    #expect(Locations.foreignMatch(iso: "CY", names: ["Λευκωσία"])?.district._id == "15158")
  }

  @Test func failedSilentGeocodeKeepsCityUntilMovement() {
    let saved = Locations.GPSPoint(districtId: "9509", lat: 37.55, lon: 44.26)
    #expect(LocationWatch.keepCity("9509", "gps", saved, 37.546, 44.258))
    #expect(!LocationWatch.keepCity("9509", "gps", saved, 38.0, 44.26))
    #expect(!LocationWatch.keepCity("9509", "9507", saved, 37.55, 44.26))
    #expect(!LocationWatch.keepCity("9507", "gps", saved, 37.55, 44.26))
  }

  @Test func manualChangeDetection() {
    #expect(LocationWatch.isManualChange(previousDistrictId: "1", districtId: "2", source: "manual"))
    #expect(LocationWatch.isManualChange(previousDistrictId: nil, districtId: "2", source: "manual"))
    #expect(!LocationWatch.isManualChange(previousDistrictId: "2", districtId: "2", source: "manual"))
    #expect(!LocationWatch.isManualChange(previousDistrictId: "1", districtId: "2", source: "auto"))
  }

  // İzmit (Kocaeli) ve İstanbul Kadıköy: ~85 km; İzmit içinde birkaç km.
  private let izmit = (40.7654, 29.9408)
  private let kadikoy = (40.9909, 29.0303)
  private let izmitNear = (40.7800, 29.9800)

  @Test func distanceIsGreatCircleKm() {
    #expect(LocationWatch.distanceKm(izmit.0, izmit.1, izmit.0, izmit.1) == 0)
    let d = LocationWatch.distanceKm(izmit.0, izmit.1, kadikoy.0, kadikoy.1)
    #expect((75.0...90.0).contains(d))
    #expect(abs(d - LocationWatch.distanceKm(kadikoy.0, kadikoy.1, izmit.0, izmit.1)) < 1e-9)
  }

  @Test func resolveIsSkippedOnlyWhenNotMovedAndSameDistrict() {
    let prev = LocationWatch.Resolved(lat: izmit.0, lon: izmit.1, districtId: "9654")
    #expect(LocationWatch.needsResolve(nil, lat: izmit.0, lon: izmit.1, currentDistrictId: "9654"))
    #expect(!LocationWatch.needsResolve(prev, lat: izmitNear.0, lon: izmitNear.1, currentDistrictId: "9654"))
    #expect(LocationWatch.needsResolve(prev, lat: kadikoy.0, lon: kadikoy.1, currentDistrictId: "9654"))
    // Kocaeli'ndeyken ayarlardan başka il seçildi: koordinat aynı, ilçe uyuşmuyor.
    #expect(LocationWatch.needsResolve(prev, lat: izmit.0, lon: izmit.1, currentDistrictId: "9300"))
  }

  @Test func decidesSilentUpdateAskOrNothing() {
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "1", source: "manual", declinedDistrictId: nil) == .none)
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "2", source: "auto", declinedDistrictId: "2") == .silentUpdate)
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "2", source: "manual", declinedDistrictId: nil) == .ask)
    // Kaynağı bilinmeyen eski kurulum elle seçilmiş sayılır.
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "2", source: nil, declinedDistrictId: nil) == .ask)
    // "Kalsın" denen ilçe tekrar sorulmaz, başka bir ilçe sorulur.
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "2", source: "manual", declinedDistrictId: "2") == .none)
    #expect(LocationWatch.decide(currentDistrictId: "1", resolvedDistrictId: "3", source: "manual", declinedDistrictId: "2") == .ask)
  }
}
