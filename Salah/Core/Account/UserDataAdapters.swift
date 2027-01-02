import Foundation

/// Hesaba bağlı verinin yerel deposu (testte bellekte).
struct UserDataStorage {
  var get: (String) -> String?
  var set: (String?, String) -> Void
  /// Ön ekle başlayan kayıtlar; anahtarlar ön ek olmadan.
  var entries: (String) -> [String: String]

  static let live = UserDataStorage(
    get: { LocalStore.string($0) },
    set: { value, key in if !DebugLaunch.isIsolated { LocalStore.set(value, for: key) } },
    entries: { LocalStore.entries(prefix: $0) })

  func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
    get(key).flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
  }
  func encode<T: Encodable>(_ value: T, _ key: String) {
    if let data = try? JSONEncoder().encode(value) { set(String(data: data, encoding: .utf8), key) }
  }
}

/// Bir veri türü: motor yalnız bunu görür (`.orkestra/hesap-verisi.md`).
struct UserDataAdapter {
  let kind: String
  /// Yerel depo zaten kullanıcı anahtarlı: çıkışta saklanıp silinmez.
  var perUser = false
  var export: () -> [String: JSONValue]
  /// nil: sil. Geçersiz değer atlanır.
  var apply: ([String: JSONValue?]) -> Void
  var clear: () -> Void
  /// Kaydın kendi zamanı (ms); ilk eşitlemede kullanılır.
  var time: (String) -> Int64? = { _ in nil }
  /// Eski güne ait kayıt: yokluğu silme değildir, geleni yok sayılır.
  var expired: (String) -> Bool = { _ in false }
}

private extension JSONValue {
  var number: Double? {
    if case .number(let v) = self, v.isFinite, abs(v) < 1e15 { return v }
    return nil
  }
  var int: Int? { number.map { Int($0.rounded()) } }
  var ints: [Int]? {
    if case .array(let list) = self { return list.compactMap(\.int) }
    return nil
  }
}

enum UserDataAdapters {
  static func json<T: Encodable>(_ value: T) -> JSONValue? {
    (try? JSONEncoder().encode(value)).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
  }
  static func value<T: Decodable>(_ type: T.Type, _ json: JSONValue) -> T? {
    (try? JSONEncoder().encode(json)).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }

  /// `reload`: depo yazıldıktan sonra bellekteki hali tazelenecek tür.
  static func all(
    storage s: UserDataStorage, user: @escaping () -> String?, today: @escaping () -> String = { localDateString() },
    reload: @escaping (String) -> Void = { _ in }
  ) -> [UserDataAdapter] {
    let list = [
      bookmarks(s), notes(s), favorites(s), lastRead(s), mushafPage(s), mushafMark(s), mushafRead(s, today), hifz(s),
      duaFavorites(s), topics(s), journal(s), studio(s, user), ezkar(s, today), fitre(s), teheccud(s, today), kazaPerDay(s),
    ]
    return list.map { adapter in
      var out = adapter
      let (apply, clear, kind) = (adapter.apply, adapter.clear, adapter.kind)
      out.apply = { apply($0); reload(kind) }
      out.clear = { clear(); reload(kind) }
      return out
    }
  }

  // MARK: Ortak

  /// Dizi olarak saklanan türler: kayıt kimliğine göre güncelle, ekle, sil.
  private static func list<T: Codable>(
    _ s: UserDataStorage, _ kind: String, _ key: String, id: @escaping (T) -> String,
    encode: @escaping (T) -> JSONValue?, decode: @escaping (String, JSONValue) -> T?,
    insert: @escaping (inout [T], T) -> Void = { $0.append($1) }
  ) -> UserDataAdapter {
    UserDataAdapter(
      kind: kind,
      export: {
        (s.decode([T].self, key) ?? []).reduce(into: [:]) { out, item in out[id(item)] = encode(item) }
      },
      apply: { changes in
        var items = s.decode([T].self, key) ?? []
        for (itemID, value) in changes.sorted(by: { $0.key < $1.key }) {
          guard let value else { items.removeAll { id($0) == itemID }; continue }
          guard let item = decode(itemID, value) else { continue }
          if let i = items.firstIndex(where: { id($0) == itemID }) { items[i] = item } else { insert(&items, item) }
        }
        s.encode(items, key)
      },
      clear: { s.set(nil, key) })
  }

  /// Tek kayıtlı türler.
  private static func single(
    _ s: UserDataStorage, _ kind: String, _ id: String, _ key: String,
    read: @escaping () -> JSONValue?, write: @escaping (JSONValue) -> Void
  ) -> UserDataAdapter {
    UserDataAdapter(
      kind: kind,
      export: { read().map { [id: $0] } ?? [:] },
      apply: { changes in
        guard let change = changes[id] else { return }
        if let value = change { write(value) } else { s.set(nil, key) }
      },
      clear: { s.set(nil, key) })
  }

  private static func verseID(_ id: String) -> (surah: Int, verse: Int)? {
    let parts = id.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2, (1...114).contains(parts[0]), parts[1] >= 1, "\(parts[0]):\(parts[1])" == id else { return nil }
    return (parts[0], parts[1])
  }

  private static func ms(_ value: Double) -> JSONValue { .number(value.rounded()) }

  // MARK: Kur'an

  private static func bookmarks(_ s: UserDataStorage) -> UserDataAdapter {
    typealias B = QuranBookmarkStore.Bookmark
    let key = "QURAN_BOOKMARKS_V1"
    var out = list(
      s, "quran-bookmark", key, id: { (b: B) in b.id }, encode: { .object(["createdAt": ms($0.createdAt)]) },
      decode: { id, v in
        guard let ref = verseID(id), let at = v["createdAt"]?.number else { return nil }
        return B(surah: ref.surah, verse: ref.verse, createdAt: at)
      })
    out.time = { id in (s.decode([B].self, key) ?? []).first { $0.id == id }.map { Int64($0.createdAt) } }
    return out
  }

  private static func notes(_ s: UserDataStorage) -> UserDataAdapter {
    typealias N = QuranNoteStore.Note
    let key = "QURAN_NOTES_V1"
    var out = list(
      s, "quran-note", key, id: { (n: N) in "\(n.surah):\(n.verse)" },
      encode: { .object(["id": .string($0.id), "text": .string($0.text), "createdAt": ms($0.createdAt), "updatedAt": ms($0.updatedAt)]) },
      decode: { id, v in
        guard let ref = verseID(id), let noteID = v["id"]?.stringValue, let text = v["text"]?.stringValue, !text.isEmpty,
          let created = v["createdAt"]?.number, let updated = v["updatedAt"]?.number else { return nil }
        return N(id: noteID, surah: ref.surah, verse: ref.verse, text: text, createdAt: created, updatedAt: updated)
      })
    out.time = { id in (s.decode([N].self, key) ?? []).first { "\($0.surah):\($0.verse)" == id }.map { Int64($0.updatedAt) } }
    return out
  }

  private static func favorites(_ s: UserDataStorage) -> UserDataAdapter {
    let key = "QURAN_FAVORITE_SURAHS"
    return single(s, "quran-favorites", "list", key,
      read: { s.decode([Int].self, key).map { .object(["ids": .array($0.map { .number(Double($0)) })]) } },
      write: { v in
        guard let ids = v["ids"]?.ints else { return }
        s.encode(ids.filter { (1...114).contains($0) }, key)
      })
  }

  private static func lastRead(_ s: UserDataStorage) -> UserDataAdapter {
    typealias L = QuranReadingStore.LastRead
    let key = "QURAN_LAST_READ"
    var out = single(s, "quran-last", "last", key,
      read: {
        s.decode(L.self, key).map {
          .object(["surahId": .number(Double($0.surahId)), "surahName": .string($0.surahName),
                   "verseNumber": .number(Double($0.verseNumber)), "updatedAt": ms($0.updatedAt)])
        }
      },
      write: { v in
        guard let surah = v["surahId"]?.int, (1...114).contains(surah), let name = v["surahName"]?.stringValue,
          let verse = v["verseNumber"]?.int, verse >= 1, let at = v["updatedAt"]?.number else { return }
        s.encode(L(surahId: surah, surahName: name, verseNumber: verse, updatedAt: at), key)
      })
    out.time = { _ in s.decode(L.self, key).map { Int64($0.updatedAt) } }
    return out
  }

  private static func mushafPage(_ s: UserDataStorage) -> UserDataAdapter {
    let key = "QURAN_MUSHAF_PAGE"
    return single(s, "mushaf-page", "page", key,
      read: { s.get(key).flatMap(Int.init).map { .object(["page": .number(Double($0))]) } },
      write: { v in
        if let page = v["page"]?.int, (1...604).contains(page) { s.set(String(page), key) }
      })
  }

  private static func mushafMark(_ s: UserDataStorage) -> UserDataAdapter {
    typealias M = QuranReadingStore.Mark
    let key = "QURAN_MUSHAF_MARK"
    return single(s, "mushaf-mark", "mark", key,
      read: { s.decode(M.self, key).map { .object(["page": .number(Double($0.page)), "line": .number(Double($0.line))]) } },
      write: { v in
        if let page = v["page"]?.int, let line = v["line"]?.int, (1...604).contains(page), (0..<15).contains(line) {
          s.encode(M(page: page, line: line), key)
        }
      })
  }

  private static func mushafRead(_ s: UserDataStorage, _ today: @escaping () -> String) -> UserDataAdapter {
    typealias Saved = MushafReadLog.Saved
    let key = MushafReadLog.key
    return UserDataAdapter(
      kind: "mushaf-read",
      export: {
        guard let saved = s.decode(Saved.self, key) else { return [:] }
        return saved.pages.reduce(into: [:]) { $0["\(saved.date):\($1)"] = .bool(true) }
      },
      apply: { changes in
        let day = today()
        var saved = s.decode(Saved.self, key) ?? Saved(date: day, pages: [])
        if saved.date != day { saved = Saved(date: day, pages: []) }
        for (id, value) in changes.sorted(by: { $0.key < $1.key }) {
          let parts = id.split(separator: ":")
          guard parts.count == 2, parts[0] == day, let page = Int(parts[1]), (1...604).contains(page) else { continue }
          if value == nil { saved.pages.removeAll { $0 == page } }
          else if value?.boolValue == true, !saved.pages.contains(page) { saved.pages.append(page) }
        }
        s.encode(saved, key)
      },
      clear: { s.set(nil, key) },
      expired: { !$0.hasPrefix(today() + ":") })
  }

  private static func hifz(_ s: UserDataStorage) -> UserDataAdapter {
    typealias C = HifzPlan.Card
    return list(
      s, "hifz", "@salah_hifz_v1", id: { (c: C) in c.id },
      encode: {
        .object(["globalId": .number(Double($0.globalId)), "box": .number(Double($0.box)), "due": .string($0.due),
                 "reviews": .number(Double($0.reviews)), "lapses": .number(Double($0.lapses))])
      },
      decode: { id, v in
        guard let ref = verseID(id), let global = v["globalId"]?.int, (1...6236).contains(global),
          let box = v["box"]?.int, let due = v["due"]?.stringValue, due.count == 10,
          let reviews = v["reviews"]?.int, let lapses = v["lapses"]?.int else { return nil }
        return C(surah: ref.surah, verse: ref.verse, globalId: global, box: min(max(box, 0), HifzPlan.intervals.count - 1),
                 due: due, reviews: max(reviews, 0), lapses: max(lapses, 0))
      },
      insert: { cards, card in
        cards.append(card)
        cards.sort { ($0.surah, $0.verse) < ($1.surah, $1.verse) }
      })
  }

  // MARK: Dua ve konular

  private static func duaFavorites(_ s: UserDataStorage) -> UserDataAdapter {
    list(s, "dua-favorite", "DUA_FAVORITES", id: { (id: String) in id }, encode: { _ in .bool(true) },
         decode: { id, v in v.boolValue == true ? id : nil })
  }

  private static func topics(_ s: UserDataStorage) -> UserDataAdapter {
    list(s, "topic-saved", TopicSavedStore.key, id: { (id: String) in id }, encode: { _ in .bool(true) },
         decode: { id, v in v.boolValue == true && TopicRef(id: id)?.id == id ? id : nil },
         insert: { $0.insert($1, at: 0) })
  }

  private static func journal(_ s: UserDataStorage) -> UserDataAdapter {
    typealias E = DuaJournalEntry
    let key = "@salah_dua_journal_v1"
    var out = list(
      s, "dua-journal", key, id: { (e: E) in e.id },
      encode: { e in
        var v: [String: JSONValue] = ["title": .string(e.title), "text": .string(e.text), "updatedAt": .number(e.updatedAt)]
        if let r = e.reminder { v["reminder"] = json(r) }
        return .object(v)
      },
      decode: { id, v in
        guard let title = v["title"]?.stringValue, let text = v["text"]?.stringValue, let updated = v["updatedAt"]?.number else { return nil }
        var reminder: E.Reminder?
        if let raw = v["reminder"], raw != .null {
          guard let r = value(E.Reminder.self, raw), (0...23).contains(r.hour), (0...59).contains(r.minute),
            r.days.allSatisfy({ (0...6).contains($0) }) else { return nil }
          reminder = r
        }
        return E(id: id, title: title, text: text, reminder: reminder, updatedAt: updated)
      },
      // Yeni kayıt en üstte (depodaki sıra).
      insert: { entries, entry in
        entries.insert(entry, at: entries.firstIndex { $0.updatedAt < entry.updatedAt } ?? entries.count)
      })
    out.time = { id in (s.decode([E].self, key) ?? []).first { $0.id == id }.map { Int64($0.updatedAt * 1000) } }
    return out
  }

  // MARK: Studio

  private static func studio(_ s: UserDataStorage, _ user: @escaping () -> String?) -> UserDataAdapter {
    func book() -> (key: String, book: StudioBook)? {
      user().map { (StudioSync.key($0), s.decode(StudioBook.self, StudioSync.key($0)) ?? StudioBook()) }
    }
    return UserDataAdapter(
      kind: "studio", perUser: true,
      export: {
        (book()?.book.items ?? []).reduce(into: [:]) { out, design in
          if !design.id.isEmpty { out[design.id] = json(design) }
        }
      },
      apply: { changes in
        guard var current = book(), case .object(let defaults)? = json(StudioDesign()) else { return }
        for (id, change) in changes.sorted(by: { $0.key < $1.key }) {
          guard let change else { current.book.items.removeAll { $0.id == id }; continue }
          // Varsayılan değerleri yazmayan gönderen de okunabilsin.
          guard case .object(let fields) = change,
            var design = value(StudioDesign.self, .object(defaults.merging(fields) { $1 })) else { continue }
          design.id = id
          if let i = current.book.items.firstIndex(where: { $0.id == id }) { current.book.items[i] = design }
          else { current.book.items.append(design) }
        }
        s.encode(current.book, current.key)
      },
      clear: { if let user = user() { s.set(nil, StudioSync.key(user)) } })
  }

  // MARK: Günlük kayıtlar ve tekiller

  private static func ezkar(_ s: UserDataStorage, _ today: @escaping () -> String) -> UserDataAdapter {
    typealias State = EzkarProgressStore.State
    let key = EzkarProgressStore.key
    return UserDataAdapter(
      kind: "ezkar",
      export: {
        guard let state = s.decode(State.self, key), state.date == today() else { return [:] }
        var out: [String: JSONValue] = [:]
        for session in EzkarSession.allCases {
          for (id, count) in state.counts(session) { out["\(state.date):\(session.rawValue):\(id)"] = .number(Double(count)) }
        }
        return out
      },
      apply: { changes in
        let day = today()
        var state = s.decode(State.self, key) ?? State(date: day)
        if state.date != day { state = State(date: day) }
        for (id, value) in changes {
          let parts = id.split(separator: ":", maxSplits: 2).map(String.init)
          guard parts.count == 3, parts[0] == day, let session = EzkarSession(rawValue: parts[1]) else { continue }
          var count: Int?
          if let value {
            guard let number = value.int, number >= 0 else { continue }
            // Sıfırlanan sayaç depoda tutulmaz.
            count = number > 0 ? number : nil
          }
          if session == .morning { state.morning[parts[2]] = count } else { state.evening[parts[2]] = count }
        }
        s.encode(state, key)
      },
      clear: { s.set(nil, key) },
      expired: { !$0.hasPrefix(today() + ":") })
  }

  private static func fitre(_ s: UserDataStorage) -> UserDataAdapter {
    let head = "@salah_fitre_paid_"
    return UserDataAdapter(
      kind: "fitre",
      export: { s.entries(head).reduce(into: [:]) { if $1.value == "true" { $0[$1.key] = .bool(true) } } },
      apply: { changes in
        for (year, value) in changes where Int(year) != nil {
          if value == nil { s.set(nil, head + year) } else if value?.boolValue == true { s.set("true", head + year) }
        }
      },
      clear: { for year in s.entries(head).keys { s.set(nil, head + year) } })
  }

  private static func teheccud(_ s: UserDataStorage, _ today: @escaping () -> String) -> UserDataAdapter {
    let key = GoalsWidgetSync.teheccudDaysKey
    // Depo yalnız bu ayı tutar: eski ay "eski gün" sayılır.
    func current(_ day: String) -> Bool { day.count == 10 && day.hasPrefix(String(today().prefix(7))) }
    return UserDataAdapter(
      kind: "teheccud",
      export: { (s.decode([String].self, key) ?? []).reduce(into: [:]) { $0[$1] = .bool(true) } },
      apply: { changes in
        var days = Set((s.decode([String].self, key) ?? []).filter(current))
        for (day, value) in changes where current(day) {
          if value == nil { days.remove(day) } else if value?.boolValue == true { days.insert(day) }
        }
        s.encode(days.sorted(), key)
      },
      clear: { s.set(nil, key) },
      expired: { !current($0) })
  }

  private static func kazaPerDay(_ s: UserDataStorage) -> UserDataAdapter {
    let key = "@salah_kaza_per_day_v1"
    return single(s, "kaza-per-day", "n", key,
      read: { s.get(key).flatMap(Int.init).map { .object(["n": .number(Double($0))]) } },
      write: { v in
        if let n = v["n"]?.int, (1...20).contains(n) { s.set(String(n), key) }
      })
  }
}
