import Foundation

/// Kilit ekranı saatlik ayet havuzu (`Resources/lockVerses.json`) ve saf yardımcılar.
enum LockVerses {
  private struct File: Decodable { let verses: [TopicRef] }

  /// Bir günde en çok bu kadar ayet saklanır (24 saat için yeter).
  static let maxItems = 24

  static func pool(from data: Data) -> [TopicRef] {
    (try? JSONDecoder().decode(File.self, from: data))?.verses ?? []
  }

  static let refs: [TopicRef] = {
    guard let url = Bundle.main.url(forResource: "lockVerses", withExtension: "json"), let data = try? Data(contentsOf: url)
    else { return [] }
    return pool(from: data)
  }()

  /// O güne özgü kararlı sıra.
  static func order(_ refs: [TopicRef], date: String) -> [TopicRef] {
    TopicPicker.shuffled(refs, seed: "lock|" + date)
  }

  /// Saat -> öğe sırası (widget'taki `LockVerseDay.item(at:)` ile aynı kural).
  static func index(hour: Int, count: Int) -> Int? {
    count > 0 ? hour % count : nil
  }

  /// Saklı gün istenen günle eşleşmezse nil (widget eski mantığa döner).
  static func index(storedDate: String, day: String, hour: Int, count: Int) -> Int? {
    storedDate == day ? index(hour: hour, count: count) : nil
  }
}
