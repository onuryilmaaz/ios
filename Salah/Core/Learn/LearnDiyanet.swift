import Foundation

// MARK: - Veri (Resources/diyanet-elifba.json, değiştirilmez)

/// Diyanet Kur'an-ı Kerim Portalı Elifbâ içeriği: bölüm > ders (chapter) > alt ders (lesson) > grup > satır > karo.
/// Bilinmeyen alanlar yok sayılır; yalnız kullanılanlar okunur.
struct DiyanetData: Decodable, Sendable {
  struct Tile: Decodable, Sendable {
    var ar: String?
    /// Paket içi yol (`diyanet/...m4a`); `null` = Diyanet'te ses yok.
    var sound: String?
    var header: Bool?
    /// Arapça olmayan karo metni (başlık karoları, açıklama karoları), dile göre.
    var text: [String: String]?
    /// Odak harfi `{}` içinde işaretli yazı (`س{ا}ل`).
    var arMarked: String?
    var image: String?
  }
  struct Row: Decodable, Sendable {
    var tiles: [Tile]
    var gray: Bool?
    var ritmikSound: String?
  }
  struct Word: Decodable, Sendable {
    var ar: String?
    var sound: String?
  }
  struct Verse: Decodable, Sendable {
    var number: Int?
    var ayetNo: Int?
    var sound: String?
    var ar: String?
    var words: [Word]?
  }
  struct Group: Decodable, Sendable {
    /// `ayet`, `group-buttons`, `sib` ya da yok.
    var type: String?
    var title: [String: String]?
    var titleSound: String?
    var preNote: [String: String]?
    var preNoteSound: String?
    var note: [String: String]?
    var noteSound: String?
    /// Bütün grubu ritmik okuyan ses.
    var ritmik: String?
    var reference: String?
    var rows: [Row]?
    var verses: [Verse]?
    var footerVerses: [Verse]?
  }
  struct Lesson: Decodable, Sendable {
    var key: String
    var order: Int?
    var title: [String: String]?
    var description: [String: String]?
    var titleImage: String?
    var titleSound: String?
    var descriptionSound: String?
    var groups: [Group]?
  }
  struct Chapter: Decodable, Sendable {
    var key: String
    var order: Int?
    var number: Int?
    var title: [String: String]?
    var description: [String: String]?
    var lessons: [Lesson]
  }
  struct Part: Decodable, Sendable {
    var key: String
    var order: Int?
    var title: [String: String]?
    var chapters: [Chapter]
  }

  var parts: [Part]
}

// MARK: - Görseller (Resources/diyanet-img, pakete gömülü)

/// Diyanet Elifbâ PNG görselleri: ders başlık işaretleri (`baslik/`), şedde şemaları (`ders/eb/12/`), med işaretleri
/// (`ders/tc/26/`), satır içi dikey fetha (`fe_uz_1.png`) ve üç nokta (`uc_nokta.png`).
enum DiyanetImage {
  static let folder = "diyanet-img"

  /// JSON'daki ham görsel yolunu (`"/elifba/data/img/..."` ya da `"elifba/img/..."`) `diyanet-img/` altı göreli yola çevirir.
  static func relativePath(_ raw: String?) -> String? {
    guard var path = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return nil }
    while path.hasPrefix("/") { path.removeFirst() }
    for prefix in ["elifba/data/img/", "elifba/img/"] where path.hasPrefix(prefix) {
      path.removeFirst(prefix.count)
      break
    }
    guard !path.isEmpty, !path.split(separator: "/").contains("..") else { return nil }
    return path
  }

  /// Paket içindeki görsel dosyasının adresi; yoksa nil.
  static func url(_ raw: String?, bundle: Bundle = .main) -> URL? {
    guard let rel = relativePath(raw) else { return nil }
    let ns = rel as NSString
    let dir = ns.deletingLastPathComponent
    let sub = dir.isEmpty ? folder : "\(folder)/\(dir)"
    let file = ns.lastPathComponent as NSString
    return bundle.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension, subdirectory: sub)
  }

  /// İki renkli şedde şeması (koyu Arapça harf + kırmızı ok/çember): tema renklerine göre iki renge uyarlanır.
  static func isTwoColorDiagram(_ rel: String) -> Bool {
    rel.hasPrefix("ders/eb/12/") && !rel.hasSuffix("fe_uz_1.png")
  }

  /// Düz koyu metin işareti (`uc_nokta.png`): ana metin rengine boyanır.
  static func isInkSymbol(_ rel: String) -> Bool {
    rel == "uc_nokta.png"
  }

  /// Karma görsel+metin karosundaki baştaki `⁞ — ` / `⁞ - ` önekini temizler.
  static func stripLeadingSign(_ text: String) -> String {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard s.hasPrefix("⁞") else { return text }
    s.removeFirst()
    s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("—") || s.hasPrefix("-") {
      s.removeFirst()
      s = s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return s.isEmpty ? text : s
  }
}

// MARK: - Ders planı

/// Alt ders (Diyanet `lesson`): kimliği `<chapter>/<lesson>`.
struct DiyanetLessonRef: Identifiable, Sendable {
  var part: String
  var chapter: DiyanetData.Chapter
  var lesson: DiyanetData.Lesson
  var id: String { "\(chapter.key)/\(lesson.key)" }
  var isLastInChapter: Bool { chapter.lessons.last?.key == lesson.key }

  var tiles: [DiyanetData.Tile] {
    (lesson.groups ?? []).flatMap { $0.rows ?? [] }.flatMap(\.tiles)
  }
}

/// Bir bölümün ders grubu (Diyanet `chapter`) ve alt dersleri.
struct DiyanetChapterEntry: Identifiable, Sendable {
  var part: DiyanetData.Part
  var chapter: DiyanetData.Chapter
  var lessons: [DiyanetLessonRef]
  /// Katalogdaki ünite kimliği (`elifba:<chapter>`); yol ünitesinin kimliği.
  var unitID: String?
  var id: String { chapter.key }
}

/// Okumayı öğren ve Tecvid'in ders listesi. Kilit sırası bu düz sıradır.
///
/// Sıra ve ünite listesi katalogdan gelir (`LearnCatalogData`, kaynak türü `diyanet`: `<part>/<chapter>`); bugünkü düzen
/// (Okumayı öğren: `on-soz-giris` + `elifba` + `ekler/son-soz`; Tecvid: `tecvid` + `ekler/mushaflarda-yer-alan-isaretler` +
/// `uygulama`) gömülü `learn-catalog.json` içindedir. Sesi Okuma/Tecvid paketinde.
enum LearnDiyanetPlan {
  static let packBySection: [LearnSection: DiyanetPackID] = [.elifba: .okuma, .tajweed: .tecvid]

  static func chapters(
    _ section: LearnSection, data: DiyanetData? = LearnCatalog.diyanet, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog
  ) -> [DiyanetChapterEntry] {
    guard let data, section == .elifba || section == .tajweed else { return [] }
    return catalog.units(section).compactMap { unit in
      guard case .diyanet(let reference, _) = unit.source else { return nil }
      let bits = reference.split(separator: "/", maxSplits: 1).map(String.init)
      guard bits.count == 2, let part = data.parts.first(where: { $0.key == bits[0] }), let chapter = part.chapters.first(where: { $0.key == bits[1] }) else { return nil }
      return DiyanetChapterEntry(
        part: part, chapter: chapter,
        lessons: chapter.lessons.sorted { ($0.order ?? 0) < ($1.order ?? 0) }.map { DiyanetLessonRef(part: part.key, chapter: chapter, lesson: $0) },
        unitID: unit.id)
    }
  }

  static func lessons(_ section: LearnSection, data: DiyanetData? = LearnCatalog.diyanet, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog) -> [DiyanetLessonRef] {
    chapters(section, data: data, catalog: catalog).flatMap(\.lessons)
  }

  static func order(_ section: LearnSection, data: DiyanetData? = LearnCatalog.diyanet, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog) -> [String] {
    lessons(section, data: data, catalog: catalog).map(\.id)
  }

  static func ref(_ id: String, section: LearnSection, data: DiyanetData? = LearnCatalog.diyanet, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog) -> DiyanetLessonRef? {
    lessons(section, data: data, catalog: catalog).first { $0.id == id }
  }

  /// Ders grubu başlığı: Okumayı öğren'de numarası yoksa "N. " eklenir (Diyanet 1-7. dersleri numarasız verir).
  static func heading(_ entry: DiyanetChapterEntry, section: LearnSection, language: String = Localizer.shared.language.rawValue) -> String {
    let title = LearnCatalog.text(entry.chapter.title, language: language) ?? entry.chapter.key
    guard section == .elifba, entry.part.key == "elifba", let number = entry.chapter.number else { return title }
    return title.prefix(14).contains("\(number)") ? title : "\(number). \(title)"
  }
}

// MARK: - Tecvid eşleme tablosu

/// Diyanet tecvid dersi (chapter) -> bizim renkli ayet alıştırmaları (`learn-tajweed.json` ders kimliği). Eşleme katalogdaki
/// Tecvid ünitelerinin `tajweedLesson`/`tajweedExtras` alanlarından gelir. Ek alıştırmalar o ders grubunun son alt dersinin
/// sonuna eklenir. `rules` doluysa yalnız o kuralların örnek ve testleri alınır.
enum LearnDiyanetTajweedMap {
  struct Extra: Equatable, Sendable {
    var lesson: String
    var rules: Set<String>?
  }

  static func table(in catalog: LearnCatalogData) -> [String: [Extra]] {
    catalog.tajweedTable.mapValues { $0.map { Extra(lesson: $0.lesson, rules: $0.rules.map(Set.init)) } }
  }

  static var table: [String: [Extra]] { table(in: LearnCatalogStore.shared.catalog) }

  /// Ek alıştırma dersleri: yalnız `rules` süzgecindeki örnek ve testler kalır (kuralsız öğe süzgeçli derste atılır).
  static func lessons(for chapter: String, data: LearnTajweedData, catalog: LearnCatalogData = LearnCatalogStore.shared.catalog) -> [LearnTajweedData.Lesson] {
    var out: [LearnTajweedData.Lesson] = []
    for extra in table(in: catalog)[chapter] ?? [] {
      guard var lesson = data.lessons.first(where: { $0.id == extra.lesson }) else { continue }
      if let keep = extra.rules {
        lesson.rules = (lesson.rules ?? []).filter { keep.contains($0) }
        lesson.colorClasses = Array(Set(lesson.rules?.compactMap { data.rules[$0]?.quranComClass } ?? [])).sorted()
        lesson.examples = lesson.examples?.filter { item in item.rule.map { keep.contains(LearnTajweedBuilder.baseRule($0)) } ?? false }
        lesson.tests = lesson.tests?.filter { item in item.rule.map { keep.contains(LearnTajweedBuilder.baseRule($0)) } ?? false }
      }
      out.append(lesson)
    }
    return out
  }
}
