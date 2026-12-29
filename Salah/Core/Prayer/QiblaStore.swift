import CoreLocation
import CoreMotion
import UIKit

enum QiblaAuthorization { case pending, allowed, denied }
enum QiblaFailure: String, Equatable {
  case permissionDenied, locationUnavailable, headingUnavailable
  var messageKey: String { "qibla.\(rawValue)" }
}
enum QiblaSensorEvent {
  case authorization(QiblaAuthorization)
  case location(latitude: Double, longitude: Double)
  case heading(trueHeading: Double, magneticHeading: Double, accuracy: Double)
  case attitude(QiblaAttitude, trueNorth: Bool)
  case failure(QiblaFailure)
}

@MainActor
protocol QiblaSensor: AnyObject {
  var authorization: QiblaAuthorization { get }
  var headingAvailable: Bool { get }
  var onEvent: ((QiblaSensorEvent) -> Void)? { get set }
  func requestAuthorization()
  func start()
  func stop()
}

/// Ayrı yönetici: il/ilçe tespitiyle pusula aboneliği birbirini kesmez.
@MainActor
private final class NativeQiblaSensor: NSObject, QiblaSensor, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  /// Ekrandaki tek hareket yöneticisi: pusula ve kamera aynı duruşu kullanır.
  private let motion = CMMotionManager()
  var onEvent: ((QiblaSensorEvent) -> Void)?
  var headingAvailable: Bool { CLLocationManager.headingAvailable() }
  var authorization: QiblaAuthorization { Self.authorization(manager.authorizationStatus) }

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    // Filtre yok: telefon durunca da son ölçüm gelsin.
    manager.headingFilter = kCLHeadingFilterNone
  }
  private static func authorization(_ status: CLAuthorizationStatus) -> QiblaAuthorization {
    switch status {
    case .authorizedAlways, .authorizedWhenInUse: .allowed
    case .notDetermined: .pending
    default: .denied
    }
  }
  func requestAuthorization() { manager.requestWhenInUseAuthorization() }
  func start() {
    manager.distanceFilter = kCLDistanceFilterNone
    syncOrientation()
    manager.startUpdatingLocation()
    manager.startUpdatingHeading()
    startMotion()
  }
  func stop() {
    manager.stopUpdatingLocation()
    manager.stopUpdatingHeading()
    motion.stopDeviceMotionUpdates()
  }

  /// Telefon dik tutulunca yön buradan gelir; hareket algılayıcısı yoksa yalnız CLHeading.
  private func startMotion() {
    guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
    let frames = CMMotionManager.availableAttitudeReferenceFrames()
    let trueNorth = frames.contains(.xTrueNorthZVertical)
    guard trueNorth || frames.contains(.xMagneticNorthZVertical) else { return }
    motion.deviceMotionUpdateInterval = 1 / 30
    motion.startDeviceMotionUpdates(using: trueNorth ? .xTrueNorthZVertical : .xMagneticNorthZVertical, to: .main) { [weak self] data, _ in
      guard let self, let m = data?.attitude.rotationMatrix else { return }
      self.syncOrientation()
      let topEdge: QiblaAttitude.TopEdge = switch self.manager.headingOrientation {
      case .portraitUpsideDown: .minusY
      case .landscapeLeft: .x
      case .landscapeRight: .minusX
      default: .y
      }
      let attitude = QiblaAttitude(
        x: .init(north: m.m11, west: m.m12, up: m.m13), y: .init(north: m.m21, west: m.m22, up: m.m23),
        z: .init(north: m.m31, west: m.m32, up: m.m33), topEdge: topEdge)
      self.onEvent?(.attitude(attitude, trueNorth: trueNorth))
    }
  }

  /// Duo yatayda açılınca yön, ekranın üst kenarına göre ölçülsün.
  private func syncOrientation() {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
    let orientation: CLDeviceOrientation
    // Arayüzün yatay yönleri cihaz yönünün tersidir.
    switch scene.interfaceOrientation {
    case .landscapeLeft: orientation = .landscapeRight
    case .landscapeRight: orientation = .landscapeLeft
    case .portraitUpsideDown: orientation = .portraitUpsideDown
    default: orientation = .portrait
    }
    if manager.headingOrientation != orientation { manager.headingOrientation = orientation }
  }

  nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }
  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    Task { @MainActor in self.onEvent?(.authorization(Self.authorization(status))) }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last, location.horizontalAccuracy >= 0,
      abs(location.timestamp.timeIntervalSinceNow) < 60 else { return }
    let latitude = location.coordinate.latitude, longitude = location.coordinate.longitude
    Task { @MainActor in
      // Konum durmaz: trueHeading güncel konum ister.
      if self.manager.distanceFilter != 100 { self.manager.distanceFilter = 100 }
      self.onEvent?(.location(latitude: latitude, longitude: longitude))
    }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    let trueHeading = newHeading.trueHeading, magnetic = newHeading.magneticHeading, accuracy = newHeading.headingAccuracy
    Task { @MainActor in
      self.syncOrientation()
      self.onEvent?(.heading(trueHeading: trueHeading, magneticHeading: magnetic, accuracy: accuracy))
    }
  }
  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    let code = (error as? CLError)?.code
    if code == .locationUnknown { return }
    let failure: QiblaFailure = code == .denied ? .permissionDenied : code == .headingFailure ? .headingUnavailable : .locationUnavailable
    Task { @MainActor in self.onEvent?(.failure(failure)) }
  }
}

@Observable
final class QiblaStore {
  static let shared = QiblaStore(sensor: NativeQiblaSensor())
  enum State: Equatable { case locating, ready, failure(QiblaFailure) }
  private(set) var state = State.locating
  private(set) var bearing = 0.0
  private(set) var heading = 0.0
  private(set) var quality = QiblaQuality.good
  /// Kamera görünümünde telefon yere bakıyorsa false.
  private(set) var cameraUpright = true
  @ObservationIgnored private var compass = 0.0
  @ObservationIgnored private var compassQuality = QiblaQuality.good
  @ObservationIgnored private var motion: (attitude: QiblaAttitude, trueNorth: Bool)?
  @ObservationIgnored private var upright = false
  @ObservationIgnored private var camera = false
  /// Pusulanın son hedefi; ibre yeni olay gelmese de buraya varır.
  @ObservationIgnored private var target = 0.0
  @ObservationIgnored private var settle: Task<Void, Never>?
  @ObservationIgnored private let sensor: any QiblaSensor
  @ObservationIgnored private let timeoutAfter: Duration?
  @ObservationIgnored private let emitFeedback: (QiblaMath.Feedback.Event) -> Void
  @ObservationIgnored private var active = false
  @ObservationIgnored private var started = false
  @ObservationIgnored private var hasLocation = false
  @ObservationIgnored private var hasHeading = false
  @ObservationIgnored private var feedback = QiblaMath.Feedback()
  @ObservationIgnored private var timeout: Task<Void, Never>?

  var alignment: QiblaMath.Alignment { .init(delta: QiblaMath.delta(bearing: bearing, heading: heading)) }

  /// Güvenilmez pusulayla "kıble yönündesin" denmez.
  var aligned: Bool { alignment.aligned && quality == .good }

  init(sensor: any QiblaSensor, timeoutAfter: Duration? = .seconds(20),
    feedback: @escaping (QiblaMath.Feedback.Event) -> Void = { event in
      switch event {
      case .selection: Haptics.selection()
      case .success: Haptics.notify(.success)
      }
    }) {
    self.sensor = sensor
    self.timeoutAfter = timeoutAfter
    self.emitFeedback = feedback
    sensor.onEvent = { [weak self] in self?.receive($0) }
  }

  func start() {
    guard !active else { return }
    active = true
    state = .locating
    hasLocation = false
    hasHeading = false
    quality = .good
    compassQuality = .good
    cameraUpright = true
    motion = nil
    upright = false
    feedback = .init()
    #if DEBUG
    if sensor is NativeQiblaSensor, let preview = DebugLaunch.qibla {
      switch preview {
      case "denied": state = .failure(.permissionDenied)
      case "unavailable": state = .failure(.headingUnavailable)
      case "loading": break
      default:
        bearing = QiblaMath.bearing(latitude: 41.0082, longitude: 28.9784)!
        heading = bearing - (["aligned", "calibrate", "magnetic"].contains(preview) ? 0 : preview == "left" ? -32 : 32)
        quality = preview == "calibrate" ? .uncalibrated : preview == "magnetic" ? .magneticNorth : .good
        state = .ready
      }
      return
    }
    #endif
    guard !(sensor is NativeQiblaSensor && DebugLaunch.isIsolated) else { return }
    authorize(sensor.authorization)
  }

  /// Kamera görünümünde yön, dik tutulup tutulmadığına bakılmadan arka kameradan gelir.
  func setCamera(_ on: Bool) {
    camera = on
    guard active else { return }
    retarget()
    update()
  }

  func stop() {
    motion = nil
    upright = false
    active = false
    started = false
    timeout?.cancel()
    timeout = nil
    cancelSettle()
    sensor.stop()
  }

  /// İç testler yalnız enjekte edilen sensörle çalışır; gerçek izin veya GPS açmaz.
  func receive(_ event: QiblaSensorEvent) {
    guard active, !(sensor is NativeQiblaSensor && DebugLaunch.isIsolated) else { return }
    switch event {
    case .authorization(let authorization): authorize(authorization)
    case .failure(let error): fail(error)
    case .location(let latitude, let longitude):
      guard started, let angle = QiblaMath.bearing(latitude: latitude, longitude: longitude) else { return }
      bearing = angle
      hasLocation = true
      update()
    case .heading(let trueHeading, let magneticHeading, let accuracy):
      guard started else { return }
      guard let value = QiblaMath.heading(trueHeading: trueHeading, magneticHeading: magneticHeading, accuracy: accuracy) else {
        cancelSettle()
        if hasHeading {
          hasHeading = false
          state = .locating
          feedback = .init()
          waitForReading()
        }
        return
      }
      compass = value
      compassQuality = QiblaMath.quality(previous: compassQuality, trueHeading: trueHeading, accuracy: accuracy)
      let first = !hasHeading
      hasHeading = true
      retarget(snap: first)
      update()
    case .attitude(let attitude, let trueNorth):
      guard started else { return }
      motion = (attitude, trueNorth)
      upright = QiblaMath.upright(previous: upright, topUp: attitude.top.up)
      let visible = attitude.camera.heading != nil
      if cameraUpright != visible { cameraUpright = visible }
      retarget()
      update()
    }
  }

  /// Kaynağı seçer (düz: CLHeading, dik/kamera: hareket). Yalnız hedef değişir, ibre zıplamaz.
  private func retarget(snap: Bool = false) {
    guard hasHeading else { return }
    let source = camera || upright ? motion : nil
    var next = compassQuality
    if let source, next != .uncalibrated { next = source.trueNorth ? .good : .magneticNorth }
    if quality != next { quality = next }
    if let source {
      // Kamera yere bakarken son yön korunur.
      guard let value = source.attitude.camera.heading ?? (snap ? compass : nil) else { return }
      target = value
    } else {
      target = compass
    }
    if snap {
      cancelSettle()
      heading = target
    } else {
      follow()
    }
  }

  private func authorize(_ authorization: QiblaAuthorization) {
    switch authorization {
    case .pending: sensor.requestAuthorization()
    case .denied: fail(.permissionDenied)
    case .allowed:
      guard !started else { return }
      guard sensor.headingAvailable else { fail(.headingUnavailable); return }
      started = true
      sensor.start()
      waitForReading()
    }
  }
  private func waitForReading() {
    guard timeout == nil, let timeoutAfter else { return }
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: timeoutAfter) } catch { return }
      guard let self, self.active, self.state == .locating else { return }
      self.fail(self.hasLocation ? .headingUnavailable : .locationUnavailable)
    }
  }
  /// İbreyi ~16 ms adımlarla hedefe yürütür.
  private func follow() {
    guard settle == nil else { return }
    settle = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        guard !Task.isCancelled, self?.step() == true else { return }
      }
    }
  }
  private func step() -> Bool {
    var next = QiblaMath.smooth(previous: heading, next: target)
    let rest = QiblaMath.delta(bearing: target, heading: next)
    let arrived = abs(rest) < 0.05
    if arrived {
      next += rest
      settle = nil
    }
    if next != heading { heading = next }
    update()
    return !arrived
  }
  private func cancelSettle() {
    settle?.cancel()
    settle = nil
  }
  private func update() {
    guard hasLocation && hasHeading else { return }
    state = .ready
    timeout?.cancel()
    timeout = nil
    for event in feedback.update(alignment, reliable: quality == .good) { emitFeedback(event) }
  }
  private func fail(_ error: QiblaFailure) {
    stop()
    state = .failure(error)
  }
}
