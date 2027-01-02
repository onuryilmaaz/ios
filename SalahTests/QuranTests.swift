import Foundation
import Testing
@testable import Salah

@MainActor
struct MushafLayoutTests {
  func page(_ n: Int) throws -> MushafPage {
    let url = try #require(Bundle.main.url(forResource: "mushaf-pages", withExtension: "json"))
    let fixtures = try JSONDecoder().decode([String: [MushafAPIVerse]].self, from: Data(contentsOf: url))
    return try MushafLayout.build(page: n, verses: #require(fixtures[String(n)]))
  }
  /// RN services/__tests__/mushaf.test.ts: aynı gerçek quran.com örnekleri.
  @Test func fatihaIsCenteredAndBasmalaIsVerseOne() throws {
    let p = try page(1)
    #expect(p.centered && p.lines.first == .init(kind: "header", surahId: 1))
    #expect(!p.lines.contains { $0.kind == "basmala" })
    #expect(p.lines.flatMap { $0.words ?? [] }.first?.verse == "1:1")
  }
  @Test func baqarahHasHeaderAndBasmala() throws {
    let p = try page(2)
    #expect(p.centered && p.lines.prefix(2).map(\.kind) == ["header", "basmala"])
  }
  @Test(arguments: [76, 77, 187, 604]) func normalPagesHaveFifteenLines(number: Int) throws {
    #expect(try page(number).lines.count == 15)
  }
  @Test func trailingHeaderAndNextPageBasmala() throws {
    #expect(try page(76).lines[14] == .init(kind: "header", surahId: 4))
    #expect(try page(77).lines[0] == .init(kind: "basmala"))
  }
  @Test func tawbahHasNoBasmala() throws {
    let p = try page(187)
    #expect(p.lines.first == .init(kind: "header", surahId: 9))
    #expect(!p.lines.contains { $0.kind == "basmala" })
  }
  @Test func lastPageContainsThreeSurahsEachWithBasmala() throws {
    let p = try page(604)
    let indices = p.lines.indices.filter { p.lines[$0].kind == "header" }
    #expect(indices.compactMap { p.lines[$0].surahId } == [112, 113, 114])
    for index in indices { #expect(p.lines[index + 1].kind == "basmala") }
  }
  @Test func wordsAndEndMarkersKeepVerseIdentity() throws {
    let words = try page(77).lines.flatMap { $0.words ?? [] }
    #expect(words.contains { $0.isEnd } && words.contains { !$0.isEnd })
    #expect(words.allSatisfy { $0.verse.range(of: #"^\d+:\d+$"#, options: .regularExpression) != nil })
    let ends = words.filter(\.isEnd).map(\.verse)
    #expect(Set(ends).count == ends.count)
  }
  @Test func cacheShapeMatchesRN() throws {
    let p = try page(77)
    let raw = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
    #expect(raw["page"] as? Int == 77 && raw["centered"] as? Bool == false)
    let lines = raw["lines"] as! [[String: Any]]
    #expect(lines[0]["kind"] as? String == "basmala")
    #expect(lines[1]["words"] is [[String: Any]])
    #expect(try JSONDecoder().decode(MushafPage.self, from: JSONEncoder().encode(p)) == p)
  }
  @Test func invalidInputDoesNotCrash() {
    #expect(throws: MushafLayout.Failure.self) { try MushafLayout.build(page: 0, verses: []) }
    #expect(throws: MushafLayout.Failure.self) { try MushafLayout.build(page: 1, verses: []) }
    let verse = MushafAPIVerse(verse_key: "2:1", verse_number: 1, juz_number: 1, words: [.init(char_type_name: "word", line_number: 99, text_qpc_hafs: "text")])
    #expect(throws: MushafLayout.Failure.self) { try MushafLayout.build(page: 2, verses: [verse]) }
  }
}

@MainActor
struct QuranReadingTests {
  @Test func restoresRNProgressAndSettings() {
    let entries = ["QURAN_LAST_READ": #"{"surahId":2,"surahName":"Bakara","verseNumber":12,"updatedAt":1792000000000}"#,
      "QURAN_MUSHAF_PAGE": "77", "QURAN_MUSHAF_MARK": #"{"page":77,"line":3}"#, "QURAN_MUSHAF_THEME": "sepia",
      "QURAN_SETTINGS_V2": #"{"fontSize":"xl","readingTheme":"night","layoutMode":"mushaf","tajweed":true}"#]
    let store = QuranReadingStore(get: { entries[$0] }, write: { _, _ in })
    #expect(store.lastRead?.verseNumber == 12 && store.lastRead?.updatedAt == 1792000000000)
    #expect(store.mushafPage == 77 && store.mushafMark == .init(page: 77, line: 3))
    #expect(store.mushafTheme == .sepia && store.settings.fontSize == .xl && store.settings.tajweed)
    #expect(store.settings.readingTheme == .light && store.settings.layoutMode == .mushaf)
  }
  @Test func legacyDarkThemesFallBackToLight() {
    let entries = ["QURAN_MUSHAF_THEME": "night", "QURAN_SETTINGS_V2": #"{"readingTheme":"system"}"#]
    let store = QuranReadingStore(get: { entries[$0] }, write: { _, _ in })
    #expect(store.mushafTheme == .light && store.settings.readingTheme == .light)
    let auto = QuranReadingStore(get: { $0 == "QURAN_MUSHAF_THEME" ? "auto" : nil }, write: { _, _ in })
    #expect(auto.mushafTheme == .light)
  }
  @Test func corruptFieldsFallBackIndependently() {
    let entries = ["QURAN_MUSHAF_PAGE": "9999", "QURAN_MUSHAF_MARK": #"{"page":1,"line":99}"#,
      "QURAN_MUSHAF_THEME": "unknown", "QURAN_SETTINGS_V2": #"{"fontSize":"bad","tajweed":true}"#]
    let store = QuranReadingStore(get: { entries[$0] }, write: { _, _ in })
    #expect(store.mushafPage == nil && store.mushafMark == nil && store.mushafTheme == .light)
    #expect(store.settings.fontSize == .md && store.settings.readingTheme == .light && store.settings.tajweed)
  }
  @Test func writesCompatibleJSONAndTogglesSingleMark() throws {
    var saved: [String: String] = [:]
    let store = QuranReadingStore(get: { _ in nil }, write: { saved[$0] = $1 })
    store.setPage(605)
    #expect(saved["QURAN_MUSHAF_PAGE"] == "604")
    store.toggleMark(page: 77, line: 3)
    let mark = try JSONDecoder().decode(QuranReadingStore.Mark.self, from: Data(#require(saved["QURAN_MUSHAF_MARK"]).utf8))
    #expect(mark == .init(page: 77, line: 3))
    store.toggleMark(page: 78, line: 4)
    #expect(store.mushafMark == .init(page: 78, line: 4))
    store.toggleMark(page: 78, line: 4)
    #expect(saved["QURAN_MUSHAF_MARK"] == nil && store.mushafMark == nil)
    store.setLastRead(surahId: 2, name: "Bakara", verse: 3, now: Date(timeIntervalSince1970: 1000))
    #expect(store.lastRead?.updatedAt == 1000000)
    store.updateSettings { $0.tajweed = true }
    let settings = try JSONDecoder().decode(QuranReadingSettings.self, from: Data(#require(saved["QURAN_SETTINGS_V2"]).utf8))
    #expect(settings.tajweed)
  }
}

@MainActor
struct QuranSearchAndAudioTests {
  @Test func plusPlanRespectsBudgetAndProgress() {
    var p = PlusPlan(first:4,last:30,start:0,span:7)
    #expect(p.session(0,3,true).1 == 3)
    p.shortDay = 0
    #expect(p.session(0,3,true).1 == 1)
    p.complete(0,4,true)
    p.complete(0,4,true)
    #expect(p.next == 5)
    #expect(p.session(0,3,true).1 == 0)
    #expect(p.suggestion(7) == 5)
    p.suggested = 7
    #expect(p.suggestion(10) == nil)
    p.days = [1]
    #expect(p.session(0,0,true).1 == 0)
    #expect(p.session(11,0,true).1 == 5)
  }

  @Test func timedWordsRespectBoundariesAndMissingData() {
    let parts = [[0, 1, 600, 970], [1, 2, 980, 1560]]
    #expect(ChapterTiming.word(parts, 2, 600) == 0)
    #expect(ChapterTiming.word(parts, 2, 970) == nil)
    #expect(ChapterTiming.word(parts, 2, 980) == 1)
    #expect(ChapterTiming.word(parts, 3, 980) == nil)
    #expect(ChapterTiming.word([[0]], 1, 600) == nil)
    #expect(ChapterTiming.word([[1, 2, 980, 1560]], 2, 980) == nil)
  }

  @Test func offlinePackageScope() {
    let keys = OfflineSize.keys("tr", "diyanet")
    #expect(Set(keys).count == 114)
    #expect(Set(keys).isDisjoint(with: OfflineSize.keys("tr", "esed")))
    #expect(Set(keys).isDisjoint(with: OfflineSize.keys("en", "en")))
    var usage = OfflineSize()
    usage.include(nil)
    usage.include("[]")
    usage.include("ş")
    #expect(usage.count == 1 && usage.bytes == 2)
  }

  @Test func editionValidation() {
    let rows = (1...7).map { n in
      Verse(id: n, surah_id: 1, verse_number: n, verse_simplified: "", page_number: nil, juz_number: nil, transcription: nil,
            translation: .init(text: "test", author: .init(id: "diyanet", name: "Diyanet")))
    }
    #expect(QuranService.validEdition(1, "diyanet", rows))
    #expect(!QuranService.validEdition(1, "esed", rows))
    #expect(!QuranService.validEdition(1, "diyanet", Array(rows.dropLast())))
    #expect(!QuranService.validEdition(1, "diyanet", Array(rows.reversed())))
  }

  @Test func libraryQueueAndMembership() {
    var item = LibraryList(name: "A", refs: [.init(surah: 114), .init(surah: 1)])
    let queue = item.queue()
    #expect(queue.map { $0.id } == Array(6231...6236) + Array(1...7))
    #expect(queue[6].verse_number == 1)
    item.toggle(.init(surah: 1))
    #expect(item.refs == [.init(surah: 114)])
    item.toggle(.init(surah: 1, verse: 7))
    #expect(item.refs.last?.verse == 7)
  }

  @Test func rangeOrder() {
    #expect(QuranAudioPlayer.rangeQueue(first: 2, last: 3, times: 3, count: 3) == [1,2,1,2,1,2])
    #expect(QuranAudioPlayer.rangeQueue(first: 1, last: 1, times: 5, count: 1).count == 5)
    #expect(QuranAudioPlayer.rangeQueue(first: 3, last: 2, times: 3, count: 3).isEmpty)
    #expect(QuranAudioPlayer.rangeQueue(first: 1, last: 4, times: 3, count: 3).isEmpty)
  }

  @Test func normalizesTurkishAndArabicDigits() {
    #expect(QuranSearch.normalize(" ŞÜKÜR ÂLİM ı ") == "sukur alim i")
    #expect(QuranSearch.normalize("١٢") == "12")
  }
  @Test func verseSearchUsesNumberMeaningOrTranscription() {
    let v = Verse(id: 10, surah_id: 2, verse_number: 3, verse_simplified: "", page_number: nil, juz_number: nil,
      transcription: "Şükür", translation: .init(id: nil, text: "Güzel öğüt", author: nil))
    #expect(QuranSearch.verses([v], query: "sukur") == [v])
    #expect(QuranSearch.verses([v], query: "ogut") == [v])
    #expect(QuranSearch.verses([v], query: "٣") == [v])
    #expect(QuranSearch.verses([v], query: "30").isEmpty)
  }
  @Test func repeatCycle() {
    #expect(QuranRepeatMode.off.nextMode == .single)
    #expect(QuranRepeatMode.single.nextMode == .surah)
    #expect(QuranRepeatMode.surah.nextMode == .off)
  }
  @Test func audioUsesGlobalVerseIdAndCompletionRules() {
    #expect(QuranAudioSequence.url(surah: 1, verse: 8, globalVerseID: 8, reciter: "ar.alafasy")?.absoluteString.hasSuffix("/ar.alafasy/8.mp3") == true)
    #expect(QuranAudioSequence.url(surah: 1, verse: 1, globalVerseID: 0, reciter: "ar.alafasy") == nil)
    #expect(QuranAudioSequence.next(index: 0, count: 7, repeatMode: .off) == 1)
    #expect(QuranAudioSequence.next(index: 6, count: 7, repeatMode: .off) == nil)
    #expect(QuranAudioSequence.next(index: 6, count: 7, repeatMode: .surah) == 0)
    #expect(QuranAudioSequence.next(index: 3, count: 7, repeatMode: .single) == 3)
    #expect(QuranAudioSequence.next(index: 0, count: 0, repeatMode: .single) == nil)
  }
  @Test func tajweedPreservesTextAndEndMarker() {
    let segments = TajweedParser.parse(#"a<tajweed class=ghunnah>ب</tajweed><span class="end">١</span>z"#)
    #expect(segments.map(\.text).joined() == "aب١z")
    #expect(segments.map(\.rule) == [nil, "ghunnah", "end", nil])
  }
  /// Yazı tipinde olmayan harfler ve kaynaktaki artık etiket (32:3) temizlenir.
  @Test func tajweedReplacesLettersMissingFromFont() throws {
    #expect(TajweedParser.parse("فَسَوَّ\u{066E}\u{0670}هَا أَزْوَ\u{0672}جًا") == [.init(text: "فَسَوَّ\u{0649}\u{0670}هَا أَزْوَ\u{0670}جًا", rule: nil)])
    #expect(TajweedParser.parse("<tajweed class=ham_wasl>ٱ</tajweed>فْتَرَ>\u{066E}\u{0670}</tajweed>هُ").map(\.text) == ["ٱ", "فْتَرَ\u{0649}\u{0670}هُ"])
    let data = try #require(LearnCatalog.load(LearnTajweedVersesData.self, "learn-tajweed-verses"))
    for (key, html) in data.verses {
      let text = TajweedParser.parse(html).map(\.text).joined()
      #expect(!text.unicodeScalars.contains { [0x0672, 0x066E, 0x3E].contains($0.value) }, "\(key)")
    }
  }
  /// RN components/share/__tests__/fitText.test.ts ile aynı girdiler.
  @Test func shareTextFitsAtSentenceOrWordBoundary() {
    #expect(QuranShareText.fit("Kısa  bir\nmetin") == "Kısa bir metin")
    let text = String(repeating: "Birinci cümle burada biter. ", count: 30) + "Son."
    let sentence = QuranShareText.fit(text, max: 200)
    #expect(sentence.count <= 202 && sentence.hasSuffix("biter. …"))
    let words = QuranShareText.fit(String(repeating: "kelime ", count: 100), max: 50)
    #expect(words.range(of: #"^(kelime )+…$"#, options: .regularExpression) != nil)
  }
}

@MainActor
struct QuranServerEndpointTests {
  @Test func v4UrlsUseOurApiBase() {
    let base = APIClient.configuredBaseURL.absoluteString
    let url = QuranEndpoints.v4("verses/by_page/5?words=true&language=de").absoluteString
    #expect(url == "\(base)/quran/v4/verses/by_page/5?words=true&language=de")
    #expect(QuranEndpoints.hadith(prefix: "eng", book: "bukhari", number: 7).absoluteString == "\(base)/hadith/editions/eng-bukhari/7")
    #expect(QuranEndpoints.font(path: "v2/ttf", page: 12).absoluteString == "https://salah-app.com/fonts/quran/hafs/v2/ttf/p12.ttf")
    #expect(MushafFonts.remote(.tajweed, page: 3).absoluteString == "https://salah-app.com/fonts/quran/hafs/v4/colrv1/ttf/p3.ttf")
    #expect(!MushafFonts.remote(.text, page: 3).absoluteString.contains("quran.foundation"))
  }

  @Test func langParamPresentAndMealOnlyForTurkish() {
    #expect(QuranEndpoints.surahPath(2, lang: "de") == "/quran/surah/2?lang=de")
    #expect(QuranEndpoints.surahPath(2, lang: "de", meal: "elmalili") == "/quran/surah/2?lang=de")
    #expect(QuranEndpoints.versePath(2, 255, lang: "tr", meal: "elmalili") == "/quran/verse/2/255?lang=tr&meal=elmalili")
    #expect(QuranEndpoints.versePath(1, 1, lang: "ar") == "/quran/verse/1/1?lang=ar")
  }

  @Test func cacheKeysIncludeLanguage() {
    #expect(QuranEndpoints.surahCacheKey(5, lang: "fr") != QuranEndpoints.surahCacheKey(5, lang: "tr"))
    #expect(QuranEndpoints.mealCacheKey(1, 2, lang: "en", author: "en") != QuranEndpoints.mealCacheKey(1, 2, lang: "tr", author: "en"))
  }

  @Test func wordAndMushafLanguageIsAppLanguage() {
    #expect(QuranService.wordLanguage == Localizer.shared.language.rawValue)
    #expect(MushafService.language == Localizer.shared.language.rawValue)
  }

  @Test func legacyKeysAreCleanedOnce() {
    LocalStore.remove(QuranEndpoints.legacyCleanupFlag)
    LocalStore.set("x", for: "@salah_meaning_de_2")
    LocalStore.set("[]", for: "QURAN_SURAH_CACHE_v2_2")
    LocalStore.remove(QuranEndpoints.surahCacheKey(2, lang: "tr"))
    QuranEndpoints.dropLegacyKeys()
    #expect(LocalStore.string("@salah_meaning_de_2") == nil)
    #expect(LocalStore.string("QURAN_SURAH_CACHE_v2_2") == nil)
    #expect(LocalStore.string(QuranEndpoints.surahCacheKey(2, lang: "tr")) == "[]")
    LocalStore.set("y", for: "@salah_meaning_de_2")
    QuranEndpoints.dropLegacyKeys()
    #expect(LocalStore.string("@salah_meaning_de_2") == "y")
    LocalStore.remove("@salah_meaning_de_2", QuranEndpoints.surahCacheKey(2, lang: "tr"))
  }

  @Test func reciterURLsFor2_255() {
    let expected: [String: String] = [
      "ea.ajamy": "https://everyayah.com/data/ahmed_ibn_ali_al_ajamy_128kbps/002255.mp3",
      "qf.shuraym": "https://verses.quran.com/Shuraym/mp3/002255.mp3",
      "qf.shatri": "https://verses.quran.com/Shatri/mp3/002255.mp3",
      "qf.basit.mujawwad": "https://verses.quran.com/AbdulBaset/Mujawwad/mp3/002255.mp3",
      "qf.basit.murattal": "https://verses.quran.com/AbdulBaset/Murattal/mp3/002255.mp3",
      "qf.rifai": "https://verses.quran.com/Rifai/mp3/002255.mp3",
      "ea.husary": "https://everyayah.com/data/Husary_128kbps/002255.mp3",
      "ar.alafasy": "https://cdn.islamic.network/quran/audio/128/ar.alafasy/262.mp3",
      "ar.abdullahbasfar": "https://cdn.islamic.network/quran/audio/128/ar.abdullahbasfar/262.mp3",
    ]
    #expect(QuranReciters.all.map(\.id) == ["ea.ajamy", "qf.shuraym", "qf.shatri", "qf.basit.mujawwad", "qf.basit.murattal", "qf.rifai", "ea.husary", "ar.alafasy", "ar.abdullahbasfar"])
    for (id, url) in expected {
      #expect(QuranAudioSequence.url(surah: 2, verse: 255, globalVerseID: 262, reciter: id)?.absoluteString == url, "\(id)")
    }
  }
  @Test func unknownStoredReciterFallsBackToDefault() {
    let store = QuranReadingStore(get: { $0 == "QURAN_RECITER" ? "ar.minshawi" : nil }, write: { _, _ in })
    #expect(store.reciter == "ar.alafasy")
    #expect(QuranAudioSequence.url(surah: 1, verse: 1, globalVerseID: 1, reciter: "ar.minshawi") == nil)
  }
  @Test func ornamentDecodesUnknownAsHatayi() throws {
    #expect(try JSONDecoder().decode(MushafOrnament.self, from: Data(#""sadeKalem""#.utf8)) == .sadeKalem)
    #expect(try JSONDecoder().decode(MushafOrnament.self, from: Data(#""yildiz""#.utf8)) == .hatayi)
    #expect(MushafOrnament(stored: nil) == .hatayi)
    let store = QuranReadingStore(get: { $0 == "QURAN_MUSHAF_ORNAMENT" ? "sadeKalem" : nil }, write: { _, _ in })
    #expect(store.mushafOrnament == .sadeKalem)
    let old = QuranReadingStore(get: { $0 == "QURAN_MUSHAF_ORNAMENT" ? "eski" : nil }, write: { _, _ in })
    #expect(old.mushafOrnament == .hatayi)
  }
}

@MainActor
struct MealRevisionTests {
  private final class Server {
    var calls = 0
    var text: String?
    init(_ text: String?) { self.text = text }
    /// Gerçek yükleyiciler gibi: alınan metni yazar ve revizyonu işaretler.
    func fetch(_ key: String) async -> String? {
      calls += 1
      guard let text else { return nil }
      LocalStore.set(text, for: key)
      MealRevision.mark(key)
      return text
    }
  }

  private func read(_ key: String, _ server: Server) async -> String {
    await MealRevision.refreshed(key, LocalStore.string(key) ?? "") { await server.fetch(key) }
  }

  private func oldRecord() -> String {
    let key = "test.meal.\(UUID().uuidString)"
    LocalStore.set("eski", for: key)
    return key
  }

  @Test func oldRecordWithoutNetworkKeepsText() async {
    let key = oldRecord(), server = Server(nil)
    defer { LocalStore.remove(key) }
    #expect(await read(key, server) == "eski")
    #expect(LocalStore.string(key) == "eski")
    #expect(MealRevision.isStale(key))
    // Aynı oturumda ikinci okuma yeniden denemez.
    server.text = "yeni"
    #expect(await read(key, server) == "eski")
    #expect(server.calls == 1)
  }

  @Test func oldRecordIsReplacedOnce() async {
    let key = oldRecord(), server = Server("yeni")
    defer { LocalStore.remove(key) }
    #expect(await read(key, server) == "yeni")
    #expect(LocalStore.string(key) == "yeni")
    #expect(!MealRevision.isStale(key))
    #expect(await read(key, server) == "yeni")
    #expect(server.calls == 1)
  }

  @Test func currentRecordMakesNoRequest() async {
    let key = oldRecord(), server = Server("yeni")
    defer { LocalStore.remove(key) }
    MealRevision.mark(key)
    #expect(await read(key, server) == "eski")
    #expect(server.calls == 0)
  }

  @Test func slowRequestDoesNotBlock() async {
    let key = oldRecord()
    defer { LocalStore.remove(key) }
    let value = await MealRevision.refreshed(key, "eski", wait: .milliseconds(20)) {
      try? await Task.sleep(for: .seconds(1))
      return "yeni"
    }
    #expect(value == "eski")
  }
}
