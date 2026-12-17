import ActivityKit
import Foundation

nonisolated public struct SitePongActivityAttributes: ActivityAttributes {
  nonisolated public struct ContentState: Codable, Hashable {
    public var prayerName: String
    public var nextPrayer: String
    public var endTimeMs: Double
    /// "current": prayerName vakti içindeyiz, endTimeMs = vaktin çıkışı.
    /// "upcoming": prayerName vakti henüz girmedi, endTimeMs = vaktin girişi.
    public var mode: String
    /// current modda vaktin giriş anı (ilerleme halkası için), yoksa 0.
    public var startTimeMs: Double
    /// İsteğe bağlı "sonraki pencere": endTimeMs geçtiğinde push gelmese de görünüm kendi sayacıyla bunu gösterir.
    public var followName: String?
    public var followNext: String?
    public var followEndMs: Double?
    public var compactCountdown: Bool?
    public var followMode: String?
    public var followStartMs: Double?

    public init(
      prayerName: String, nextPrayer: String, endTimeMs: Double,
      mode: String = "current", startTimeMs: Double = 0,
      followName: String? = nil, followNext: String? = nil, followEndMs: Double? = nil,
      followMode: String? = nil, followStartMs: Double? = nil
    ) {
      self.prayerName = prayerName
      self.nextPrayer = nextPrayer
      self.endTimeMs = endTimeMs
      self.mode = mode
      self.startTimeMs = startTimeMs
      self.followName = followName
      self.followNext = followNext
      self.followEndMs = followEndMs
      self.followMode = followMode
      self.followStartMs = followStartMs
    }
  }

  public init() {}
}
