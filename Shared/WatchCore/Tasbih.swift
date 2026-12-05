import Foundation

/// Zikirmatik sayacı (yalnız saatte; telefona senkron yok). Her 33'te hafif, 99'da güçlü titreşim; 99'dan sonraki
/// dokunuş yeni tur başlatır. Bugünün toplamı gece yarısı sıfırlanır.
nonisolated struct TasbihCounter: Codable, Equatable, Sendable {
  var count = 0
  /// Tamamlanan tur sayısı.
  var laps = 0
  /// Bugünün toplamı ve ait olduğu gün "YYYY-MM-DD".
  var total = 0
  var day = ""

  enum Event: Equatable, Sendable { case none, light, strong }

  /// Gösterilen tur numarası (1'den).
  var round: Int { laps + 1 }

  func todayTotal(_ dayKey: String) -> Int { day == dayKey ? total : 0 }

  mutating func tap(dayKey: String) -> Event {
    if day != dayKey { day = dayKey; total = 0 }
    if count >= 99 { count = 0; laps += 1 }
    count += 1
    total += 1
    if count == 99 { return .strong }
    return count % 33 == 0 ? .light : .none
  }

  mutating func reset() {
    count = 0
    laps = 0
  }
}
