import ImageIO
import SwiftUI
import UIKit

/// Önbellekli uzak görsel. SwiftUI `AsyncImage` ilk istek iptal olursa ya da
/// düşerse bir daha denemiyor (açılışta ilk çizilen başlıkta avatar boş kalıyordu);
/// bu görünüm bellek önbelleğinden anında gösterir, yoksa birkaç kez yeniden dener.
struct RemoteImage<Placeholder: View>: View {
  let url: URL?
  var fit = false
  /// Verilirse görsel bu uzun kenara küçültülüp ana iş parçacığı dışında çözülür.
  var maxPixel: CGFloat?
  @ViewBuilder var placeholder: Placeholder
  @State private var image: UIImage?

  init(url: URL?, fit: Bool = false, maxPixel: CGFloat? = nil, @ViewBuilder placeholder: () -> Placeholder) {
    self.url = url
    self.fit = fit
    self.maxPixel = maxPixel
    self.placeholder = placeholder()
    _image = State(initialValue: url.flatMap { RemoteImageCache.shared.object(forKey: RemoteImageCache.key($0, maxPixel: maxPixel)) })
  }

  var body: some View {
    Group {
      if let image {
        if fit {
          Image(uiImage: image).resizable().scaledToFit()
        } else {
          Image(uiImage: image).resizable().scaledToFill()
        }
      } else {
        placeholder
      }
    }
    .task(id: url) { await load() }
  }

  private func load() async {
    guard let url else {
      image = nil
      return
    }
    let key = RemoteImageCache.key(url, maxPixel: maxPixel)
    if let cached = RemoteImageCache.shared.object(forKey: key) {
      image = cached
      return
    }
    for attempt in 0..<4 {
      if Task.isCancelled { return }
      if let (data, response) = try? await URLSession.shared.data(from: url),
        (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
        let loaded = await decode(data)
      {
        RemoteImageCache.shared.setObject(loaded, forKey: key)
        image = loaded
        return
      }
      try? await Task.sleep(for: .seconds(Double(attempt + 1) * 1.5))
    }
  }

  private func decode(_ data: Data) async -> UIImage? {
    guard let maxPixel else { return UIImage(data: data) }
    return await Task.detached(priority: .userInitiated) { RemoteImageCache.thumbnail(data, maxPixel: maxPixel) }.value
  }
}

enum RemoteImageCache {
  static let shared: NSCache<NSURL, UIImage> = {
    let cache = NSCache<NSURL, UIImage>()
    cache.countLimit = 64
    return cache
  }()

  /// Küçültülmüş kopya tam boyla karışmasın.
  static func key(_ url: URL, maxPixel: CGFloat?) -> NSURL {
    guard let maxPixel else { return url as NSURL }
    return (NSURL(string: "\(url.absoluteString)#\(Int(maxPixel))") ?? url as NSURL)
  }

  nonisolated static func thumbnail(_ data: Data, maxPixel: CGFloat) -> UIImage? {
    let options: [CFString: Any] = [
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image)
  }
}

/// Oturumdaki kullanıcının profil fotoğrafı; yoksa kişi simgesi.
struct UserAvatar: View {
  var iconColor: Color

  var body: some View {
    let auth = AuthStore.shared
    let url = auth.isAuthenticated ? auth.user?.avatarUrl.flatMap(URL.init(string:)) : nil
    RemoteImage(url: url) { Ionicon("person", size: 18, color: iconColor) }
  }
}
