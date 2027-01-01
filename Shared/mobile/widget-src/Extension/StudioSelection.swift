import Foundation

// Widget başına tasarım seçimi ve sayaçlar: saf kurallar. Uygulama (yazar) ve widget (okur) ortak derler.

/// `studio.index`: widget'ın seçebileceği tasarımlar; tasarımın kendisi `studio.design.<id>` anahtarında.
struct StudioIndexEntry: Codable,Equatable {
  var id,name:String
  var premium:Bool
  /// Tuvaldeki sayaç parçalarının kimlikleri.
  var counters:[String]
}
enum StudioStore {
  static let indexKey="studio.index"
  static let countersKey="studio.counters.v1"
  static let designPrefix="studio.design."
  /// Widget ayarındaki tasarım listesinin küçük resmi (PNG).
  static let thumbPrefix="studio.thumb."
  static let counterLimit=9999
  static func designKey(_ id:String)->String { designPrefix+id }
  static func thumbKey(_ id:String)->String { thumbPrefix+id }
  /// Artık yayınlanmayan tasarımların anahtarları.
  static func staleKeys(_ existing:some Sequence<String>,ids:[String])->[String] {
    let keep=Set(ids.flatMap { [designKey($0),thumbKey($0)] })
    return existing.filter { ($0.hasPrefix(designPrefix) || $0.hasPrefix(thumbPrefix)) && !keep.contains($0) }.sorted()
  }
  /// Seçili tasarım gösterilebiliyorsa kimliği; nil: varsayılan tasarım.
  /// `member`: Plus süresi geçerli. `free`: ücretsiz tasarım yayında (panel ve oturum izin veriyor).
  static func pick(_ selected:String?,index:[StudioIndexEntry],member:Bool,free:Bool)->String? {
    guard let selected,!selected.isEmpty,let entry=index.first(where:{ $0.id==selected }),
          member || (free && !entry.premium) else { return nil }
    return entry.id
  }
  /// `{day, values}` içinde `id` sayacını bir artırır. Gün değiştiyse sıfırdan; `keep` dışındaki kimlikler silinir
  /// (`keep` boşsa dizin okunamamıştır, silinmez).
  static func increment(_ stored:[String:Any]?,id:String,today:String,keep:Set<String>)->[String:Any] {
    var values=stored?["day"] as? String==today ? stored?["values"] as? [String:Int] ?? [:] : [:]
    if !keep.isEmpty { values=values.filter { keep.contains($0.key) || $0.key==id } }
    values[id]=min(counterLimit,max(0,values[id] ?? 0)+1)
    return ["day":today,"values":values]
  }
}
