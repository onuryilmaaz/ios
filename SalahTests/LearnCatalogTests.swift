import Foundation
import Testing

@testable import Salah

private func tempDirectory() -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("learn-catalog-test-\(UUID().uuidString)", isDirectory: true)
  try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func sha(_ data: Data) -> String {
  let file = tempDirectory().appendingPathComponent("x")
  try? data.write(to: file)
  return ReciteModelStore.sha256(of: file) ?? ""
}

private func decode(_ json: String) throws -> LearnCatalogData {
  try #require(LearnCatalog.decode(LearnCatalogData.self, from: Data(json.utf8)))
}

private let attributionsJSON = Data(#"[{"name":"Yeni Kaynak","license":"MIT","link":"https://example.com"}]"#.utf8)

private struct FakeFetcher: LearnCatalogFetching {
  var catalog: LearnCatalogData?
  var contents: [String: Data] = [:]
  func catalog(ifNoneMatch etag: String?) async throws -> LearnCatalogData? { catalog }
  func content(_ key: String) async throws -> Data {
    guard let data = contents[key] else { throw URLError(.fileDoesNotExist) }
    return data
  }
}

@MainActor
struct LearnCatalogTests {
  /// Gömülü katalog yeniden üretim betiğinin çıktısıyla aynı olmalı (içerik dosyaları değişince `sh scripts/gen-learn-catalog.sh`).
  @Test func generateCatalog() throws {
    let generated = try LegacyLearnPlan.makeCatalog()
    if ProcessInfo.processInfo.environment["GEN_LEARN_CATALOG"] == "1" {
      let data = try LegacyLearnPlan.encode(generated)
      let out = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Salah/Resources/learn-catalog.json")
      try data.write(to: out)
    } else {
      #expect(generated == LearnCatalogStore.loadBundled(), "learn-catalog.json eski: sh scripts/gen-learn-catalog.sh")
    }
  }

  // MARK: Gömülü katalog

  @Test func bundledCatalogDecodes() throws {
    let catalog = LearnCatalogStore.loadBundled()
    #expect(catalog.version == 2 && catalog.wordAudioBase == "https://salah-app.com/audio/")
    #expect(catalog.courses.flatMap(\.units).allSatisfy { $0.lessonIds == $0.lessons.map(\.id) })
    #expect(catalog.visibleCourses.map(\.id) == ["elifba", "tajweed", "words", "recite"])
    #expect(catalog.units(.elifba).count == 16 && catalog.units(.tajweed).count == 18 && catalog.units(.words).count == 18 && catalog.units(.recite).count == 1)
    #expect(catalog.courses.allSatisfy { $0.access == .free && $0.published && $0.units.allSatisfy { $0.access == .free && $0.published && $0.source != nil } })
    #expect(catalog.units(.elifba).reduce(0) { $0 + $1.lessons.count } == 38 && catalog.units(.tajweed).reduce(0) { $0 + $1.lessons.count } == 53)
    #expect(catalog.units(.words).reduce(0) { $0 + $1.lessons.count } == 50)
    #expect(Set(catalog.content.keys) == Set(LearnContentKey.all))
    #expect(catalog.packs.keys.sorted() == ["okuma", "prayer", "tecvid"] && catalog.reciteModel?.sha256 == ReciteModel.sha256)
    #expect(catalog.tajweedTable.count == 9)
    // Kanonik Tecvid sırası: işaretler uygulamadan önce.
    let ids = catalog.units(.tajweed).map(\.id)
    let marks = try #require(ids.firstIndex(of: "tajweed:mushaflarda-yer-alan-isaretler")), practice = try #require(ids.firstIndex(of: "tajweed:uygulama"))
    #expect(marks + 1 == practice && practice == ids.count - 1)
  }

  @Test func bundledShaMatchesBundledFiles() throws {
    let catalog = LearnCatalogStore.loadBundled()
    for key in LearnContentKey.all {
      let url = try #require(Bundle.main.url(forResource: key, withExtension: "json"))
      let info = try #require(catalog.content[key])
      #expect(ReciteModelStore.sha256(of: url) == info.sha256, "\(key)")
      #expect((try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) == info.size, "\(key)")
    }
    for (id, info) in DiyanetPackCatalog.packs { #expect(catalog.packs[id.rawValue] == info) }
  }

  @Test func catalogRoundTripsThroughJSON() throws {
    let catalog = LearnCatalogStore.loadBundled()
    let data = try JSONEncoder().encode(catalog)
    #expect(try JSONDecoder().decode(LearnCatalogData.self, from: data) == catalog)
  }

  // MARK: Hoşgörülü çözücü

  @Test func unknownSourceTypeIsSkipped() throws {
    let catalog = try decode(
      """
      {"version":2,"courses":[{"id":"words","order":1,"access":"free","published":true,"units":[
        {"id":"words:a","order":2,"access":"free","published":true,"source":{"type":"words-prayer","group":"fatiha","lessonSize":8}},
        {"id":"words:video","order":1,"access":"free","published":true,"source":{"type":"video","url":"x"}},
        {"id":"words:nosource","order":3,"access":"free","published":true},
        {"order":4},
        {"id":"words:b","order":5,"source":{"type":"words-frequent","fromRank":1,"toRank":10}}
      ]}]}
      """)
    #expect(catalog.units(.words).map(\.id) == ["words:a", "words:b"])
    #expect(catalog.courses[0].units.count == 4)  // kimliksiz öğe atıldı, bilinmeyen kaynaklı ünite durur ama gösterilmez
    if case .wordsFrequent(_, _, let size) = catalog.units(.words)[1].source { #expect(size == 10) } else { Issue.record("sık kelime kaynağı bekleniyordu") }
  }

  @Test func unpublishedIsHidden() throws {
    let catalog = try decode(
      """
      {"version":1,"courses":[
        {"id":"elifba","order":2,"published":false,"units":[{"id":"elifba:x","order":1,"source":{"type":"diyanet","chapter":"elifba/x"}}]},
        {"id":"words","order":1,"units":[
          {"id":"words:a","order":1,"published":false,"source":{"type":"words-prayer","group":"fatiha"}},
          {"id":"words:b","order":2,"source":{"type":"words-prayer","group":"s112"}}]}
      ]}
      """)
    #expect(catalog.visibleCourses.map(\.id) == ["words"])
    #expect(catalog.units(.elifba).isEmpty)
    #expect(catalog.units(.words).map(\.id) == ["words:b"])
    #expect(LearnPath.units(.elifba, catalog: catalog).isEmpty)
  }

  @Test func tajweedSourceAcceptsSingleLessonAndExtras() throws {
    let catalog = try decode(
      """
      {"version":1,"courses":[{"id":"tajweed","order":1,"units":[
        {"id":"tajweed:a","order":1,"source":{"type":"diyanet","chapter":"tecvid/a","tajweedLesson":"tajweed_qalqalah"}},
        {"id":"tajweed:b","order":2,"source":{"type":"diyanet","chapter":"tecvid/b","tajweedExtras":[{"lesson":"tajweed_madd_types","rules":["madd_lazim"]}]}}
      ]}]}
      """)
    let table = LearnDiyanetTajweedMap.table(in: catalog)
    #expect(table["a"] == [.init(lesson: "tajweed_qalqalah", rules: nil)])
    #expect(table["b"] == [.init(lesson: "tajweed_madd_types", rules: ["madd_lazim"])])
  }

  // MARK: Kilit

  @Test func lockedMatrix() {
    for access in [LearnAccess.free, .premium] {
      for enforced in [false, true] {
        for premium in [false, true] {
          let expected = access == .premium && enforced && !premium
          #expect(LearnAccessRule.isLocked(access: access, enforced: enforced, isPremium: premium) == expected)
          // Sunucu `locked` gönderirse o geçerlidir.
          #expect(LearnAccessRule.isLocked(access: access, serverLocked: true, enforced: enforced, isPremium: premium))
          #expect(!LearnAccessRule.isLocked(access: access, serverLocked: false, enforced: enforced, isPremium: premium))
        }
      }
    }
  }

  @Test func accessCascadesFromCourseToUnitToLesson() {
    let units = [
      LearnCatalogData.Unit(
        id: "words:a", order: 1, source: .wordsPrayer(group: "fatiha", lessonSize: 8),
        lessons: [.init(id: "l1"), .init(id: "l2", access: .premium)]),
      LearnCatalogData.Unit(id: "words:b", order: 2, access: .premium, source: .wordsPrayer(group: "s112", lessonSize: 8), lessons: [.init(id: "l3")]),
    ]
    let catalog = LearnCatalogData(
      version: 1,
      courses: [
        LearnCatalogData.Course(id: "words", order: 1, units: units),
        LearnCatalogData.Course(id: "recite", order: 2, access: .premium, units: []),
      ])
    func locked(_ course: String, _ unit: String? = nil, _ lesson: String? = nil, enforced: Bool = true, premium: Bool = false) -> Bool {
      catalog.isLocked(course: course, unit: unit, lesson: lesson, enforced: enforced, isPremium: premium)
    }
    #expect(!locked("words") && !locked("words", "words:a") && !locked("words", "words:a", "l1"))
    #expect(locked("words", "words:a", "l2") && locked("words", "words:b") && locked("words", "words:b", "l3"))
    #expect(locked("recite") && locked("recite", "x"))
    // Premium kapalıyken ya da kullanıcı premium iken hiçbir şey kilitli değil.
    #expect(!locked("words", "words:b", "l3", enforced: false) && !locked("words", "words:b", "l3", premium: true) && !locked("recite", enforced: false))
    // Bugünkü uygulama durumu (premium kapalı): gömülü katalogda hiçbir şey kilitli değil.
    let real = LearnCatalogStore.loadBundled()
    for section in LearnSection.allCases {
      #expect(!real.isLocked(course: section.rawValue))
      #expect(LearnPath.units(section).allSatisfy { !$0.isLocked && $0.nodes.allSatisfy { !$0.isLocked } })
    }
    #expect(!LearnCatalogStore.shared.isLocked(lesson: "w_prayer_fatiha_1", section: .words))
  }

  @Test func serverLockedWinsOverAccess() throws {
    let catalog = try decode(
      """
      {"version":1,"courses":[{"id":"words","order":1,"access":"free","units":[
        {"id":"words:a","order":1,"access":"premium","locked":false,"source":{"type":"words-prayer","group":"fatiha"},"lessons":[{"id":"l1","locked":true}]}]}]}
      """)
    #expect(!catalog.isLocked(course: "words", unit: "words:a", enforced: true, isPremium: false))
    #expect(catalog.isLocked(course: "words", unit: "words:a", lesson: "l1", enforced: false, isPremium: true))
    #expect(catalog.isLessonLocked(.words, lessonID: "l1", enforced: false, isPremium: true))
  }

  // MARK: Önbellek

  @Test func cachedContentBeatsBundleAndMismatchIsRejected() throws {
    let cache = LearnContentCache(directory: tempDirectory())
    let key = LearnContentKey.attributions
    #expect(LearnContentSnapshot(cache: cache).usesCache(key) == false)
    #expect(LearnContentSnapshot(cache: cache).attributions.count == 4)  // paketteki 4 kayıt

    // Özet tutmuyor: atılır, dosya yazılmaz.
    #expect(!cache.install(key: key, data: attributionsJSON, expectedSHA: String(repeating: "0", count: 64)))
    #expect(!FileManager.default.fileExists(atPath: cache.fileURL(key).path))
    #expect(LearnContentSnapshot(cache: cache).attributions.count == 4)

    // Özet tutuyor ama şemaya uymuyor: atılır.
    let junk = Data("{}".utf8)
    #expect(!cache.install(key: key, data: junk, expectedSHA: sha(junk), validate: { LearnContentKey.isValid(key, $0) }))

    // Geçerli: önbellek paketten önce okunur.
    #expect(cache.install(key: key, data: attributionsJSON, expectedSHA: sha(attributionsJSON), validate: { LearnContentKey.isValid(key, $0) }))
    #expect(cache.cachedSHA(key) == sha(attributionsJSON))
    let snapshot = LearnContentSnapshot(cache: cache)
    #expect(snapshot.usesCache(key) && snapshot.attributions.map(\.name) == ["Yeni Kaynak"])

    // Diskte bozulan dosya yan dosyadaki özetle tutmaz: pakete düşülür.
    try Data("[]".utf8).write(to: cache.fileURL(key))
    #expect(cache.validData(key) == nil)
    #expect(LearnContentSnapshot(cache: cache).attributions.count == 4)
  }

  @Test func snapshotDoesNotChangeWhenFilesLandLater() throws {
    let cache = LearnContentCache(directory: tempDirectory())
    let key = LearnContentKey.attributions
    let before = LearnContentSnapshot(cache: cache)
    #expect(cache.install(key: key, data: attributionsJSON, expectedSHA: sha(attributionsJSON)))
    #expect(before.attributions.count == 4)  // eski görüntü kaymaz (ders ortasında içerik değişmez)
    #expect(LearnContentSnapshot(cache: cache).attributions.count == 1)
  }

  @Test func catalogCachePrecedenceFollowsVersion() {
    let bundled = LearnCatalogStore.loadBundled()
    var newer = bundled
    newer.version = bundled.version + 1
    var older = bundled
    older.version = bundled.version - 1
    #expect(LearnCatalogStore.best(cached: nil, bundled: bundled) == bundled)
    #expect(LearnCatalogStore.best(cached: newer, bundled: bundled) == newer)
    #expect(LearnCatalogStore.best(cached: bundled, bundled: bundled) == bundled)
    #expect(LearnCatalogStore.best(cached: older, bundled: bundled) == bundled)
  }

  @Test func cachedCatalogLoadsAtStartup() {
    let cache = LearnContentCache(directory: tempDirectory())
    var fresh = LearnCatalogStore.loadBundled()
    fresh.version = 7
    cache.saveCatalog(fresh)
    let store = LearnCatalogStore(cache: cache, fetcher: FakeFetcher(), isEnabled: { false })
    #expect(store.catalog.version == 7 && store.bundled.version == LearnCatalogStore.loadBundled().version)
    #expect(store.catalog == fresh)
  }

  // MARK: Yenileme

  @Test func refreshStagesNewContentAndAppliesOnRequest() async throws {
    let cache = LearnContentCache(directory: tempDirectory())
    var fresh = LearnCatalogStore.loadBundled()
    fresh.version = 9
    fresh.content[LearnContentKey.attributions] = .init(version: 2, sha256: sha(attributionsJSON), size: attributionsJSON.count)
    let store = LearnCatalogStore(
      cache: cache, fetcher: FakeFetcher(catalog: fresh, contents: [LearnContentKey.attributions: attributionsJSON]), isEnabled: { true })
    #expect(await store.refresh())
    #expect(store.hasPending && store.pendingRevision == 1)
    // Ekrandaki içerik ve katalog henüz eski.
    #expect(store.catalog.version == 2 && store.content.attributions.count == 4)
    #expect(cache.cachedSHA(LearnContentKey.attributions) == sha(attributionsJSON))
    store.applyPending()
    #expect(!store.hasPending && store.generation == 1)
    #expect(store.catalog.version == 9 && store.content.attributions.map(\.name) == ["Yeni Kaynak"])
    // Aynı katalog tekrar gelirse yeni değişiklik yok.
    #expect(!(await store.refresh()))
  }

  @Test func refreshDiscardsContentWhoseShaDoesNotMatch() async throws {
    let cache = LearnContentCache(directory: tempDirectory())
    var fresh = LearnCatalogStore.loadBundled()
    fresh.version = 9
    fresh.content[LearnContentKey.attributions] = .init(version: 2, sha256: String(repeating: "a", count: 64), size: attributionsJSON.count)
    let store = LearnCatalogStore(
      cache: cache, fetcher: FakeFetcher(catalog: fresh, contents: [LearnContentKey.attributions: attributionsJSON]), isEnabled: { true })
    _ = await store.refresh()
    #expect(cache.cachedSHA(LearnContentKey.attributions) == nil)
    store.applyPending()
    #expect(store.content.attributions.count == 4)
  }

  @Test func refreshKeepsEverythingWhenServerIsUnavailable() async {
    let store = LearnCatalogStore(cache: LearnContentCache(directory: tempDirectory()), fetcher: FakeFetcher(catalog: nil), isEnabled: { true })
    #expect(await store.refresh() == false)
    #expect(!store.hasPending && store.catalog == store.bundled)
  }

  @Test func refreshIfDueNeedsServerSupport() async {
    let store = LearnCatalogStore(cache: LearnContentCache(directory: tempDirectory()), fetcher: FakeFetcher(catalog: LearnCatalogStore.loadBundled()), isEnabled: { false })
    await store.refreshIfDue(minInterval: 0)
    #expect(!store.hasPending)
  }

  // MARK: Yol (katalogla kurulan = bugünkü kodla kurulan)

  @Test func catalogPathEqualsLegacyPathForAllSections() throws {
    let diyanet = try #require(LearnCatalog.diyanet), words = try #require(LearnCatalog.words)
    for section in LearnSection.allCases {
      let legacy = LegacyLearnPlan.units(section, diyanet: diyanet, words: words)
      let built = LearnPath.units(section).map { unit in
        LegacyLearnPlan.Unit(
          id: unit.id, lessonIDs: unit.lessonIDs, nodes: unit.nodes.map { .init(id: $0.id, kind: $0.kind) }, cardPrefixes: unit.cardPrefixes, cardIDs: unit.cardIDs)
      }
      #expect(!legacy.isEmpty)
      #expect(built.map(\.id) == legacy.map(\.id), "\(section)")
      #expect(built.map(\.lessonIDs) == legacy.map(\.lessonIDs), "\(section)")
      #expect(built == legacy, "\(section)")
    }
    #expect(LegacyLearnPlan.presets == ReciteTargets.presets)
    #expect(LegacyLearnPlan.reciteSets == LearnPath.reciteSets)
    #expect(LegacyLearnPlan.wordLessons(words) == LearnWordsPlan.lessons)
    #expect(LegacyLearnPlan.tajweedTable.mapValues { $0.map { LearnDiyanetTajweedMap.Extra(lesson: $0.lesson, rules: $0.rules.map(Set.init)) } } == LearnDiyanetTajweedMap.table)
    #expect(LegacyLearnPlan.chapters(.elifba, data: diyanet).flatMap(\.lessonIDs) == LearnDiyanetPlan.order(.elifba))
    #expect(LegacyLearnPlan.chapters(.tajweed, data: diyanet).flatMap(\.lessonIDs) == LearnDiyanetPlan.order(.tajweed))
  }

  @Test func wordsPlanFollowsCatalogUnits() throws {
    let words = try #require(LearnCatalog.words)
    let catalog = try decode(
      """
      {"version":1,"courses":[{"id":"words","order":1,"units":[
        {"id":"words:x","order":2,"source":{"type":"words-frequent","fromRank":1,"toRank":25,"lessonSize":10}},
        {"id":"words:y","order":1,"source":{"type":"words-prayer","group":"fatiha","lessonSize":2}}]}]}
      """)
    let units = LearnWordsPlan.plan(words, catalog: catalog)
    #expect(units.map(\.id) == ["words:y", "words:x"])
    #expect(units[0].lessons.allSatisfy { $0.words.count <= 2 } && units[0].lessons.first?.id == "w_prayer_fatiha_1")
    #expect(units[1].lessons.map(\.id) == ["w_freq_1", "w_freq_2", "w_freq_3"] && units[1].lessons.map(\.words.count) == [10, 10, 5])
  }

  @Test func recitePathFollowsCatalogPresets() throws {
    let catalog = try decode(
      """
      {"version":1,"courses":[{"id":"recite","order":4,"units":[{"id":"recite:ready","order":1,"source":{"type":"recite","presets":[{"s":112,"a":1,"to":4},{"s":1,"a":1},{"s":1,"a":2}],"pick":false}}]}]}
      """)
    let unit = try #require(LearnPath.units(.recite, catalog: catalog).first)
    #expect(unit.nodes.map(\.id) == ["recite:1:1:1", "recite:112:1:4"])
    #expect(!unit.nodes.contains { $0.kind == .pick })
  }

  // MARK: Ayet içeriği (quran.com yerine katalog içeriği)

  @Test func quranContentDecodes() throws {
    let words = try #require(LearnCatalog.quranWords), verses = try #require(LearnCatalog.tajweedVerses)
    #expect(words.version == 1 && words.verses.count == 850 && verses.verses.count == 99)
    let first = try #require(words.verses["1:1"]?.first)
    #expect(first.position == 1 && !(first.text_uthmani ?? "").isEmpty && first.audio?.hasPrefix("learnwords/") == true)
  }

  @Test func everyReferencedWordAndVerseExists() throws {
    let words = try #require(LearnCatalog.words), quran = try #require(LearnCatalog.quranWords)
    let tajweed = try #require(LearnCatalog.tajweed), verses = try #require(LearnCatalog.tajweedVerses)
    func has(_ s: Int, _ a: Int, _ w: Int?) -> Bool {
      guard let list = quran.verses["\(s):\(a)"] else { return false }
      return w.map { position in list.contains { $0.position == position } } ?? !list.isEmpty
    }
    for group in words.prayer {
      for ref in group.ayahs { #expect(has(ref.s, ref.a, nil), "prayer \(group.id) \(ref.s):\(ref.a)") }
      for word in group.words { #expect(has(word.s, word.a, word.w), "prayer word \(word.s):\(word.a):\(word.w)") }
    }
    for item in words.frequent {
      for ref in item.examples ?? [] { #expect(has(ref.s, ref.a, ref.w ?? 1), "frequent \(item.rank) \(ref.s):\(ref.a):\(ref.w ?? 1)") }
    }
    for lesson in tajweed.lessons {
      for ref in (lesson.examples ?? []) + (lesson.tests ?? []) {
        let html = verses.verses["\(ref.s):\(ref.a)"]
        #expect(html != nil && !TajweedParser.parse(html ?? "").isEmpty, "tajweed \(lesson.id) \(ref.s):\(ref.a)")
      }
    }
  }

  @Test func wordInfoFollowsLanguageWithEnglishFallback() throws {
    let data = try #require(LearnCatalog.decode(LearnQuranWordsData.self, from: Data(
      #"{"version":1,"verses":{"1:1":[{"position":2,"text_uthmani":"b","translations":{"en":"E"},"audio":"learnwords/b.mp3"},{"position":1,"text_uthmani":"a","transliteration":"a","translations":{"en":"E","tr":"T"}}]}}"#.utf8)))
    let tr = try #require(LearnWordSource.words(s: 1, a: 1, data: data, language: "tr"))
    #expect(tr.map(\.position) == [1, 2] && tr[0].meaning == "T" && !tr[0].meaningIsEnglish)
    #expect(tr[1].meaning == "E" && tr[1].meaningIsEnglish)
    let en = try #require(LearnWordSource.words(s: 1, a: 1, data: data, language: "en"))
    #expect(en[1].meaning == "E" && !en[1].meaningIsEnglish)
    #expect(LearnWordSource.words(s: 9, a: 9, data: data, language: "tr") == nil)
    #expect(tr[0].audio == nil && tr[0].audioURL == nil && tr[1].audioURL != nil)
  }

  @Test func wordAudioURLBuilding() {
    let base = "https://salah-app.com/audio/"
    #expect(LearnWordAudio.url("learnwords/001_001_001.mp3", base: base)?.absoluteString == "https://salah-app.com/audio/learnwords/001_001_001.mp3")
    #expect(LearnWordAudio.url("learnwords/a.mp3", base: "https://salah-app.com/audio")?.absoluteString == "https://salah-app.com/audio/learnwords/a.mp3")
    #expect(LearnWordAudio.url("/learnwords/a.mp3", base: base)?.absoluteString == "https://salah-app.com/audio/learnwords/a.mp3")
    #expect(LearnWordAudio.url(nil, base: base) == nil && LearnWordAudio.url("", base: base) == nil)
    #expect(LearnWordAudio.url("learnwords/a.mp3", base: nil) == nil && LearnWordAudio.url("../x.mp3", base: base) == nil)
    let url = URL(string: "https://salah-app.com/audio/learnwords/a.mp3")!
    let dir = tempDirectory()
    #expect(LearnWordAudio.cached(url, directory: dir) == nil)
    #expect(LearnWordAudio.cacheFile(for: url, directory: dir).lastPathComponent == "audio_learnwords_a.mp3")
  }

  @Test func tajweedSegmentsComeFromContent() throws {
    let key = LearnTajweedBuilder.Key(s: 101, a: 11)
    let data = try #require(LearnCatalog.decode(LearnTajweedVersesData.self, from: Data(#"{"verses":{"101:11":"نَارٌ حَامِيَةُۢ <span class=end>١١</span>"}}"#.utf8)))
    #expect(LearnTajweedSource.segments(key, data: data) != nil)
    #expect(LearnTajweedSource.segments(.init(s: 1, a: 1), data: data) == nil)
  }
}

struct PrayerGuideTests {
  @Test func filmSeek() {
    #expect(PrayerGuide.playbackPosition(0, count: 10).index == 0)
    let mid = PrayerGuide.playbackPosition(0.25, count: 10)
    #expect(mid.index == 2 && mid.offset == 0.5)
    let end = PrayerGuide.playbackPosition(1, count: 10)
    #expect(end.index == 9 && end.offset < 1)
  }

  @Test func bundledPilot() {
    let guides = PrayerGuide.source
    let schools = ["hanafi", "shafii", "maliki", "hanbali"]
    #expect(PrayerGuide.schools.map(\.school) == schools)
    #expect(Set(guides.map { $0.progressKey("user") }).count == 53)
    #expect(guides.first { $0.id == "sabah" }?.progressKey("user") == "user.sabah.v2")
    for school in schools {
      let all = guides.filter { $0.school == school }
      let group = all.filter { !$0.id.hasSuffix("_sunnet") && $0.id != "vitir" }
      let four = school == "hanafi" ? 4 : 2
      // Mâlikî'de yatsının iki sünneti, Hanbelî'de ilk sünneti yok.
      let sunnah = school == "maliki" ? [2, 2, 2, 2, 2] : school == "hanbali" ? [2, 2, 2, 2, 2, 2] : [2, four, 2, four, 2, four, 2]
      #expect(all.filter { $0.id.hasSuffix("_sunnet") }.compactMap(\.rakats) == sunnah)
      let witr = all.first { $0.id == "vitir" }
      #expect(witr?.rakats == 3)
      let titles = witr?.steps.filter { $0.rakat == 3 }.map(\.title) ?? []
      if school == "hanafi" {
        #expect(Array(titles.dropFirst(2).prefix(3)) == ["Kunut tekbiri", "Vitir kunutu", "Rükû"])
      } else if school == "maliki" {
        #expect(!titles.contains { $0.contains("kunut") })
      } else {
        #expect(titles.firstIndex { $0.contains("kunut") } == (titles.firstIndex(of: "Rükûdan kalkış") ?? -2) + 1)
      }
      #expect(group.map(\.id) == ["abdest", "sabah", "ogle", "ikindi", "aksam", "yatsi"])
      let morning = school == "shafii" || school == "maliki" ? 18 : 17
      #expect(group.map { $0.steps.count } == [school == "hanafi" ? 12 : 11, morning, 32, 32, 25, 32])
      #expect(group.compactMap(\.rakats) == [2, 4, 4, 3, 4])
    }
    #expect([9, 10, 11, 12, 13].map { PrayerGuide.expandedMorningIndex($0) } == [9, 15, 16, 17, 18])
    for guide in guides {
      let kunut = guide.steps.firstIndex { $0.title == "Sabah kunutu" }
      if guide.id == "sabah", ["shafii", "maliki"].contains(guide.school) {
        let expected = guide.school == "shafii" ? "Rükûdan kalkış" : "Kıyam"
        #expect(kunut != nil)
        if let i = kunut, i > 0 { #expect(guide.steps[i - 1].title == expected) }
      } else { #expect(kunut == nil) }
      if let n = guide.rakats {
        let split = guide.id == "vitir" && guide.school != "hanafi"
        #expect(guide.steps.filter { $0.title == "İlk oturuş" }.count == (n > 2 && !split ? 1 : 0))
        for title in ["Son oturuş", "Selam"] {
          #expect(guide.steps.filter { $0.title == title }.compactMap(\.rakat) == (split ? [2, n] : [n]))
        }
        for r in 1...n {
          let poses = guide.steps.filter { $0.rakat == r }
          #expect(poses.filter { $0.diagram == "learn_prayer_sujud" }.count == 2)
          #expect(poses.filter { $0.diagram == "learn_prayer_bow" }.count == 1)
        }
      }
      #expect(guide.steps.allSatisfy { !$0.title.isEmpty && !$0.body.isEmpty })
      for step in guide.steps {
        #expect((step.motion != nil) == (guide.rakats != nil))
        #expect(!step.narration.isEmpty)
        let alternate = step.presented(woman: true)
        for clip in [step.audio, alternate.audio] {
          #expect(clip.hasPrefix("muhammet-yolcu-"))
          #expect(Bundle.main.url(forResource: clip, withExtension: "mp3", subdirectory: "prayer-voice") == nil)
        }
        #expect((step.female != nil || step.alternateBody != nil) == (step.audio != alternate.audio))
        if step.rakat != nil, let body = step.alternateBody { #expect(alternate.body.hasPrefix(body)) }
        #expect(Bundle.main.url(forResource: alternate.diagram, withExtension: "json", subdirectory: "lottie") != nil)
        if step.male != nil {
          #expect(alternate.narration != step.presented(woman: false).narration)
        }
        #expect(Bundle.main.url(forResource: step.diagram, withExtension: "json", subdirectory: "lottie") != nil)
      }
      #expect(guide.options.indices.contains(guide.correct))
    }
  }
}

extension PrayerGuideTests {
  @Test func filmTimelinesCoverBothIllustrations() throws {
    for variant in ["man", "woman"] {
      let url = try #require(Bundle.main.url(forResource: "learn_prayer_flow_" + variant, withExtension: "json", subdirectory: "lottie"))
      let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
      let end = try #require(json["op"] as? Int)
      for step in PrayerGuide.source.flatMap(\.steps) {
        if let start = step.motion {
          #expect(start >= 0 && start % 92 == 0 && start + 90 < end)
        }
      }
    }
  }
}

@MainActor
struct AcademyTests {
  @Test func textFallbacks() {
    let tr = AcademyText(language: .tr, table: ["Niyet": "x", "@m.d.0": "x"])
    #expect(tr.text("Niyet") == "Niyet" && tr.value("@r.d.0", "okunuş") == "okunuş")
    #expect(tr.meaning(lesson: "d", line: 0, "anlam", dua: true) == "anlam")
    let en = AcademyText(language: .en, table: ["Niyet": "Intention", "Boş": "", "@r.d.0": "reading", "anlam": "meaning", "@m.d.1": "own"])
    #expect(en.text("Niyet") == "Intention" && en.text("Yok") == "Yok" && en.text("Boş") == "Boş")
    #expect(en.value("@r.d.0", "okunuş") == "reading" && en.value("@r.d.1", "okunuş") == "" && en.value("@w.a.mp3", "kelime") == "")
    #expect(en.meaning(lesson: "d", line: 1, "anlam", dua: true) == "own")
    #expect(en.meaning(lesson: "d", line: 0, "anlam", dua: true) == "meaning")
    #expect(en.meaning(lesson: "d", line: 0, "anlam", dua: false) == "")
    #expect(en.meaning(lesson: "d", line: 0, "yok", dua: true) == "")
  }

  @Test func hadithLinksFollowLanguage() {
    let url = "https://hadeethenc.com/tr/browse/hadith/4560"
    #expect(AcademyText.localizedURL(url, language: .tr) == url)
    #expect(AcademyText.localizedURL(url, language: .de) == "https://hadeethenc.com/de/browse/hadith/4560")
    #expect(AcademyText.localizedURL(url, language: .it) == "https://hadeethenc.com/en/browse/hadith/4560")
    #expect(AcademyText.localizedURL("https://islamansiklopedisi.org.tr/namaz", language: .en) == "https://islamansiklopedisi.org.tr/namaz")
  }

  @Test func translationKeepsArabicAndAudio() throws {
    let text = AcademyText(language: .ar, table: [:])
    let lesson = try #require(MemoryLesson.source.first)
    let translated = lesson.translated(text)
    #expect(translated.title == lesson.title && translated.lines.map(\.arabic) == lesson.lines.map(\.arabic))
    #expect(translated.lines.allSatisfy { $0.reading.isEmpty && $0.meaning.isEmpty && ($0.words ?? []).allSatisfy { $0.meaning.isEmpty } })
    let guide = try #require(PrayerGuide.source.first)
    #expect(guide.translated(text).steps.map(\.body) == guide.steps.map(\.body))
  }

  @Test func silentClock() {
    #expect(SilentClock.duration(for: "kısa") == 5)
    #expect(SilentClock.duration(for: String(repeating: "a", count: 140)) == 10)
    let start = Date(timeIntervalSinceReferenceDate: 0)
    var clock = SilentClock(duration: 10, now: start)
    #expect(clock.elapsed(at: start + 4) == 4 && clock.remaining(at: start + 4) == 6)
    clock.pause(at: start + 4)
    #expect(clock.elapsed(at: start + 100) == 4)
    clock.resume(at: start + 100)
    #expect(clock.elapsed(at: start + 102) == 6)
    clock.setSpeed(2, at: start + 102)
    #expect(clock.elapsed(at: start + 103) == 8 && clock.remaining(at: start + 103) == 1)
    #expect(clock.elapsed(at: start + 200) == 10 && clock.remaining(at: start + 200) == 0)
    let seeked = SilentClock(duration: 10, fraction: 0.5, paused: true, now: start)
    #expect(seeked.elapsed(at: start + 9) == 5)
  }

  @Test(.enabled(if: ["en", "ar", "de", "fr", "id", "ur", "ru", "es", "it", "ms", "bn", "hi", "th"].contains {
    Bundle.main.url(forResource: "learn-academy-" + $0, withExtension: "json") != nil
  }))
  func guideTextsAreTranslated() {
    let texts = Set(PrayerGuide.source.flatMap { guide in
      [guide.title, guide.question, guide.schoolName] + guide.options
        + guide.steps.flatMap { [$0.title, $0.body, $0.male, $0.female, $0.alternateBody].compactMap { $0 } }
    })
    for language in AppLanguage.allCases where language != .tr {
      let table = AcademyText.load(language)
      #expect(table != nil, "learn-academy-\(language.rawValue).json yok ya da çözülemiyor")
      guard let table else { continue }
      let missing = texts.filter { (table[$0] ?? "").isEmpty }
      #expect(missing.isEmpty, "\(language.rawValue): \(missing.count) eksik, ör. \(missing.sorted().prefix(3))")
    }
  }
}

@MainActor
struct LearnMemoryTests {
  @Test func memoryLessonChoices() {
    let bank = MemoryLesson.source.filter { $0.surah != nil && $0.lines.count >= 3 }
    #expect(bank.count == 11)
    for lesson in bank {
      for index in lesson.lines.indices {
        let choices = lesson.choices(index)
        #expect(choices.count == 3 && Set(choices).count == 3)
        #expect(choices.contains(lesson.lines[index].answer))
      }
    }
  }

  @Test func relatedLessons() {
    let ids = Set(MemoryLesson.source.map(\.id))
    let steps = PrayerGuide.source.flatMap(\.steps)
    #expect(Set(steps.flatMap { $0.study ?? [] }).count == 14)
    for step in steps {
      let links = step.study ?? []
      #expect(ids.isSuperset(of: links))
      if step.title == "Kıyam" { #expect(links.contains("s1")) }
    }
  }

  @Test func contentAndQuestions() {
    let lessons = MemoryLesson.source
    #expect(Set(lessons.map(\.id)).count == 24)
    #expect(lessons.compactMap(\.surah).sorted() == [1] + Array(105...114))
    #expect(lessons.first?.lines.count == 7)
    #expect(lessons.flatMap(\.lines).count == 106)
    for lesson in lessons {
      #expect(!lesson.lines.isEmpty)
      for (i, line) in lesson.lines.enumerated() {
        let answers = lesson.choices(i)
        #expect(Set(answers).count == 3)
        #expect(answers.filter { $0 == line.answer }.count == 1)
        #expect(!line.reading.isEmpty && !line.meaning.isEmpty && !line.answer.isEmpty)
        if lesson.surah != nil {
          #expect(line.audio.hasPrefix("diyanet/tecvid/uygulama/"))
          #expect(line.words?.allSatisfy { !$0.audio.isEmpty && !$0.meaning.isEmpty } == true)
        } else {
          #expect(line.audio.hasPrefix("https://namaz.diyanet.gov.tr/namaz/assets/audio/dualar/"))
          #expect(line.end == 0 || (line.end ?? 0) > (line.start ?? 0))
          if i > 0 { #expect(lesson.lines[i-1].end == line.start) }
        }
      }
    }
    for id in ["quran","memory","prayer"] {
      #expect(Bundle.main.url(forResource: "learn_entry_" + id, withExtension: "json", subdirectory: "lottie") != nil)
    }
  }

  @Test func resumeIsScopedAndBounded() throws {
    let lesson = try #require(MemoryLesson.source.first)
    let key = "memory-test-" + UUID().uuidString
    defer { LocalStore.remove(key + ".memory.last", key + ".memory." + lesson.id) }
    lesson.save(key, 4)
    #expect(lesson.cursor(key) == 4)
    #expect(lesson.cursor(key + ".other") == 0)
    lesson.save(key, 500)
    #expect(lesson.cursor(key) == lesson.lines.count - 1)
  }
}
