import Foundation

/// Ayet işaretleri ve notları: cihazda; girişliyse hesaba eşitlenir (`UserDataSync`). Debug izole oturumda yazmaz.
@Observable
final class QuranBookmarkStore {
  static let shared = QuranBookmarkStore()
  struct Bookmark: Codable, Equatable, Identifiable {
    var surah: Int
    var verse: Int
    var createdAt: Double
    var id: String { "\(surah):\(verse)" }
  }
  private static let key = "QURAN_BOOKMARKS_V1"
  private(set) var items: [Bookmark] = []
  @ObservationIgnored private let write: (String, String?) -> Void
  @ObservationIgnored private let get: (String) -> String?

  init(get: @escaping (String) -> String? = { LocalStore.string($0) },
       write: @escaping (String, String?) -> Void = { if !DebugLaunch.isIsolated { LocalStore.set($1, for: $0) } }) {
    self.write = write
    self.get = get
    reload()
  }

  func reload() {
    items = []
    if let data = get(Self.key)?.data(using: .utf8), let list = try? JSONDecoder().decode([Bookmark].self, from: data) {
      items = list.filter { (1...114).contains($0.surah) && $0.verse >= 1 }
    }
  }

  func contains(_ surah: Int, _ verse: Int) -> Bool { items.contains { $0.surah == surah && $0.verse == verse } }
  /// İşaretliyse kaldırır, değilse ekler; yeni durumu döndürür.
  @discardableResult
  func toggle(_ surah: Int, _ verse: Int, now: Date = Date()) -> Bool {
    if let index = items.firstIndex(where: { $0.surah == surah && $0.verse == verse }) {
      items.remove(at: index)
      save()
      return false
    }
    guard (1...114).contains(surah), verse >= 1 else { return false }
    items.append(.init(surah: surah, verse: verse, createdAt: now.timeIntervalSince1970 * 1000))
    save()
    return true
  }
  func remove(_ surah: Int, _ verse: Int) {
    items.removeAll { $0.surah == surah && $0.verse == verse }
    save()
  }
  private func save() {
    if let data = try? JSONEncoder().encode(items) { write(Self.key, String(data: data, encoding: .utf8)) }
    UserDataSync.shared.changed()
  }
}

@Observable
final class QuranNoteStore {
  static let shared = QuranNoteStore()
  struct Note: Codable, Equatable, Identifiable {
    var id: String
    var surah: Int
    var verse: Int
    var text: String
    var createdAt: Double
    var updatedAt: Double
  }
  private static let key = "QURAN_NOTES_V1"
  private(set) var items: [Note] = []
  @ObservationIgnored private let write: (String, String?) -> Void
  @ObservationIgnored private let get: (String) -> String?

  init(get: @escaping (String) -> String? = { LocalStore.string($0) },
       write: @escaping (String, String?) -> Void = { if !DebugLaunch.isIsolated { LocalStore.set($1, for: $0) } }) {
    self.write = write
    self.get = get
    reload()
  }

  func reload() {
    items = []
    if let data = get(Self.key)?.data(using: .utf8), let list = try? JSONDecoder().decode([Note].self, from: data) {
      items = list.filter { (1...114).contains($0.surah) && $0.verse >= 1 }
    }
  }

  func note(_ surah: Int, _ verse: Int) -> Note? { items.first { $0.surah == surah && $0.verse == verse } }
  func has(_ surah: Int, _ verse: Int) -> Bool { note(surah, verse) != nil }
  /// Ayet başına en çok bir not; boş metin notu siler.
  func set(_ surah: Int, _ verse: Int, text: String, now: Date = Date()) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let stamp = now.timeIntervalSince1970 * 1000
    if let index = items.firstIndex(where: { $0.surah == surah && $0.verse == verse }) {
      if trimmed.isEmpty { items.remove(at: index) } else { items[index].text = trimmed; items[index].updatedAt = stamp }
    } else if !trimmed.isEmpty, (1...114).contains(surah), verse >= 1 {
      items.append(.init(id: UUID().uuidString, surah: surah, verse: verse, text: trimmed, createdAt: stamp, updatedAt: stamp))
    }
    save()
  }
  func remove(_ surah: Int, _ verse: Int) { set(surah, verse, text: "") }
  private func save() {
    if let data = try? JSONEncoder().encode(items) { write(Self.key, String(data: data, encoding: .utf8)) }
    UserDataSync.shared.changed()
  }
}
