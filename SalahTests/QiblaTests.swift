import Foundation
import Testing
@testable import Salah

@MainActor
struct QiblaMathTests {
  /// Değerler doğrudan RN qibla.service.ts çalıştırılarak alındı.
  @Test(arguments: [
    [41.0082, 28.9784, 151.62058989805803],
    [39.9334, 32.8597, 160.16823982747133],
    [51.5074, -0.1278, 118.98722399197209],
    [40.7128, -74.006, 58.48170604619469],
    [-6.2088, 106.8456, 295.15172450019486],
    [-33.8688, 151.2093, 277.4995789550928],
  ]) func matchesRNBearing(input: [Double]) throws {
    #expect(abs(try #require(QiblaMath.bearing(latitude: input[0], longitude: input[1])) - input[2]) < 1e-10)
  }

  @Test func rejectsInvalidAndUndefinedDirections() {
    #expect(QiblaMath.bearing(latitude: .nan, longitude: 0) == nil)
    #expect(QiblaMath.bearing(latitude: 91, longitude: 0) == nil)
    #expect(QiblaMath.bearing(latitude: 0, longitude: .infinity) == nil)
    #expect(QiblaMath.bearing(latitude: 0, longitude: 181) == nil)
    #expect(QiblaMath.bearing(latitude: QiblaMath.latitude, longitude: QiblaMath.longitude) == nil)
    #expect(QiblaMath.bearing(latitude: -QiblaMath.latitude, longitude: QiblaMath.longitude - 180) == nil)
  }

  @Test func turnsAcrossNorthAndRepeatedRotations() {
    #expect(QiblaMath.delta(bearing: 1, heading: 359) == 2)
    #expect(QiblaMath.delta(bearing: 359, heading: 1) == -2)
    #expect(QiblaMath.delta(bearing: 1, heading: 1079) == 2)
    #expect(QiblaMath.delta(bearing: 359, heading: -719) == -2)
    #expect(abs(QiblaMath.smooth(previous: 359, next: 1) - 359.3) < 1e-10)
    #expect(abs(QiblaMath.smooth(previous: 1079, next: 1) - 1079.3) < 1e-10)
    #expect(abs(QiblaMath.smooth(previous: -719, next: 359) + 719.3) < 1e-10)
  }

  @Test func prefersTrueNorthAndRejectsUncalibratedReadings() {
    #expect(QiblaMath.heading(trueHeading: 42, magneticHeading: 50, accuracy: 1) == 42)
    #expect(QiblaMath.heading(trueHeading: -1, magneticHeading: 50, accuracy: 1) == 50)
    #expect(QiblaMath.heading(trueHeading: .nan, magneticHeading: 361, accuracy: 0) == 1)
    #expect(QiblaMath.heading(trueHeading: 42, magneticHeading: 50, accuracy: -1) == nil)
    #expect(QiblaMath.heading(trueHeading: -1, magneticHeading: -1, accuracy: 1) == nil)
  }

  @Test func alignmentThresholdsMatchRNAndDoNotRepeatFeedback() {
    #expect(!QiblaMath.Alignment(delta: 5).aligned)
    #expect(QiblaMath.Alignment(delta: -4.99).aligned)
    #expect(QiblaMath.Alignment(delta: 45).closeness == 0)
    #expect(QiblaMath.Alignment(delta: 0).closeness == 1)
    var feedback = QiblaMath.Feedback()
    #expect(feedback.update(.init(delta: 30)).isEmpty)
    #expect(feedback.update(.init(delta: 24)) == [.selection])
    #expect(feedback.update(.init(delta: 12)).isEmpty)
    #expect(feedback.update(.init(delta: 9)) == [.selection])
    #expect(feedback.update(.init(delta: 4)) == [.success])
    #expect(feedback.update(.init(delta: -4)).isEmpty)
    #expect(feedback.update(.init(delta: 7)).isEmpty)
    #expect(feedback.update(.init(delta: 3)) == [.success])
    #expect(feedback.update(.init(delta: 26)).isEmpty)
    #expect(feedback.update(.init(delta: 24)) == [.selection])
  }
}

@MainActor
private final class FakeQiblaSensor: QiblaSensor {
  var authorization = QiblaAuthorization.allowed
  var headingAvailable = true
  var onEvent: ((QiblaSensorEvent) -> Void)?
  var requests = 0, starts = 0, stops = 0
  func requestAuthorization() { requests += 1 }
  func start() { starts += 1 }
  func stop() { stops += 1 }
  func send(_ event: QiblaSensorEvent) { onEvent?(event) }
  func location() { send(.location(latitude: 41.0082, longitude: 28.9784)) }
  func heading(_ value: Double, accuracy: Double = 1) { send(.heading(trueHeading: value, magneticHeading: value, accuracy: accuracy)) }
}

@MainActor
struct QiblaLifecycleTests {
  @Test func waitsForPermissionThenBothReadings() {
    let sensor = FakeQiblaSensor()
    sensor.authorization = .pending
    var events: [QiblaMath.Feedback.Event] = []
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { events.append($0) })
    store.start()
    #expect(sensor.requests == 1 && sensor.starts == 0 && store.state == .locating)
    sensor.heading(151.62058989805803)
    sensor.location()
    #expect(store.state == .locating && events.isEmpty)
    sensor.send(.authorization(.allowed))
    sensor.heading(151.62058989805803)
    #expect(store.state == .locating && events.isEmpty)
    sensor.location()
    #expect(store.state == .ready && store.alignment.aligned)
    #expect(events == [.selection, .success])
    sensor.heading(151.62058989805803)
    #expect(events == [.selection, .success])
    store.stop()
  }

  @Test func deniedPermissionAndMissingCompassNeverStartSensors() {
    let sensor = FakeQiblaSensor()
    sensor.authorization = .denied
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    #expect(store.state == .failure(.permissionDenied) && sensor.starts == 0)
    sensor.authorization = .allowed
    sensor.headingAvailable = false
    store.start()
    #expect(store.state == .failure(.headingUnavailable) && sensor.starts == 0)
    sensor.headingAvailable = true
    store.start()
    #expect(sensor.starts == 1 && store.state == .locating)
    store.stop()
  }

  @Test func stopsOnceAndIgnoresLateCallbacksUntilResume() {
    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    store.start()
    #expect(sensor.starts == 1)
    store.stop()
    sensor.send(.authorization(.allowed))
    sensor.location()
    sensor.heading(151.62058989805803)
    #expect(sensor.starts == 1 && store.state == .locating)
    store.start()
    #expect(sensor.starts == 2)
    sensor.location()
    #expect(store.state == .locating)
    sensor.heading(0)
    #expect(store.state == .ready)
    sensor.send(.authorization(.denied))
    #expect(store.state == .failure(.permissionDenied))
    sensor.send(.authorization(.allowed))
    #expect(sensor.starts == 2)
  }

  @Test func invalidHeadingRemovesAlignmentUntilValidDataReturns() {
    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    sensor.location()
    sensor.heading(151.62058989805803)
    #expect(store.state == .ready && store.alignment.aligned)
    sensor.heading(151.62058989805803, accuracy: -1)
    #expect(store.state == .locating)
    sensor.heading(10)
    #expect(store.state == .ready && !store.alignment.aligned && store.heading == 10)
    store.stop()
  }

  @Test func timesOutMissingReadingsAndCanRetry() async throws {
    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: .milliseconds(1), feedback: { _ in })
    store.start()
    try await Task.sleep(for: .milliseconds(30))
    #expect(store.state == .failure(.locationUnavailable))
    store.start()
    sensor.location()
    try await Task.sleep(for: .milliseconds(30))
    #expect(store.state == .failure(.headingUnavailable))
    store.start()
    sensor.location()
    sensor.heading(0)
    try await Task.sleep(for: .milliseconds(30))
    #expect(store.state == .ready)
    store.stop()
  }

  @Test func needleReachesTargetAfterEventsStop() async throws {
    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    sensor.location()
    sensor.heading(350)
    sensor.heading(80)
    #expect(store.heading == 350)
    try await wait { abs(store.heading - 440) < 1e-9 }
    #expect(abs(store.heading - 440) < 1e-9)
    store.stop()
  }

  @Test func uncalibratedCompassIsNeverAlignedAndSucceedsOnceAfterRecovery() {
    let sensor = FakeQiblaSensor()
    var events: [QiblaMath.Feedback.Event] = []
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { events.append($0) })
    store.start()
    sensor.location()
    sensor.heading(151.62058989805803, accuracy: 45)
    #expect(store.state == .ready && store.quality == .uncalibrated)
    #expect(store.alignment.aligned && !store.aligned && !events.contains(.success))
    sensor.heading(151.62058989805803, accuracy: 28)
    #expect(store.quality == .uncalibrated && !events.contains(.success))
    sensor.heading(151.62058989805803, accuracy: 20)
    sensor.heading(151.62058989805803, accuracy: 20)
    #expect(store.aligned && events.filter { $0 == .success }.count == 1)
    store.stop()
  }

  @Test func qualityUsesHysteresisAndReportsMagneticNorth() {
    func quality(_ previous: QiblaQuality, _ accuracy: Double, trueHeading: Double = 10) -> QiblaQuality {
      QiblaMath.quality(previous: previous, trueHeading: trueHeading, accuracy: accuracy)
    }
    #expect(quality(.good, 28) == .good)
    #expect(quality(.good, 30) == .good)
    #expect(quality(.good, 31) == .uncalibrated)
    #expect(quality(.uncalibrated, 26) == .uncalibrated)
    #expect(quality(.uncalibrated, 25) == .good)
    #expect(quality(.good, 5, trueHeading: -1) == .magneticNorth)
    #expect(quality(.good, 45, trueHeading: -1) == .uncalibrated)

    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    sensor.location()
    sensor.send(.heading(trueHeading: -1, magneticHeading: 151.62058989805803, accuracy: 1))
    #expect(store.quality == .magneticNorth && !store.aligned)
    store.stop()
    store.start()
    #expect(store.quality == .good)
    store.stop()
  }

  @Test(arguments: [0.0, 90, 180, 270]) func attitudeGivesSameDirectionFlatAndUpright(direction: Double) throws {
    for pitch in [0.0, 45, 60, 90] {
      let pose = attitude(direction, pitch: pitch)
      let upright = QiblaMath.upright(previous: false, topUp: pose.top.up)
      #expect(upright == (pitch >= 60))
      let value = try #require(pose.heading(upright: upright))
      #expect(abs(QiblaMath.delta(bearing: direction, heading: value)) < 1e-9)
    }
  }

  @Test func uprightUsesHysteresis() {
    #expect(!QiblaMath.upright(previous: false, topUp: 0.7))
    #expect(!QiblaMath.upright(previous: false, topUp: 0.75))
    #expect(QiblaMath.upright(previous: false, topUp: 0.76))
    #expect(QiblaMath.upright(previous: true, topUp: 0.7))
    #expect(QiblaMath.upright(previous: true, topUp: 0.65))
    #expect(!QiblaMath.upright(previous: true, topUp: 0.64))
  }

  @Test func switchesToCameraAxisWithoutJumpingAndBack() async throws {
    let sensor = FakeQiblaSensor()
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { _ in })
    store.start()
    sensor.location()
    sensor.heading(10)
    sensor.send(.attitude(attitude(90, pitch: 90), trueNorth: true))
    #expect(store.heading == 10 && store.quality == .good)
    try await wait { abs(store.heading - 90) < 1e-9 }
    #expect(abs(store.heading - 90) < 1e-9)
    sensor.send(.attitude(attitude(10, pitch: 0), trueNorth: true))
    try await wait { abs(store.heading - 10) < 1e-9 }
    #expect(abs(store.heading - 10) < 1e-9)
    store.stop()
  }

  @Test func badQualityBlocksAlignmentWhileUpright() async throws {
    let sensor = FakeQiblaSensor()
    var events: [QiblaMath.Feedback.Event] = []
    let store = QiblaStore(sensor: sensor, timeoutAfter: nil, feedback: { events.append($0) })
    let bearing = 151.62058989805803
    store.start()
    sensor.location()
    sensor.heading(bearing, accuracy: 45)
    sensor.send(.attitude(attitude(bearing, pitch: 90), trueNorth: true))
    #expect(store.quality == .uncalibrated && !store.aligned && !events.contains(.success))
    store.stop()
    store.start()
    sensor.location()
    sensor.heading(0)
    sensor.send(.attitude(attitude(bearing, pitch: 90), trueNorth: false))
    try await wait { store.alignment.aligned }
    #expect(store.quality == .magneticNorth && !store.aligned && !events.contains(.success))
    // Kamera görünümünde telefon düze yakın olsa da aynı kural.
    store.setCamera(true)
    sensor.send(.attitude(attitude(bearing, pitch: 45), trueNorth: false))
    #expect(store.quality == .magneticNorth && !store.aligned && store.cameraUpright)
    sensor.send(.attitude(attitude(bearing, pitch: 0), trueNorth: false))
    #expect(!store.cameraUpright)
    store.setCamera(false)
    store.stop()
  }

  /// Kuzeyden `direction` dereceye bakan, üst kenarı `pitch` derece kaldırılmış telefon.
  private func attitude(_ direction: Double, pitch: Double) -> QiblaAttitude {
    let d = direction * .pi / 180, p = pitch * .pi / 180
    return QiblaAttitude(
      x: .init(north: -sin(d), west: -cos(d), up: 0),
      y: .init(north: cos(p) * cos(d), west: -cos(p) * sin(d), up: sin(p)),
      z: .init(north: -sin(p) * cos(d), west: sin(p) * sin(d), up: cos(p)),
      topEdge: .y)
  }

  private func wait(_ done: () -> Bool) async throws {
    for _ in 0..<500 where !done() { try await Task.sleep(for: .milliseconds(10)) }
  }
}
