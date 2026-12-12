import Foundation

/// Okuyanlar (kâriler): EveryAyah, Quran.com ve cdn.islamic.network ses kaynakları. Adlar özel ad olduğundan i18n'e girmez.
/// Ses URL'si, indirme ve izin listesi bu listeden beslenir; yerel indirme yolu kâri kimliğiyle kalır.
enum QuranReciters {
  struct Reciter: Equatable, Sendable {
    /// Ses adresinin kurulma biçimi.
    enum Source: Equatable, Sendable {
      /// `{s}{a}` yerine 3 haneli sure ve ayet (ör. 002255).
      case template(String)
      /// cdn.islamic.network: yolda bitrate, dosya adı global ayet numarası.
      case globalID(bitrate: Int)
    }
    let id: String
    let name: String
    let source: Source

    func url(surah: Int, verse: Int, globalVerseID: Int) -> URL? {
      switch source {
      case .template(let template):
        let key = String(format: "%03d%03d", surah, verse)
        return URL(string: template.replacingOccurrences(of: "{s}{a}", with: key))
      case .globalID(let bitrate):
        return URL(string: "https://cdn.islamic.network/quran/audio/\(bitrate)/\(id)/\(globalVerseID).mp3")
      }
    }
  }
  static let defaultID = "ar.alafasy"
  static let all: [Reciter] = [
    .init(id: "ea.ajamy", name: "Ahmed el-Acmi", source: .template("https://everyayah.com/data/ahmed_ibn_ali_al_ajamy_128kbps/{s}{a}.mp3")),
    .init(id: "qf.shuraym", name: "Suud eş-Şureym", source: .template("https://verses.quran.com/Shuraym/mp3/{s}{a}.mp3")),
    .init(id: "qf.shatri", name: "Ebubekir eş-Şatıri", source: .template("https://verses.quran.com/Shatri/mp3/{s}{a}.mp3")),
    .init(id: "qf.basit.mujawwad", name: "Abdülbasit Abdüssamed (Tahkik)", source: .template("https://verses.quran.com/AbdulBaset/Mujawwad/mp3/{s}{a}.mp3")),
    .init(id: "qf.basit.murattal", name: "Abdülbasit Abdüssamed (Tedvir)", source: .template("https://verses.quran.com/AbdulBaset/Murattal/mp3/{s}{a}.mp3")),
    .init(id: "qf.rifai", name: "Hani er-Rifai", source: .template("https://verses.quran.com/Rifai/mp3/{s}{a}.mp3")),
    .init(id: "ea.husary", name: "Mahmud Halil el-Husari", source: .template("https://everyayah.com/data/Husary_128kbps/{s}{a}.mp3")),
    .init(id: "ar.alafasy", name: "Mişari Raşid el-Affasi", source: .globalID(bitrate: 128)),
    .init(id: "ar.abdullahbasfar", name: "Abdullah Basfar", source: .globalID(bitrate: 128)),
  ]
  static func reciter(_ id: String) -> Reciter? { all.first { $0.id == id } }
  static func isAllowed(_ id: String) -> Bool { reciter(id) != nil }
  static func name(_ id: String) -> String { reciter(id)?.name ?? id }
}
