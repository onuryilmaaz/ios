import ActivityKit
import Foundation

/// Uygulamadan yerel başlayan Canlı Etkinlikler (push yok): vakit girdi, zikirmatik.
/// `kind` türü belirler; `ContentState` iki türün alanlarını taşır, kullanılmayanlar varsayılan kalır.
nonisolated public struct SalahMomentAttributes: ActivityAttributes {
  public static let kindPrayer = "prayer"
  public static let kindDhikr = "dhikr"

  nonisolated public struct ContentState: Codable, Hashable, Sendable {
    // Vakit girdi
    /// "pending" (Kıldım / Ertele), "done", "snooze".
    public var phase: String = "pending"
    /// Kanonik Türkçe ad ("Öğle"); gösterirken çevrilir.
    public var prayerName: String = ""
    public var nextPrayer: String = ""
    /// Sıradaki vaktin girişi (epoch ms), 0 ise bilinmiyor.
    public var nextAtMs: Double = 0
    /// Giriş saati ("12:58").
    public var timeText: String = ""

    // Zikirmatik
    public var dhikrName: String = ""
    public var count: Int = 0
    public var target: Int = 33
    public var round: Int = 1
    public var total: Int = 0

    public init() {}
  }

  public var kind: String

  public init(kind: String) { self.kind = kind }
}
