import SwiftUI
import UIKit

/// Dernek logosunun silik filigranı (gri tonlamalı, kabı yok, dokunma almaz). Widget uzantısı ve Apple Watch hedefleri ortak
/// derler. Yerleşim (karar 2026-12-10):
/// - `.edge`: yükseklik kabın %80'i, aspect fit, dikeyde ortada, sağ kenara (RTL'de sol) yaslı ve genişliğinin %25'i dışarıda.
/// - `.center`: kabın ortasında, genişliğin `widthFraction`'ı (saat ana ekranı %70).
struct OrgWatermark: View {
  enum Style: Equatable {
    case edge
    case center(widthFraction: CGFloat, heightFraction: CGFloat = 0.7)
  }

  /// Logonun işlenişi (ayardan): saatte PNG telefonda pişirilmiştir (`.none`).
  enum Treatment: Equatable {
    case none
    case gray(invert: Bool)
    /// Opak piksellerin tek renk silueti (şablon görüntü).
    case silhouette(white: Bool)
  }

  let image: UIImage
  var style: Style = .edge
  var treatment: Treatment = .gray(invert: false)
  var opacity: Double
  var lightPlate: Bool? = nil
  @Environment(\.layoutDirection) private var layoutDirection

  /// Widget'ta açık zeminde 0.10, koyu zeminde 0.14 (karar 2026-12-10: ortada, tam logo).
  static func widgetOpacity(dark: Bool) -> Double { dark ? 0.14 : 0.10 }
  /// Saatte (ana ekran ve dikdörtgen widget) 0.22: siyah zeminde daha silik değer görünmüyordu.
  static let watchOpacity = 0.22

  var body: some View {
    GeometryReader { geo in
      switch style {
      case .edge:
        let side = geo.size.height * 0.8
        let shift = side * 0.25
        mark
          .frame(width: side, height: side)
          .offset(x: layoutDirection == .rightToLeft ? -shift : shift)
          .frame(width: geo.size.width, height: geo.size.height, alignment: .trailing)
      case .center(let fraction, let heightFraction):
        // Logo kesilmez: genişliğin `fraction`'ı ve yüksekliğin `heightFraction`'ı kutusuna aspect fit.
        mark
          .frame(width: geo.size.width * fraction, height: geo.size.height * heightFraction)
          .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
      }
    }
    .clipped()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private var mark: some View {
    if let lightPlate {
      GeometryReader { bounds in
        let scale = min(bounds.size.width / image.size.width, bounds.size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let inset = min(width, height) * 0.07
        pixels
          .padding(inset)
          .frame(width: width, height: height)
          .background(lightPlate ? Color.white : Color(red: 21 / 255, green: 35 / 255, blue: 29 / 255),
                      in: .rect(cornerRadius: min(width, height) * 0.16))
          .position(x: bounds.size.width / 2, y: bounds.size.height / 2)
      }
      .opacity(opacity)
    } else {
      pixels.opacity(opacity)
    }
  }

  @ViewBuilder
  private var pixels: some View {
    switch treatment {
    case .none:
      Image(uiImage: image).resizable().scaledToFit()
    case .gray(let invert):
      if invert {
        Image(uiImage: image).resizable().scaledToFit().grayscale(1).colorInvert()
      } else {
        Image(uiImage: image).resizable().scaledToFit().grayscale(1)
      }
    case .silhouette(let white):
      Image(uiImage: image).renderingMode(.template).resizable().scaledToFit()
        .foregroundStyle(white ? Color.white : Color.black)
    }
  }
}
