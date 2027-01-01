import Foundation

// Okuma kursu (sözleşme: .orkestra/okuma-kursu.md): kelime okunuş verisi (`learn-word-reading.json`), ders aşamaları,
// okuma ayetleri, hatırlama kelimeleri ve "bugünün dersi" kararı. Saf mantık.

/// Kelimenin okunuşu. `r`: [tr, la]; `x`: [[3 yanlış tr], [3 yanlış la]]; `t`: [kural, yer]; `h`: [[hece, tr, la, kural]].
struct LearnWordReading: Codable, Equatable, Sendable {
  var r: [String]
  var x: [[String]]?
  var t: [String]?
  var h: [[String]]?

  private struct File: Codable { var version: Int; var words: [String: LearnWordReading] }

  /// Paketteki veri; ilk kullanımda bir kez yüklenir.
  static let all: [String: LearnWordReading] = LearnCatalog.load(File.self, "learn-word-reading", bundle: .main)?.words ?? [:]

  static func key(_ word: LearnWordKey) -> String { "\(word.s):\(word.a):\(word.w)" }

  /// Dil sütunu: tr -> 0, diğerleri -> 1; Arapça arayüzde Latin okunuş yok.
  static func column(_ language: String) -> Int? { language == "ar" ? nil : language == "tr" ? 0 : 1 }

  func latin(_ language: String) -> String? {
    guard let column = Self.column(language), r.indices.contains(column), !r[column].isEmpty else { return nil }
    return r[column]
  }

  /// Üç yanlış okunuş (doğruya ve birbirine eşit olmayan); yoksa nil.
  func wrongReadings(_ language: String) -> [String]? {
    guard let column = Self.column(language), let right = latin(language), let x, x.indices.contains(column) else { return nil }
    var seen: Set<String> = [right]
    let out = x[column].filter { !$0.isEmpty && seen.insert($0).inserted }
    return out.count == 3 ? out : nil
  }

  /// Heceler: Arapça ve dildeki okunuş (Arapça arayüzde okunuş yok).
  func syllables(_ language: String) -> [LearnSyllable] {
    (h ?? []).compactMap { item in
      guard item.count >= 3, !item[0].isEmpty else { return nil }
      return LearnSyllable(arabic: item[0], reading: Self.column(language).map { item[1 + $0] })
    }
  }

  var tipKey: String? {
    let keys = ["ustun": "tipFatha", "esre": "tipKasra", "otre": "tipDamma", "med": "tipLong", "kisa": "tipShort"]
    return t?.first.flatMap { keys[$0] }.map { "learn.read.\($0)" }
  }
}

/// Dersin aşaması (ilerleme çubuğunun parçası).
enum LearnStage: String, CaseIterable, Sendable {
  case recall, learn, read
  var titleKey: String { "learn.read.\(rawValue)" }
}

/// Derste okunacak ayet ya da uzun ayetin kelime aralığı (konum 1'den).
struct LearnReadingPart: Equatable, Sendable {
  var s: Int
  var a: Int
  var from: Int
  var to: Int
  var total: Int
  var ref: LearnWordsData.Ref { .init(s: s, a: a, w: nil) }
  var isPartial: Bool { from > 1 || to < total }
}

/// Derse başlarken hatırlanacak kelime; `due`: tekrar kartının vakti gelmiş.
struct LearnRecallWord: Equatable, Sendable {
  var key: LearnWordKey
  var due: Bool
}

extension LearnWordsPlan {
  /// Bundan uzun ayet derse düşen kelime aralığıyla gösterilir.
  static let longVerse = 12

  /// Namaz dersinin okuma ayetleri: ders, kendi ilk yeni kelimesinin ayetinden (ilk ders surenin başından) sonraki
  /// dersin ilk yeni kelimesine kadar okur; sınır ayetin ortasındaysa kısa ayet iki derste de görünür.
  static func readingParts(_ lesson: Lesson, in lessons: [Lesson], data: LearnWordsData?) -> [LearnReadingPart] {
    guard case .prayer(let group, _, _) = lesson.kind, let words = data?.prayer.first(where: { $0.id == group })?.words else { return [] }
    var refs: [LearnWordsData.Ref] = [], counts: [Int] = []
    for word in words {
      let ref = LearnWordsData.Ref(s: word.s, a: word.a, w: nil)
      if refs.last != ref { refs.append(ref); counts.append(0) }
      counts[counts.count - 1] = max(counts[counts.count - 1], word.w)
    }
    func position(_ word: Word) -> (verse: Int, w: Int)? {
      refs.firstIndex(of: .init(s: word.s, a: word.a, w: nil)).map { ($0, word.w) }
    }
    let siblings = lessons.filter { if case .prayer(let g, _, _) = $0.kind { g == group } else { false } }
    guard let index = siblings.firstIndex(where: { $0.id == lesson.id }) else { return [] }
    let start = index == 0 ? (verse: 0, w: 1) : siblings[index].words.first.flatMap(position)
    let next = index + 1 < siblings.count ? siblings[index + 1].words.first.flatMap(position) : nil
    guard let start else { return [] }
    let last = next.map { $0.w == 1 ? $0.verse - 1 : $0.verse } ?? refs.count - 1
    guard start.verse <= last else { return [] }
    return (start.verse...last).compactMap { v in
      let total = counts[v]
      var from = 1, to = total
      if total > longVerse {
        if v == start.verse { from = start.w }
        if let next, next.verse == v { to = next.w - 1 }
      }
      return from <= to ? LearnReadingPart(s: refs[v].s, a: refs[v].a, from: from, to: to, total: total) : nil
    }
  }
}

/// Öğren ana ekranındaki "bugünün dersi".
enum LearnToday {
  static let recallLimit = 4

  /// En çok 4 kelime: önce vakti gelmiş `w:` kartları, kalanı önceki dersin kelimeleri. İlk derste yok.
  static func recall(index: Int, lessons: [LearnWordsPlan.Lesson], due: [String]) -> [LearnRecallWord] {
    guard index > 0, lessons.indices.contains(index) else { return [] }
    var seen = Set(lessons[index].words.map(\.key))
    var out: [LearnRecallWord] = []
    for key in due.compactMap(LearnWordKey.init(cardID:)) where out.count < recallLimit && seen.insert(key).inserted {
      out.append(.init(key: key, due: true))
    }
    for word in lessons[index - 1].words where out.count < recallLimit && seen.insert(word.key).inserted {
      out.append(.init(key: word.key, due: false))
    }
    return out
  }

  /// Kart yalnız kullanıcının son çalıştığı (yoksa önerilen) kurs Kelimeler ise ya da hiçbiri yoksa görünür.
  static func showsToday(preferred: LearnSection?, recommended: LearnSection?, available: [LearnSection]) -> Bool {
    guard available.contains(.words) else { return false }
    let pick = [preferred, recommended].compactMap { $0 }.first { available.contains($0) }
    return pick == nil || pick == .words
  }
}
