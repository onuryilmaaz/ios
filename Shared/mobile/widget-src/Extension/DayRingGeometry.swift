import SwiftUI

// Gün çemberi geometrisi ve çizimi: iOS Gün Çemberi widget'ı ve Apple Watch ekranı ortak kullanır.
// (uygulamadaki DayRingCard: mobile/src/components/home/dayRing.geometry.ts)

// MARK: - Geometri

let dayMinutes = 24.0 * 60

func ringMinutes(_ hhmm: String) -> Double? {
  let p = hhmm.split(separator: ":").compactMap { Double($0) }
  return p.count >= 2 ? p[0] * 60 + p[1] : nil
}

func ringMinutes(of date: Date) -> Double {
  let c = PrayerZone.calendar.dateComponents([.hour, .minute, .second], from: date)
  return Double(c.hour ?? 0) * 60 + Double(c.minute ?? 0) + Double(c.second ?? 0) / 60
}

func ringPoint(_ min: Double, _ center: CGPoint, _ r: CGFloat) -> CGPoint {
  let theta = min / dayMinutes * 2 * .pi
  return CGPoint(x: center.x - r * CGFloat(sin(theta)), y: center.y + r * CGFloat(cos(theta)))
}

/// `from` → `to` saat yönünde yay (gece yarısını aşabilir), 3 dakikalık adımlarla.
func arc(_ from: Double, _ to: Double, _ center: CGPoint, _ r: CGFloat, gap: Double = 0) -> Path {
  var span = (to - from).truncatingRemainder(dividingBy: dayMinutes)
  if span <= 0 { span += dayMinutes }
  let g = min(gap, span / 4)
  let a = from + g, b = from + span - g
  var path = Path()
  path.move(to: ringPoint(a, center, r))
  var m = a
  while m < b {
    m = min(m + 3, b)
    path.addLine(to: ringPoint(m, center, r))
  }
  return path
}

enum Segment: String, CaseIterable {
  case imsak, gunes, ogle, ikindi, aksam, night

  func color(_ dark: Bool) -> Color {
    let hex: (light: UInt32, dark: UInt32) = {
      switch self {
      case .night: return (0xc7d0ca, 0x2d3933)
      case .imsak: return (0x7fbea2, 0x4fa383)
      case .gunes: return (0xf7ebcd, 0x7c581c)
      case .ogle: return (0xefd596, 0xa07221)
      case .ikindi: return (0xe6bd62, 0xc48f2b)
      case .aksam: return (0x2e8a6a, 0x2e8a6a)
      }
    }()
    let v = dark ? hex.dark : hex.light
    return Color(
      red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255,
      blue: Double(v & 0xff) / 255)
  }
}

struct RingData {
  let segments: [(Segment, Double, Double)]
  /// Kerahat vakitleri: güneşten 45 dk sonrasına, öğleden 10 dk öncesi, akşamdan 30 dk öncesi.
  let forbidden: [(Double, Double)]
  let sunrise: Double
  let sunset: Double

  init?(imsak: String, gunes: String, ogle: String, ikindi: String, aksam: String, yatsi: String) {
    guard let i = ringMinutes(imsak), let g = ringMinutes(gunes), let o = ringMinutes(ogle),
          let k = ringMinutes(ikindi), let a = ringMinutes(aksam), let y = ringMinutes(yatsi) else { return nil }
    segments = [(.imsak, i, g), (.gunes, g, o), (.ogle, o, k), (.ikindi, k, a), (.aksam, a, y), (.night, y, i)]
    forbidden = [(g, g + 45), (o - 10, o), (a - 30, a)]
    sunrise = g
    sunset = a
  }

  func segment(at m: Double) -> Segment? {
    for (s, from, to) in segments {
      let inside = from <= to ? (m >= from && m < to) : (m >= from || m < to)
      if inside { return s }
    }
    return nil
  }
}

// MARK: - Çember

struct RingView: View {
  let ring: RingData
  let now: Date
  /// Koyu zemin renkleri ve ortadaki işaretin dolgusu.
  let dark: Bool
  let canvas: Color
  let lineWidth: CGFloat

  var body: some View {
    GeometryReader { geo in
      let size = min(geo.size.width, geo.size.height)
      let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
      let r = size / 2 - lineWidth / 2 - 4
      let nowMin = ringMinutes(of: now)
      let current = ring.segment(at: nowMin)
      let marker = ringPoint(nowMin, center, r)
      let isDay = nowMin >= ring.sunrise && nowMin < ring.sunset

      ZStack {
        ForEach(ring.segments.indices, id: \.self) { idx in
          let (seg, from, to) = ring.segments[idx]
          arc(from, to, center, r, gap: 2)
            .stroke(
              seg.color(dark),
              style: StrokeStyle(lineWidth: seg == current ? lineWidth + 4 : lineWidth, lineCap: .butt))
        }
        ForEach(ring.forbidden.indices, id: \.self) { idx in
          let (from, to) = ring.forbidden[idx]
          arc(from, to, center, r - lineWidth / 2 - 5)
            .stroke(Color(red: 0.863, green: 0.149, blue: 0.149), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        Circle()
          .fill(canvas)
          .overlay(Circle().stroke(Color(red: 0.769, green: 0.561, blue: 0.169), lineWidth: 1.5))
          .frame(width: lineWidth + 8, height: lineWidth + 8)
          .overlay(
            Image(systemName: isDay ? "sun.max.fill" : "moon.fill")
              .font(.system(size: lineWidth * 0.55, weight: .semibold))
              .foregroundColor(Color(red: 0.769, green: 0.561, blue: 0.169)))
          .position(marker)
      }
    }
  }
}

