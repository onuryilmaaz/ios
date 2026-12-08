import Foundation
import UIKit

/// Dernek logosunun App Group kapsayıcısındaki küçük PNG kopyası. Uygulama (`OrgLogoSync`) yazar; ana ekran widget'ları
/// ve paylaşım kartları okur. Üyelik yoksa, ayrılınca, çıkışta ya da modül kapanınca dosya silinir.
nonisolated enum OrgLogoShared {
  static let suite = "group.com.onur6541.salah.shared"
  static let directory = "OrgLogo"
  static let fileName = "org_logo.png"
  /// Kenar uzunluğu (piksel); widget'ta 16-18 pt, kartta 20 pt çizilir.
  static let pixelSize = 96

  /// Kapsayıcı içindeki dosya yolu (saf; testte geçici klasörle denenir).
  static func fileURL(in container: URL) -> URL {
    container.appendingPathComponent(directory, isDirectory: true).appendingPathComponent(fileName)
  }

  static var containerURL: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite) }

  static func load(in container: URL? = containerURL) -> UIImage? {
    guard let container, let data = try? Data(contentsOf: fileURL(in: container)) else { return nil }
    return UIImage(data: data)
  }

  static func write(_ png: Data, in container: URL) throws {
    let url = fileURL(in: container)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: url, options: .atomic)
  }

  /// Dosya yoksa da sessizce geçer. Silindiyse true.
  @discardableResult
  static func remove(in container: URL? = containerURL) -> Bool {
    guard let container else { return false }
    let url = fileURL(in: container)
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    return (try? FileManager.default.removeItem(at: url)) != nil
  }

  static func exists(in container: URL? = containerURL) -> Bool {
    guard let container else { return false }
    return FileManager.default.fileExists(atPath: fileURL(in: container).path)
  }
}
