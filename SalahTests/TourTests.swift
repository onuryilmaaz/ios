import Foundation
import Testing

@testable import Salah

/// Tur tanımlarının tutarlılığı: "tekrar izle" listesi, çapalar ve metinler. Yeni tur ya da adım eklerken unutulanı yakalar.
@MainActor @Suite struct TourTests {
  private static func flat(_ value: Any, _ prefix: String = "", into out: inout [String: String]) {
    if let dict = value as? [String: Any] {
      for (k, v) in dict { flat(v, prefix + k + ".", into: &out) }
    } else {
      out[String(prefix.dropLast())] = "\(value)"
    }
  }

  private static func locale(_ code: String) throws -> [String: String] {
    let url = try #require(Bundle.main.url(forResource: code, withExtension: "json", subdirectory: "locales"))
    var out: [String: String] = [:]
    flat(try JSONSerialization.jsonObject(with: Data(contentsOf: url)), into: &out)
    return out
  }

  @Test func everyTourIdIsInAllIds() {
    let ids = Set(Tour.allIds)
    #expect(ids.count == Tour.allIds.count, "allIds'de tekrar var")
    for tour in Tour.all {
      #expect(ids.contains(tour.id), "\(tour.id) allIds'de yok")
      for covered in tour.covers { #expect(ids.contains(covered), "\(tour.id) covers: \(covered) allIds'de yok") }
    }
    let defined = Set(Tour.all.map(\.id))
    for id in Tour.allIds { #expect(defined.contains(id), "\(id) için Tour.all'da tanım yok") }
  }

  @Test func skipAllMarksEveryTourDone() {
    TourStore.shared.replayAll()
    for id in Tour.allIds { #expect(LocalStore.string(TourStore.doneKey(id)) != "true") }
    TourStore.markAllDone()
    for id in Tour.allIds { #expect(LocalStore.string(TourStore.doneKey(id)) == "true", "\(id) done değil") }
    // "Tekrar izle" geri alır.
    TourStore.shared.replayAll()
    for id in Tour.allIds { #expect(LocalStore.string(TourStore.doneKey(id)) != "true", "\(id) silinmedi") }
  }

  /// Engelleyici yüzey (açılış animasyonu, bakım, yıl özeti...) varken tur sunulamaz; kalkınca sunulur.
  @Test func blockerPreventsPresentation() {
    #expect(TourStore.canPresent(inline: false, blockers: [], external: false, appActive: true, modalOpen: false))
    #expect(!TourStore.canPresent(inline: false, blockers: ["splash"], external: false, appActive: true, modalOpen: false))
    #expect(!TourStore.canPresent(inline: true, blockers: ["yearStory"], external: false, appActive: true, modalOpen: false))
    #expect(!TourStore.canPresent(inline: false, blockers: [], external: true, appActive: true, modalOpen: false))
    #expect(!TourStore.canPresent(inline: false, blockers: [], external: false, appActive: false, modalOpen: false))
    #expect(!TourStore.canPresent(inline: false, blockers: [], external: false, appActive: true, modalOpen: true))
    #expect(TourStore.canPresent(inline: true, blockers: [], external: false, appActive: true, modalOpen: true))
  }

  @Test func blockUnblockAndCancel() {
    let store = TourStore.shared
    store.block("splash")
    #expect(store.blockers.contains("splash"))
    #expect(store.isBlocked())
    #expect(!store.isBlocked(ignoring: ["splash"]) || TourStore.externalBlocked)
    store.unblock("splash")
    #expect(!store.blockers.contains("splash"))
    // Etkin tur yokken iptal zararsız; done yazılmaz.
    store.cancel()
    #expect(store.tour == nil)
  }

  @Test func everyStepHasTextInTrEnAr() throws {
    let locales = try ["tr", "en", "ar"].map { try ($0, Self.locale($0)) }
    for tour in Tour.all {
      for step in tour.steps {
        for (code, strings) in locales {
          for part in ["title", "body"] {
            let key = "tour.\(step.text).\(part)"
            #expect(strings[key]?.isEmpty == false, "\(code) \(key) eksik (\(tour.id))")
          }
        }
      }
    }
  }

  /// Her adımın çapa kimliği kaynakta bir yerde işaretlenmiş olmalı (adı değişen çapa adımı sessizce düşürürdü).
  @Test func everyAnchorIsMarkedInSource() throws {
    // ios/ kökü: ana uygulama ve ek hedefler (PrayerLock) birlikte taranır; testler hariç.
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
    var source = ""
    for case let url as URL in walker where url.pathExtension == "swift" && url.lastPathComponent != "Tour.swift" && !url.path.contains("/SalahTests/") && !url.path.contains("/Vendor/") {
      source += (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
    // Kaynak klasörü bu ortamda okunamıyorsa (cihaz testi) denetim atlanır.
    guard !source.isEmpty else { return }
    let anchors = Set(Tour.all.flatMap(\.steps).map(\.anchor)).subtracting([Tour.tabBarAnchor])
    for anchor in anchors { #expect(source.contains("\"\(anchor)\""), "\(anchor) çapası kaynakta işaretli değil") }
  }

  @Test func visibleStepsFilterAndOrder() {
    let screen = CGRect(x: 0, y: 0, width: 400, height: 800)
    let anchors: [String: CGRect] = [
      "a": CGRect(x: 0, y: 100, width: 100, height: 50),
      "b": CGRect(x: 0, y: 900, width: 100, height: 50),  // ekran dışı, kaydırılan
      "c": CGRect(x: 0, y: 500, width: 100, height: 50),
      "d": CGRect(x: 0, y: 1200, width: 100, height: 50),  // ekran dışı, kaydırılmayan: elenir
      "e": .zero,  // boş: elenir
    ]
    let steps: [Tour.Step] = [
      .init(anchor: "a", icon: "x"),
      .init(anchor: "b", icon: "x", scroll: true),
      .init(anchor: "c", icon: "x", scroll: true),
      .init(anchor: "d", icon: "x"),
      .init(anchor: "e", icon: "x", scroll: true),
      .init(anchor: "missing", icon: "x", scroll: true),
    ]
    #expect(TourStore.visibleSteps(steps, anchors: anchors, screen: screen).map(\.anchor) == ["a", "c", "b"])
  }
}
