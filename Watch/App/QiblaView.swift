import CoreLocation
import SwiftUI
import WatchKit

/// Saatin pusulası: cihazın yönü (CLLocationManager heading). Pusula ya da izin yoksa yalnız sabit açı gösterilir.
@MainActor
@Observable
final class WatchCompass: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  /// Saatin yönü (kuzeyden derece); henüz ölçüm yoksa nil.
  private(set) var heading: Double?
  private(set) var denied = false
  let available = CLLocationManager.headingAvailable()
  @ObservationIgnored private var feedback = QiblaMath.Feedback()

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    manager.headingFilter = kCLHeadingFilterNone
    manager.distanceFilter = 100
  }

  func start() {
    heading = nil
    feedback = .init()
    guard available else { return }
    switch manager.authorizationStatus {
    case .notDetermined: manager.requestWhenInUseAuthorization()
    case .denied, .restricted: denied = true
    default: denied = false
    }
    // Gerçek kuzey için konum de gerekir; izin yoksa manyetik yön kullanılır.
    manager.startUpdatingHeading()
    manager.startUpdatingLocation()
  }

  func stop() {
    manager.stopUpdatingHeading()
    manager.stopUpdatingLocation()
  }

  /// Hizalanma ve bölge değişimi titreşimi.
  func feedback(bearing: Double) {
    guard let heading else { return }
    for event in feedback.update(.init(delta: QiblaMath.delta(bearing: bearing, heading: heading))) {
      WKInterfaceDevice.current().play(event == .success ? .success : .click)
    }
  }

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    Task { @MainActor in
      self.denied = status == .denied || status == .restricted
      if status == .authorizedWhenInUse || status == .authorizedAlways {
        manager.startUpdatingHeading()
        manager.startUpdatingLocation()
      }
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    let (t, m, a) = (newHeading.trueHeading, newHeading.magneticHeading, newHeading.headingAccuracy)
    Task { @MainActor in
      guard let value = QiblaMath.heading(trueHeading: t, magneticHeading: m, accuracy: a) else { return }
      // Yumuşatma yok: olay kesilince ibre yarı yolda kalmasın.
      self.heading = value
    }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    // Gerçek kuzey güncel konum ister; ekran kapanınca stop() durdurur.
  }

  nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

struct QiblaView: View {
  let model: WatchModel
  @State private var compass = WatchCompass()
  @Environment(\.isLuminanceReduced) private var ambient

  var body: some View {
    let theme = model.theme
    Group {
      if let qibla = model.state?.qibla {
        if let heading = compass.heading {
          dial(qibla, heading: heading, theme: theme)
        } else {
          fixed(qibla, theme: theme)
        }
      } else {
        EmptyStateView(theme: theme, message: WL.t("watch.openPhone"))
      }
    }
    .environment(\.layoutDirection, .leftToRight)
    // Filigran ekranın tamamına göre ortada, pusulayla dönmeden, içeriğin arkasında.
    .watchOrgWatermark(model, ambient: ambient)
    .onAppear { compass.start() }
    .onDisappear { compass.stop() }
  }

  private func degrees(_ bearing: Double) -> Int { Int(bearing.rounded()) % 360 }

  /// "Kıble 152°, güneydoğu".
  private func angleText(_ bearing: Double) -> String {
    let dir = WL.t("watch.dir\(Int((bearing + 22.5) / 45) % 8)")
    return WL.t("watch.qiblaAngle", String(degrees(bearing)), dir)
  }

  /// Pusula: sabit üst işaret telefonun baktığı yön; ibre kıbleyi gösterir, hizalanınca altın rengi olur.
  private func dial(_ qibla: WatchState.Qibla, heading: Double, theme: WatchTheme) -> some View {
    let delta = QiblaMath.delta(bearing: qibla.bearing, heading: heading)
    let aligned = QiblaMath.Alignment(delta: delta).aligned
    let tint = aligned ? theme.gold : theme.accent
    return VStack(spacing: 2) {
      GeometryReader { geo in
        let side = min(geo.size.width, geo.size.height)
        ZStack {
          Circle().stroke(theme.surface, lineWidth: side * 0.05)
          // Bakış yönü işareti.
          Capsule().fill(theme.text).frame(width: 3, height: side * 0.08).offset(y: -side / 2 + side * 0.04)
          // Kıble ibresi: çizgi ve ucunda Kâbe noktası.
          ZStack {
            Capsule().fill(tint).frame(width: 4, height: side * 0.3).offset(y: -side * 0.27)
            Circle().fill(tint).frame(width: side * 0.13, height: side * 0.13).offset(y: -side * 0.42)
          }
          .rotationEffect(.degrees(delta))
          VStack(spacing: 0) {
            Text("\(degrees(qibla.bearing))°")
              .font(.system(size: max(22, side * 0.2), weight: .bold).monospacedDigit())
              .foregroundStyle(aligned ? theme.gold : theme.text)
            Text(aligned ? WL.t("watch.qiblaAligned") : qibla.place)
              .font(.system(size: max(11, side * 0.085), weight: .medium))
              .foregroundStyle(aligned ? theme.gold : theme.secondary)
              .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
          }
          .frame(width: side * 0.5)
        }
        .frame(width: side, height: side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .padding(6)
    .onChange(of: heading) { _, _ in compass.feedback(bearing: qibla.bearing) }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(angleText(qibla.bearing))
  }

  /// Pusula yok ya da izin verilmedi: sabit açı ve kısa açıklama.
  private func fixed(_ qibla: WatchState.Qibla, theme: WatchTheme) -> some View {
    let note: String
    if !compass.available { note = WL.t("watch.qiblaNoCompass") }
    else if compass.denied { note = WL.t("watch.qiblaNoPermission") }
    else { note = WL.t("watch.qiblaSearching") }
    return VStack(spacing: 6) {
      Image(systemName: "location.north.fill")
        .font(.system(size: 30)).foregroundStyle(theme.accent)
        .rotationEffect(.degrees(qibla.bearing))
      Text(angleText(qibla.bearing))
        .font(.system(size: 17, weight: .bold)).foregroundStyle(theme.text)
        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
      Text(qibla.place).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondary).lineLimit(1)
      Text(note).font(.system(size: 11)).foregroundStyle(theme.tertiary).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
    }
    .padding(.horizontal, 8)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .combine)
  }
}
