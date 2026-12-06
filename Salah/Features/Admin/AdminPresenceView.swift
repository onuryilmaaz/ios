import MapKit
import SwiftUI

// Yönetici: kullanıcıların bölgelere göre dağılımı. Küre: MapKit gerçekçi uydu görünümü, uzak kamera.

struct AdminPresenceView: View {
  struct Point: Decodable, Identifiable, Equatable {
    let lat: Double
    let lon: Double
    let country: String
    let city: String
    let count: Int
    var id: String { "\(lat),\(lon),\(city),\(country)" }
  }
  struct CountryRow: Decodable, Identifiable {
    let country: String
    let count: Int
    var id: String { country }
  }
  struct Payload: Decodable {
    let total: Int
    let points: [Point]
    let countries: [CountryRow]
  }
  private struct Response: Decodable { let data: Payload }

  @Environment(\.tokens) private var tokens
  @State private var payload: Payload?
  @State private var days = 30
  @State private var loading = true
  @State private var failed = false
  @State private var selected: Point?
  @State private var position: MapCameraPosition = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 25, longitude: 30), distance: 45_000_000))
  @State private var centerLon = 30.0
  @State private var spinning = true
  private let spin = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

  var body: some View {
    AdminScreen(title: t("presence.title")) {
      if loading && payload == nil {
        Spacer()
        ProgressView().tint(tokens.accent)
        Spacer()
      } else if failed && payload == nil {
        Spacer()
        EmptyState(icon: "cloud-offline-outline", title: t("presence.error"), message: nil) {
          AppButton(title: t("presence.retry")) { Task { await load() } }.frame(width: 180)
        }
        Spacer()
      } else if let payload {
        ScrollView {
          VStack(spacing: 14) {
            header(payload)
            if payload.points.isEmpty {
              Card { Text(t("presence.empty", ["days": days])).font(.system(size: 15)).foregroundStyle(tokens.textSecondary) }
            } else {
              globe(payload)
            }
            if !payload.countries.isEmpty { countries(payload) }
          }
          .padding(14)
          .padding(.bottom, 84)
        }
        .scrollIndicators(.hidden)
        .refreshable { await load() }
      }
    }
    .task { await load() }
  }

  private func header(_ payload: Payload) -> some View {
    VStack(spacing: 10.5) {
      Text(t("presence.total", ["count": payload.total]))
        .font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: 7) {
        ForEach([7, 30, 90], id: \.self) { d in
          Button {
            Haptics.impact(.light)
            days = d
            Task { await load() }
          } label: {
            Text(t("presence.range", ["count": d]))
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(days == d ? Color.white : tokens.textPrimary)
              .frame(maxWidth: .infinity, minHeight: 36)
              .background(days == d ? tokens.accent : tokens.surface, in: .capsule)
              .overlay(Capsule().stroke(tokens.line, lineWidth: days == d ? 0 : 1))
          }
          .buttonStyle(PressableStyle())
        }
      }
    }
  }

  private func globe(_ payload: Payload) -> some View {
    let maxCount = max(1, payload.points.map(\.count).max() ?? 1)
    return VStack(spacing: 0) {
      Map(position: $position, interactionModes: [.rotate, .zoom, .pan]) {
        ForEach(payload.points) { point in
          Annotation("", coordinate: CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon), anchor: .center) {
            let size = 10 + min(34, CGFloat(point.count).squareRoot() * 4)
            let hot = maxCount >= 5 && Double(point.count) >= Double(maxCount) * 0.6
            Button {
              Haptics.impact(.light)
              spinning = false
              selected = point
            } label: {
              Circle()
                .fill((hot ? Gold.s300 : tokens.accent).opacity(0.85))
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Color.white.opacity(selected == point ? 1 : 0.5), lineWidth: selected == point ? 2 : 1))
            }
            .buttonStyle(.plain)
          }
        }
      }
      .mapStyle(.imagery(elevation: .realistic))
      .onMapCameraChange(frequency: .continuous) { context in centerLon = context.camera.centerCoordinate.longitude }
      .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in spinning = false })
      .frame(height: 380)
      .onReceive(spin) { _ in
        guard spinning else { return }
        var lon = centerLon + 0.25
        if lon > 180 { lon -= 360 }
        position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 25, longitude: lon), distance: 45_000_000))
      }
      Text(selected.map(label) ?? t("presence.hint"))
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 14)
        .background(tokens.surface)
    }
    .clipShape(.rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }

  private func countries(_ payload: Payload) -> some View {
    Card {
      Text(t("presence.countries")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).padding(.bottom, 7)
      ForEach(payload.countries.sorted { $0.count > $1.count }) { row in
        HStack {
          Text(countryName(row.country)).font(.system(size: 15)).foregroundStyle(tokens.textPrimary)
          Spacer()
          Text("\(row.count)").font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textSecondary).tabularNumbers()
        }
        .padding(.vertical, 7)
      }
    }
  }

  private func countryName(_ value: String) -> String {
    guard value.count == 2, value.allSatisfy({ $0.isLetter && $0.isASCII }) else { return value }
    return Localizer.shared.locale.localizedString(forRegionCode: value.uppercased()) ?? value
  }

  private func label(_ point: Point) -> String {
    let place = point.city.isEmpty ? countryName(point.country) : "\(point.city), \(countryName(point.country))"
    return t("presence.point", ["place": place, "count": point.count])
  }

  private func load() async {
    loading = true
    defer { loading = false }
    do {
      let data = try await AdminAPI.send("GET", "/admin/presence?days=\(days)")
      payload = try JSONDecoder().decode(Response.self, from: data).data
      failed = false
      selected = nil
    } catch {
      failed = true
    }
  }
}
