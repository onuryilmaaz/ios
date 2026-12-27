import Foundation
import SwiftUI
import Testing

@testable import Salah

// MARK: - Yardımcılar

/// Sıkıştırmasız (stored) zip yazar; CRC sıfır (okuyucu CRC'ye bakmaz).
private func storedZip(_ entries: [(name: String, data: Data)]) -> Data {
  var out = Data()
  var central = Data()
  func le16(_ v: Int) -> Data { Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
  func le32(_ v: Int) -> Data { le16(v & 0xFFFF) + le16((v >> 16) & 0xFFFF) }
  for entry in entries {
    let name = Data(entry.name.utf8)
    let offset = out.count
    out += le32(0x0403_4b50) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0) + le32(0) + le32(entry.data.count) + le32(entry.data.count)
    out += le16(name.count) + le16(0) + name + entry.data
    central += le32(0x0201_4b50) + le16(20) + le16(20) + le16(0x0800) + le16(0) + le16(0) + le16(0) + le32(0) + le32(entry.data.count) + le32(entry.data.count)
    central += le16(name.count) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + name
  }
  let directoryOffset = out.count
  out += central
  out += le32(0x0605_4b50) + le16(0) + le16(0) + le16(entries.count) + le16(entries.count) + le32(central.count) + le32(directoryOffset) + le16(0)
  return out
}

private struct PackFetcher: ReciteModelFetching {
  enum Mode { case succeed(Data), fail, hang }
  var mode: Mode

  func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
    switch mode {
    case .succeed(let data):
      progress(0.5)
      try data.write(to: destination)
      progress(1)
    case .fail: throw URLError(.notConnectedToInternet)
    case .hang: try await Task.sleep(for: .seconds(30))
    }
  }
}

private func tempDirectory() -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("diyanet-test-\(UUID().uuidString)", isDirectory: true)
  try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func sha(_ data: Data) -> String {
  let file = tempDirectory().appendingPathComponent("x")
  try? data.write(to: file)
  return ReciteModelStore.sha256(of: file) ?? ""
}

private func tile(_ ar: String, sound: String? = "diyanet/x/a.m4a", header: Bool = false) -> String {
  #"{"ar":"\#(ar)","sound":\#(sound.map { "\"\($0)\"" } ?? "null"),"header":\#(header)}"#
}

/// Tek bölüm / ders / alt ders içeren küçük veri (`part` Okumayı öğren'de `elifba`).
private func smallData(tiles: [String]) throws -> DiyanetData {
  let rows = tiles.map { #"{"tiles":[\#($0)]}"# }.joined(separator: ",")
  let json = #"{"parts":[{"key":"elifba","chapters":[{"key":"c","number":1,"title":{"tr":"C"},"lessons":[{"key":"l","title":{"tr":"L"},"groups":[{"rows":[\#(rows)]}]}]}]}]}"#
  return try #require(LearnCatalog.decode(DiyanetData.self, from: Data(json.utf8)))
}

/// `smallData` için katalog: tek Okumayı öğren ünitesi (`elifba/c`).
private let smallCatalog = LearnCatalogData(
  version: 1,
  courses: [LearnCatalogData.Course(id: "elifba", order: 1, units: [LearnCatalogData.Unit(id: "elifba:c", order: 1, source: .diyanet(chapter: "elifba/c", tajweed: []))])])

// MARK: - Veri ve plan

struct LearnDiyanetDataTests {
  @Test func fileDecodesFourPartsAndNinetyOneSubLessons() throws {
    let data = try #require(LearnCatalog.diyanet)
    #expect(data.parts.map(\.key) == ["on-soz-giris", "elifba", "tecvid", "ekler"])
    #expect(data.parts.reduce(0) { $0 + $1.chapters.count } == 34)
    #expect(data.parts.flatMap(\.chapters).reduce(0) { $0 + $1.lessons.count } == 91)
  }

  @Test func sectionsPartitionAllSubLessons() throws {
    let elifba = LearnDiyanetPlan.order(.elifba), tajweed = LearnDiyanetPlan.order(.tajweed)
    #expect(elifba.count == 38 && tajweed.count == 53)
    #expect(Set(elifba + tajweed).count == 91)
    #expect(elifba.first == "on-soz/on-soz" && elifba.last == "son-soz/son-soz")
    #expect(tajweed.first == "zamir/uzatildigi-konumlar" && tajweed.last == "uygulama/bakara-suresi-285-286")
    // Mushaf işaretleri uygulama gruplarından önce.
    let signs = try #require(tajweed.firstIndex(of: "mushaflarda-yer-alan-isaretler/mushaflarda-yer-alan-isaretler"))
    #expect(signs == tajweed.firstIndex(of: "uygulama/fatiha-suresi")! - 1)
    #expect(LearnCatalog.lessonCount(.elifba) == 38 && LearnCatalog.lessonCount(.tajweed) == 53)
  }

  @Test func lockOrderFollowsTheList() {
    let order = LearnDiyanetPlan.order(.elifba)
    #expect(LearnLessonRules.isUnlocked(order[0], order: order) { _ in .notStarted })
    #expect(!LearnLessonRules.isUnlocked(order[1], order: order) { _ in .inProgress })
    #expect(LearnLessonRules.isUnlocked(order[1], order: order) { $0 == order[0] ? .passed : .notStarted })
    #expect(!LearnLessonRules.isUnlocked(order[2], order: order) { $0 == order[0] ? .passed : .notStarted })
  }

  @Test func chapterHeadingAddsMissingNumber() throws {
    let entries = LearnDiyanetPlan.chapters(.elifba)
    let letters = try #require(entries.first { $0.chapter.key == "harfler" })
    #expect(LearnDiyanetPlan.heading(letters, section: .elifba, language: "tr") == "1. Harfler")
    let damme = try #require(entries.first { $0.chapter.key == "damme" })
    #expect(LearnDiyanetPlan.heading(damme, section: .elifba, language: "tr").hasPrefix("8. DERS"))
    let tecvid = try #require(LearnDiyanetPlan.chapters(.tajweed).first)
    #expect(!LearnDiyanetPlan.heading(tecvid, section: .tajweed, language: "tr").hasPrefix("14"))
  }

  @Test func textFallsBackToEnglishThenTurkish() {
    #expect(LearnCatalog.text(["tr": "t", "en": "e"], language: "de") == "e")
    #expect(LearnCatalog.text(["tr": "t"], language: "de") == "t")
    #expect(LearnCatalog.text(["tr": "t", "de": "d"], language: "de") == "d")
  }
}

// MARK: - Ses yolu

struct DiyanetSoundTests {
  @Test @MainActor func pathResolvesUnderApplicationSupportWithPrefix() throws {
    let root = tempDirectory()
    let file = root.appendingPathComponent("diyanet/elifba/a.m4a")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: file)
    #expect(DiyanetSound.url("diyanet/elifba/a.m4a", root: root, debugDir: nil)?.path == file.path)
    #expect(DiyanetSound.url("diyanet/elifba/yok.m4a", root: root, debugDir: nil) == nil)
    #expect(LearnAudio.diyanet("diyanet/elifba/yok.m4a").needsPack)
    #expect(!LearnAudio.remote(URL(string: "https://x.test/a.mp3")!).needsPack)
  }

  @Test @MainActor func localFolderDropsThePrefix() throws {
    let local = tempDirectory()
    let file = local.appendingPathComponent("tecvid/kalkale/btn_1.m4a")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: file)
    #expect(DiyanetSound.url("diyanet/tecvid/kalkale/btn_1.m4a", root: tempDirectory(), debugDir: local.path)?.path == file.path)
    #expect(DiyanetSound.url("diyanet/tecvid/kalkale/btn_2.m4a", root: tempDirectory(), debugDir: local.path) == nil)
  }

  @Test func packsFileHasBothPacks() {
    let packs = DiyanetPackCatalog.packs
    #expect(packs[.okuma]?.files == 1273 && packs[.tecvid]?.files == 732)
    #expect(packs[.okuma]?.sizeLabel == "20 MB" && packs[.tecvid]?.sizeLabel == "20 MB")
    #expect(packs.values.allSatisfy { $0.sha256.count == 64 && $0.url.hasPrefix("https://salah-app.com/packs/") })
  }
}

// MARK: - Zip

struct DiyanetZipTests {
  @Test func extractsStoredEntriesAndListsThem() throws {
    let zip = tempDirectory().appendingPathComponent("p.zip")
    try storedZip([("diyanet/a/b.m4a", Data("one".utf8)), ("diyanet/a/c/ü.m4a", Data("two".utf8)), ("diyanet/d/", Data())]).write(to: zip)
    let out = tempDirectory()
    let written = try DiyanetZip.extract(zip, to: out)
    #expect(written == ["diyanet/a/b.m4a", "diyanet/a/c/ü.m4a"])
    #expect(try String(contentsOf: out.appendingPathComponent("diyanet/a/b.m4a"), encoding: .utf8) == "one")
    #expect(try String(contentsOf: out.appendingPathComponent("diyanet/a/c/ü.m4a"), encoding: .utf8) == "two")
  }

  @Test func rejectsUnsafeAndForeignPaths() throws {
    for name in ["../evil.m4a", "diyanet/../../evil.m4a", "/abs.m4a", "other/a.m4a"] {
      let zip = tempDirectory().appendingPathComponent("p.zip")
      try storedZip([(name, Data("x".utf8))]).write(to: zip)
      let out = tempDirectory()
      #expect(throws: DiyanetZip.Failure.self) { try DiyanetZip.extract(zip, to: out) }
      #expect(!FileManager.default.fileExists(atPath: out.deletingLastPathComponent().appendingPathComponent("evil.m4a").path))
    }
  }

  @Test func rejectsGarbage() throws {
    let zip = tempDirectory().appendingPathComponent("p.zip")
    try Data("not a zip at all, definitely not".utf8).write(to: zip)
    #expect(throws: DiyanetZip.Failure.self) { try DiyanetZip.extract(zip, to: tempDirectory()) }
  }

  /// Gerçek paketler bu makinedeyse (web-salah/public/packs): SHA diyanet-packs.json ile aynı ve bütün dosyalar açılır.
  @Test @MainActor func realPacksMatchTheManifestWhenPresent() throws {
    let dir = URL(fileURLWithPath: "/Users/onur/Desktop/salah/web-salah/public/packs", isDirectory: true)
    for (id, name) in [(DiyanetPackID.okuma, "diyanet-okuma-v1.zip"), (.tecvid, "diyanet-tecvid-v1.zip"), (.prayer, DiyanetPackCatalog.packs[.prayer]?.url.components(separatedBy: "/").last ?? "missing.zip")] {
      let zip = dir.appendingPathComponent(name)
      guard FileManager.default.fileExists(atPath: zip.path), let info = DiyanetPackCatalog.packs[id] else { continue }
      #expect(ReciteModelStore.sha256(of: zip) == info.sha256)
      let out = tempDirectory()
      let files = try DiyanetZip.extract(zip, to: out)
      #expect(files.count == info.files)
      // Plandaki her ses yolu paketlerden birinde var (ikisi de açılınca); burada yalnız bu paketin dosyaları bakılır.
      for path in files.prefix(20) { #expect(DiyanetSound.url(path, root: out, debugDir: nil) != nil) }
    }
  }
}

// MARK: - Paket durum makinesi

@MainActor
struct DiyanetPackStoreTests {
  private func store(_ mode: PackFetcher.Mode, sha: String, root: URL = tempDirectory()) -> DiyanetPackStore {
    DiyanetPackStore(
      root: root, packs: [.okuma: DiyanetPackInfo(url: "https://example.test/okuma.zip", size: 1, sha256: sha, files: 1)], fetcher: PackFetcher(mode: mode), debugDir: nil)
  }

  @Test func successfulDownloadExtractsAndBecomesReady() async throws {
    let zip = storedZip([("diyanet/elifba/a.m4a", Data("aa".utf8)), ("diyanet/giris/b.m4a", Data("bb".utf8))])
    let root = tempDirectory()
    let store = store(.succeed(zip), sha: sha(zip), root: root)
    #expect(store.state(.okuma) == .missing && !store.anyReady)
    store.download(pack: .okuma)
    #expect(store.state(.okuma) == .downloading(0))
    await store.waitForDownload(pack: .okuma)
    #expect(store.state(.okuma) == .ready && store.anyReady)
    #expect(DiyanetSound.url("diyanet/elifba/a.m4a", root: root, debugDir: nil) != nil)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("diyanet-download-okuma.zip").path))
    // Yeni açılışta durum işaretten okunur.
    let again = DiyanetPackStore(root: root, packs: store.packs, fetcher: PackFetcher(mode: .fail), debugDir: nil)
    #expect(again.state(.okuma) == .ready)
    #expect(await again.installedBytes(.okuma) == 4)
    store.deleteAll()
    #expect(store.state(.okuma) == .missing && DiyanetSound.url("diyanet/elifba/a.m4a", root: root, debugDir: nil) == nil)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("diyanet/elifba").path))
  }

  @Test func shaMismatchFailsAndLeavesNothing() async throws {
    let zip = storedZip([("diyanet/elifba/a.m4a", Data("aa".utf8))])
    let root = tempDirectory()
    let store = store(.succeed(zip), sha: String(repeating: "0", count: 64), root: root)
    store.download(pack: .okuma)
    await store.waitForDownload(pack: .okuma)
    #expect(store.state(.okuma) == .failed(.verification))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("diyanet-download-okuma.zip").path))
    #expect(DiyanetSound.url("diyanet/elifba/a.m4a", root: root, debugDir: nil) == nil)
  }

  @Test func networkFailureCanRetryAndCancelReturnsToMissing() async throws {
    let store = store(.fail, sha: String(repeating: "0", count: 64))
    store.download(pack: .okuma)
    await store.waitForDownload(pack: .okuma)
    #expect(store.state(.okuma) == .failed(.network))
    store.download(pack: .okuma)
    #expect(store.state(.okuma) == .downloading(0))
    store.cancel(pack: .okuma)
    #expect(store.state(.okuma) == .missing)
  }

  @Test func cancelWhileHangingEndsMissing() async throws {
    let store = store(.hang, sha: String(repeating: "0", count: 64))
    store.download(pack: .okuma)
    store.cancel(pack: .okuma)
    await store.waitForDownload(pack: .okuma)
    #expect(store.state(.okuma) == .missing)
  }

  @Test func corruptZipWithRightShaFailsAsStorage() async throws {
    let junk = Data("junk bytes that are not a zip file at all".utf8)
    let store = store(.succeed(junk), sha: sha(junk))
    store.download(pack: .okuma)
    await store.waitForDownload(pack: .okuma)
    #expect(store.state(.okuma) == .failed(.storage))
  }

  @Test func debugFolderMakesPacksReadyWithoutDownload() {
    let store = DiyanetPackStore(root: tempDirectory(), packs: [:], fetcher: PackFetcher(mode: .fail), debugDir: "/tmp/anything")
    #expect(DiyanetPackID.allCases.allSatisfy { store.isReady($0) } && !store.anyReady)
    store.download(pack: .okuma)
    #expect(store.state(.okuma) == .ready)
  }
}

// MARK: - Karolar ve alıştırma

@MainActor
struct LearnDiyanetBuilderTests {
  private func ref(_ id: String, _ section: LearnSection) throws -> DiyanetLessonRef {
    try #require(LearnDiyanetPlan.ref(id, section: section))
  }

  /// İşaret parantezleri ekrana çıkmaz; hareke parantezden hemen sonra gelse de (İdğam dersleri).
  @Test func markedArabicNeverShowsBraces() throws {
    var seen = 0
    for section in [LearnSection.elifba, .tajweed] {
      for ref in LearnDiyanetPlan.lessons(section) {
        for marked in ref.tiles.compactMap(\.arMarked) where marked.contains("{") || marked.unicodeScalars.contains("{") {
          let shown = learnMarkedArabic(marked, size: 20, color: .black, accent: .green)
          #expect(!shown.unicodeScalars.contains { $0 == "{" || $0 == "}" }, "\(ref.id): \(marked)")
          #expect(shown.runs.count > 0)
          seen += 1
        }
      }
    }
    #expect(seen > 100)
  }

  /// Hiçbir metin İngilizcede Türkçeye düşmez; mushaf işaretlerinin açıklaması 14 dilde var.
  @Test func everyTextIsTranslated() throws {
    let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: #require(Bundle.main.url(forResource: "diyanet-elifba", withExtension: "json"))))
    var tables = 0
    func walk(_ value: Any) {
      if let map = value as? [String: Any] {
        if let tr = map["tr"] as? String, !tr.isEmpty {
          tables += 1
          for language in AppLanguage.allCases { #expect((map[language.rawValue] as? String)?.isEmpty == false, "\(language.rawValue): \(tr)") }
        }
        map.values.forEach(walk)
      } else if let list = value as? [Any] { list.forEach(walk) }
    }
    walk(raw)
    #expect(tables > 400)
  }

  @Test func turkishLengthMarkIsDrawnAsSmallWaw() {
    #expect(QuranFont.text("\u{062F}\u{064E}\u{0627}\u{0648}\u{064F}\u{06EB}\u{062F}").unicodeScalars.contains("\u{06E5}"))
  }

  /// "Yazılışı / Okunuşu" satırının iki karosu aynı okunur: aynı soruda ikisi birden şık olmaz.
  @Test func writtenAndSpokenPairIsNeverInOneQuestion() throws {
    var checked = 0
    for ref in LearnDiyanetPlan.lessons(.tajweed) {
      let rows = LearnDiyanetBuilder.pairRows(ref)
      guard !rows.isEmpty else { continue }
      let row = Dictionary(LearnDiyanetBuilder.candidates(ref).map { ($0.arabic, rows[$0.index]) }, uniquingKeysWith: { a, _ in a })
      for case .choice(let choice) in LearnDiyanetBuilder.exercise(ref) {
        let answer = choice.options[choice.correct].arabic ?? ""
        let same = choice.options.filter { row[$0.arabic ?? ""] == row[answer] }
        #expect(same.count == 1, "\(ref.id): \(answer)")
        checked += 1
      }
    }
    #expect(checked > 20)
  }

  /// Şıklar aynı türden: harflerin arasında tek kelime durursa cevap biçiminden belli olur.
  @Test func optionsDoNotRevealTheAnswerByShape() throws {
    for id in ["harfler/sekilleri", "harfler/pekistirme"] {
      let steps = try LearnDiyanetBuilder.exercise(ref(id, .elifba))
      let choices = steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
      #expect(choices.count >= 4)
      for choice in choices {
        #expect(choice.options.allSatisfy { LearnDiyanetBuilder.letterCount($0.arabic ?? "") > 1 })
        #expect(Set(choice.options.map { LearnDiyanetBuilder.isWord($0.arabic ?? "") }).count == 1)
      }
    }
    #expect(LearnDiyanetBuilder.letterCount("هـ") == 1)
    #expect(LearnDiyanetBuilder.letterCount("بَ") == 1)
  }

  @Test func boardKeepsHeadersMarkedLettersAndRhythm() throws {
    let letters = try LearnDiyanetBuilder.board(ref("harfler/harfler", .elifba), language: "tr")
    #expect(letters.title == "Harfler" && letters.groups.count == 1)
    let row = try #require(letters.groups.first?.rows.first)
    #expect(row.tiles.count == 5 && row.tiles.allSatisfy { $0.audio != nil })
    #expect(letters.groups.first?.ritmik == .diyanet("diyanet/elifba/harfler/harfler/harfler_ritmik.m4a"))
    if case .arabic(let text, _) = row.tiles[0].content { #expect(text == "ا") } else { Issue.record("Arapça karo bekleniyordu") }

    let fetha = try LearnDiyanetBuilder.board(ref("fetha/fetha", .elifba), language: "tr")
    #expect(fetha.groups.flatMap(\.rows).contains { $0.ritmik != nil })

    let shapes = try LearnDiyanetBuilder.board(ref("harfler/sekilleri", .elifba), language: "tr")
    let header = try #require(shapes.groups.first?.rows.first?.tiles.first)
    #expect(header.header)
    if case .label(let text) = header.content { #expect(text == "Harf") } else { Issue.record("başlık karosu metin olmalı") }
    let word = try #require(shapes.groups.first?.rows.dropFirst().first?.tiles.dropFirst().first)
    if case .arabic(_, let marked) = word.content { #expect(marked?.contains("{") == true) } else { Issue.record("işaretli Arapça bekleniyordu") }
    // Dil yoksa İngilizce açıklama.
    #expect(try LearnDiyanetBuilder.board(ref("harfler/sekilleri", .elifba), language: "xx").description?.contains("Arabic") == true)
  }

  @Test func imageTilesResolveAndEmptyFallbackBecomesSpeaker() throws {
    let sedde = try LearnDiyanetBuilder.board(ref("sedde/sedde", .elifba), language: "tr")
    #expect(sedde.titleImage == "baslik/12_sedde.png")
    let seddeTiles = sedde.groups.flatMap(\.rows).flatMap(\.tiles)
    let seddeImages = seddeTiles.compactMap { tile -> String? in if case .image(let rel, nil) = tile.content { rel } else { nil } }
    #expect(seddeImages.count == 9 && seddeImages.allSatisfy { DiyanetImage.isTwoColorDiagram($0) && DiyanetImage.url($0) != nil })

    let med = try LearnDiyanetBuilder.board(ref("meddi-tabii-muttasil-munfasil/meddi-tabii-muttasil-munfasil", .tajweed), language: "tr")
    let medImages = med.groups.flatMap(\.rows).flatMap(\.tiles).compactMap { tile -> String? in if case .image(let rel, nil) = tile.content { rel } else { nil } }
    #expect(medImages.count == 7 && medImages.allSatisfy { !DiyanetImage.isTwoColorDiagram($0) && DiyanetImage.url($0) != nil })

    let signs = try LearnDiyanetBuilder.board(ref("mushaflarda-yer-alan-isaretler/mushaflarda-yer-alan-isaretler", .tajweed), language: "tr")
    let hybrid = signs.groups.flatMap(\.rows).flatMap(\.tiles).compactMap { tile -> (String, String)? in
      if case .image(let rel, let label?) = tile.content { (rel, label) } else { nil }
    }
    #expect(hybrid.count == 1 && hybrid[0].0 == "uc_nokta.png" && DiyanetImage.url(hybrid[0].0) != nil)
    #expect(DiyanetImage.stripLeadingSign("⁞ — Üç nokta") == "Üç nokta")
    #expect(DiyanetImage.stripLeadingSign("⁞ - Three dots") == "Three dots")

    // Görselsiz ve metinsiz karo yine ses simgesine düşer.
    let emptyRaw = DiyanetData.Tile(ar: "", sound: "diyanet/x.m4a", header: false, text: nil, arMarked: nil, image: nil)
    #expect(LearnDiyanetBuilder.tile(emptyRaw, id: "e", language: "tr").content == .speaker)

    let silent = try LearnDiyanetBuilder.board(ref("kesranin-uzatilmasi/karsilastirma", .elifba), language: "tr").groups.flatMap(\.rows).flatMap(\.tiles)
    #expect(silent.allSatisfy { $0.audio != nil || $0.header })
  }

  /// Karşılaştırmada her biçim kendi kaydını çalar; kelime sesi kelimenin sırasındaki dosyadır.
  @Test func audioMatchesWhatIsShown() throws {
    for id in ["fethanin-uzatilmasi", "fetha-tenvin", "kesranin-uzatilmasi", "kesranin-tenvini", "dammenin-uzatilmasi", "dammenin-tenvini"] {
      let pool = LearnDiyanetBuilder.candidates(try ref("\(id)/karsilastirma", .elifba))
      #expect(pool.count >= 56, "\(id)")
      #expect(Set(pool.map(\.sound)).count == pool.count, "\(id)")
      #expect(!pool.contains { $0.sound.contains("karsilastirma") })
    }
    let url = try #require(Bundle.main.url(forResource: "learn-quran-words", withExtension: "json"))
    let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let verses = try #require(root["verses"] as? [String: [[String: Any]]])
    for (key, words) in verses {
      let ref = key.split(separator: ":").compactMap { Int($0) }
      for word in words {
        guard let audio = word["audio"] as? String, let position = word["position"] as? Int else { continue }
        #expect(audio == String(format: "learnwords/%03d_%03d_%03d.mp3", ref[0], ref[1], position))
      }
    }
  }

  @Test func allDiyanetImagesExistInBundleAndRichTextParses() throws {
    let data = try #require(LearnCatalog.diyanet)
    var titleCount = 0, tileCount = 0, inlineCount = 0
    for part in data.parts {
      for chapter in part.chapters {
        for lesson in chapter.lessons {
          if let raw = lesson.titleImage {
            titleCount += 1
            #expect(DiyanetImage.url(raw) != nil, "missing titleImage: \(raw)")
          }
          for desc in lesson.description?.values ?? [:].values {
            for seg in LearnDiyanetBuilder.richSegments(desc) {
              if case .image(let rel) = seg {
                inlineCount += 1
                #expect(DiyanetImage.url(rel) != nil, "missing inline image: \(rel)")
              }
            }
          }
          for group in lesson.groups ?? [] {
            for row in group.rows ?? [] {
              for tile in row.tiles {
                if let raw = tile.image {
                  tileCount += 1
                  #expect(DiyanetImage.url(raw) != nil, "missing tile image: \(raw)")
                }
              }
            }
          }
        }
      }
    }
    #expect(titleCount == 11 && tileCount == 17 && inlineCount >= 1)
    #expect(
      LearnDiyanetBuilder.richSegments("a **b** ⟦img:/elifba/data/img/ders/eb/12/fe_uz_1.png⟧ ⟦red:nn⟧ c")
        == [.plain("a "), .bold("b"), .plain(" "), .image("ders/eb/12/fe_uz_1.png"), .plain(" "), .accent("nn"), .plain(" c")])
  }

  @Test func verseGroupsCarrySoundAndSplitWordsOnlyWhenTheyDiffer() throws {
    let fatiha = try LearnDiyanetBuilder.board(ref("uygulama/fatiha-suresi", .tajweed), language: "tr")
    let verses = try #require(fatiha.groups.first?.verses)
    #expect(verses.count == 7 && verses.allSatisfy { $0.audio != nil && $0.words.isEmpty })
    // Kalkale ayetlerinde kelime sesi yok: ayet tek parça.
    let kalkale = try LearnDiyanetBuilder.board(ref("kalkale/uygulama", .tajweed), language: "tr")
    #expect(kalkale.groups.flatMap(\.verses).allSatisfy { $0.words.isEmpty })
    // Kelimelerin sesi ayetinkinden farklıysa kelimeler ayrı dokunulur.
    let json = #"{"number":1,"ayetNo":1,"sound":"diyanet/v.m4a","ar":"أب","words":[{"ar":"أ","sound":"diyanet/w1.m4a"},{"ar":"ب","sound":"diyanet/w2.m4a"}]}"#
    let raw = try #require(LearnCatalog.decode(DiyanetData.Verse.self, from: Data(json.utf8)))
    let split = LearnDiyanetBuilder.verse(raw, id: "v", language: "tr")
    #expect(split.words.count == 2 && split.words[1].audio == .diyanet("diyanet/w2.m4a") && split.number == 1)
  }

  @Test func exerciseNeedsAtLeastFourDistinctSoundedTiles() throws {
    // Ses yok: alıştırma yok.
    let silent = try smallData(tiles: ["ا", "ب", "ت", "ث", "ج"].map { tile($0, sound: nil) })
    let silentRef = try #require(LearnDiyanetPlan.lessons(.elifba, data: silent, catalog: smallCatalog).first)
    #expect(LearnDiyanetBuilder.exercise(silentRef).isEmpty)
    // 3 sesli karo: yalnız kaydet-karşılaştır.
    let few = try smallData(tiles: ["ا", "ب", "ت"].map { tile($0) })
    let fewSteps = LearnDiyanetBuilder.exercise(try #require(LearnDiyanetPlan.lessons(.elifba, data: few, catalog: smallCatalog).first))
    #expect(fewSteps.count == 1)
    if case .listenRepeat = fewSteps[0] {} else { Issue.record("kaydet-karşılaştır bekleniyordu") }
    // Aynı yazı iki kez sayılmaz; başlık ve sessiz karolar havuza girmez.
    let mixed = try smallData(tiles: [tile("ا"), tile("ا"), tile("ب", header: true), tile("ت", sound: nil), tile("ث"), tile("ج"), tile("ح")])
    #expect(LearnDiyanetBuilder.candidates(try #require(LearnDiyanetPlan.lessons(.elifba, data: mixed, catalog: smallCatalog).first)).map(\.arabic) == ["ا", "ث", "ج", "ح"])
  }

  @Test func everyRealLessonHasFourToEightQuestionsWithFourDistinctOptions() throws {
    for section in [LearnSection.elifba, .tajweed] {
      for ref in LearnDiyanetPlan.lessons(section) {
        let pool = LearnDiyanetBuilder.candidates(ref)
        let steps = LearnDiyanetBuilder.exercise(ref)
        let questions = steps.compactMap { step -> LearnChoiceStep? in if case .choice(let c) = step { c } else { nil } }
        if pool.count < LearnDiyanetBuilder.minPool {
          #expect(questions.isEmpty, "\(ref.id)")
          #expect(steps.count == (pool.isEmpty ? 0 : 1), "\(ref.id)")
          continue
        }
        #expect((4...8).contains(questions.count), "\(ref.id) \(questions.count)")
        for q in questions {
          #expect(q.isValid && q.options.count == 4 && q.audio != nil && q.autoplay, "\(ref.id)")
          #expect(Set(q.options.compactMap(\.arabic)).count == 4, "\(ref.id)")
        }
        // Seçenekler aynı alt dersin karolarından.
        let all = Set(pool.map(\.arabic))
        #expect(questions.allSatisfy { $0.options.allSatisfy { all.contains($0.arabic ?? "") } }, "\(ref.id)")
        // Aynı alt ders her seferinde aynı soruları üretir.
        #expect(LearnDiyanetBuilder.exercise(ref) == steps, "\(ref.id)")
      }
    }
  }

  @Test func readOnlyLessonsPassWithoutQuestions() throws {
    let intro = try ref("on-soz/on-soz", .elifba)
    let lesson = LearnDiyanetBuilder.lesson(intro, section: .elifba, language: "tr")
    #expect(lesson.steps.count == 1 && lesson.steps.allSatisfy(\.isPlayable))
    #expect(LearnLessonSession(lesson: lesson).total == 0)
    #expect(LearnLessonResult(correct: 0, total: 0, duration: 1).passed)
  }

  @Test func elifbaCardsAreTileIDsAndResolve() throws {
    let r = try ref("fetha/fetha", .elifba)
    let ids = LearnDiyanetBuilder.cardIDs(r)
    #expect(!ids.isEmpty && ids.count <= LearnDiyanetBuilder.cardCap && ids.allSatisfy { $0.hasPrefix("eb:fetha/fetha/") })
    let card = try #require(LearnDiyanetBuilder.reviewCard(id: ids[0], data: LearnCatalog.diyanet, language: "tr"))
    #expect(card.arabic?.isEmpty == false && card.audio != nil && card.answer == "Fetha")
    #expect(LearnDiyanetBuilder.reviewCard(id: "eb:fetha/fetha/9999", data: LearnCatalog.diyanet) == nil)
    #expect(LearnDiyanetBuilder.reviewCard(id: "eb:yok/yok/0", data: LearnCatalog.diyanet) == nil)
    #expect(LearnDiyanetBuilder.reviewCard(id: "tj:x:1:1", data: LearnCatalog.diyanet) == nil)
    #expect(LearnProviders.shared.provider(forCard: ids[0])?.section == .elifba)
    // Tecvid dersinin kartları eski `tj:` kartlarıdır, Diyanet karosu kartı yok.
    #expect(LearnDiyanetBuilder.lesson(try ref("kalkale/kalkale", .tajweed), section: .tajweed, language: "tr").reviewCardIDs.isEmpty)
  }
}

// MARK: - Tecvid eşleme tablosu

@MainActor
struct LearnDiyanetTajweedMapTests {
  @Test func tableKeysAreTecvidChaptersAndTargetsExist() throws {
    let diyanet = try #require(LearnCatalog.diyanet)
    let data = try #require(LearnCatalog.tajweed)
    let tecvid = Set(try #require(diyanet.parts.first { $0.key == "tecvid" }).chapters.map(\.key))
    #expect(LearnDiyanetTajweedMap.table.count == 9)
    for (chapter, extras) in LearnDiyanetTajweedMap.table {
      #expect(tecvid.contains(chapter), "\(chapter)")
      for extra in extras {
        let lesson = try #require(data.lessons.first { $0.id == extra.lesson }, "\(extra.lesson)")
        for rule in extra.rules ?? [] { #expect(lesson.rules?.contains(rule) == true, "\(rule)") }
      }
    }
    // Eşleşen her ders grubunun filtreli dersi örnek ve test içerir.
    for chapter in LearnDiyanetTajweedMap.table.keys {
      let lessons = LearnDiyanetTajweedMap.lessons(for: chapter, data: data)
      #expect(lessons.count == LearnDiyanetTajweedMap.table[chapter]?.count)
      #expect(lessons.allSatisfy { !($0.examples ?? []).isEmpty && !($0.tests ?? []).isEmpty }, "\(chapter)")
    }
  }

  @Test func filteredLessonsKeepOnlyTheirRules() throws {
    let data = try #require(LearnCatalog.tajweed)
    let bila = try #require(LearnDiyanetTajweedMap.lessons(for: "idgami-bila-gunne", data: data).first)
    #expect(bila.rules == ["idgham_bila_ghunnah"] && bila.colorClasses == ["idgham_wo_ghunnah"])
    #expect((bila.examples ?? []).allSatisfy { $0.rule == "idgham_bila_ghunnah" } && (bila.tests ?? []).allSatisfy { $0.rule == "idgham_bila_ghunnah" })
    let med = try #require(LearnDiyanetTajweedMap.lessons(for: "meddi-tabii-muttasil-munfasil", data: data).last)
    #expect(med.id == "tajweed_madd_types" && Set(med.rules ?? []) == ["madd_muttasil", "madd_munfasil"])
    #expect((med.examples ?? []).allSatisfy { ["madd_muttasil", "madd_munfasil"].contains($0.rule ?? "") })
    // Süzgeçsiz eşleme dersi olduğu gibi gelir.
    let full = try #require(LearnDiyanetTajweedMap.lessons(for: "kalkale", data: data).first)
    #expect(full.examples?.count == data.lessons.first { $0.id == "tajweed_qalqalah" }?.examples?.count)
    #expect(LearnDiyanetTajweedMap.lessons(for: "ra-harfi", data: data).isEmpty)
  }

  @Test func extrasAreQuestionsAndRecordingOnly() throws {
    let data = try #require(LearnCatalog.tajweed)
    var html = "ٱللَّهُ"
    for cls in Set(data.rules.values.compactMap(\.quranComClass)) { html += " ك<tajweed class=\(cls)>ـَ</tajweed>لِمَة" }
    var verses: [LearnTajweedBuilder.Key: [TajweedSegment]] = [:]
    for lesson in data.lessons { for key in LearnTajweedBuilder.verseKeys(lesson) { verses[key] = TajweedParser.parse(html) } }
    let extras = LearnDiyanetBuilder.tajweedExtras(chapter: "ihfa-izhar", data: data, verses: verses, surahName: { "S\($0)" }, language: "tr")
    #expect(!extras.steps.isEmpty && extras.steps.allSatisfy { if case .info = $0 { false } else { true } })
    #expect(extras.steps.contains { if case .choice = $0 { true } else { false } } || extras.steps.contains { if case .tapInVerse = $0 { true } else { false } })
    #expect(extras.cards.allSatisfy { $0.hasPrefix("tj:") })
    #expect(LearnDiyanetBuilder.tajweedExtras(chapter: "ra-harfi", data: data, verses: verses, surahName: { "\($0)" }).steps.isEmpty)
    // Ders: Diyanet içeriği önce, ek alıştırma sonda; kartlar `tj:`.
    let ref = try #require(LearnDiyanetPlan.ref("ihfa-izhar/uygulama", section: .tajweed))
    let lesson = LearnDiyanetBuilder.lesson(ref, section: .tajweed, extras: extras.steps, extraCards: extras.cards, language: "tr")
    if case .tileBoard = lesson.steps[0] {} else { Issue.record("ilk adım Diyanet içeriği olmalı") }
    #expect(lesson.steps.suffix(extras.steps.count).elementsEqual(extras.steps) && lesson.reviewCardIDs == extras.cards)
  }
}
