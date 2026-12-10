import SwiftUI
import WatchKit

/// Tesbihat: Sübhânallâh 33, Elhamdülillâh 33, Allâhu ekber 33 ve kapanış. Ekranın büyük dairesine dokundukça sayar;
/// adım dolunca ve tesbihat bitince titreşir. Telefonla aynı ilerleme ve bugünkü toplam.
struct TasbihView: View {
  let model: WatchModel
  @State private var confirmReset = false
  @Environment(\.isLuminanceReduced) private var ambient

  var body: some View {
    let tasbih = model.tasbih
    let theme = model.theme
    let p = tasbih.progress
    let c = tasbih.current
    VStack(spacing: 4) {
      stepBar(p, theme: theme)
      if p.done {
        done(theme: theme)
      } else {
        Button {
          let event = tasbih.tap()
          switch event {
          case .counted: WKInterfaceDevice.current().play(.click)
          case .stepDone: WKInterfaceDevice.current().play(.directionUp)
          case .finished: WKInterfaceDevice.current().play(.success)
          }
        } label: {
          GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
              // Çizgi çerçevenin içinde kalsın: yoksa yarısı dışarı taşıp üstteki adım çubuğuna biner.
              Circle().inset(by: side * 0.04).stroke(theme.surface, lineWidth: side * 0.08)
              Circle().inset(by: side * 0.04).trim(from: 0, to: c.target > 0 ? Double(c.count) / Double(c.target) : 0)
                .stroke(theme.accent, style: StrokeStyle(lineWidth: side * 0.08, lineCap: .round))
                .rotationEffect(.degrees(-90))
              VStack(spacing: 0) {
                Text(WL.t("dhikrW.\(c.id)"))
                  .font(.system(size: max(11, side * 0.1), weight: .semibold))
                  .foregroundStyle(theme.secondary)
                  .lineLimit(1).minimumScaleFactor(0.6)
                Text("\(c.count)")
                  .font(.system(size: max(30, side * 0.34), weight: .bold).monospacedDigit())
                  .foregroundStyle(theme.text)
                  .contentTransition(.numericText())
                Text("/ \(c.target)")
                  .font(.system(size: max(11, side * 0.1), weight: .medium).monospacedDigit())
                  .foregroundStyle(theme.tertiary)
              }
              .padding(side * 0.12)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(WL.t("dhikrW.tapA11y", WL.t("dhikrW.\(c.id)"), String(c.count)))
      }
      controls(tasbih, theme: theme, p: p)
    }
    .environment(\.layoutDirection, .leftToRight)
    .padding(.horizontal, 4)
    .watchOrgWatermark(model, ambient: ambient)
    .confirmationDialog(WL.t("watch.resetConfirm"), isPresented: $confirmReset) {
      Button(WL.t("watch.reset"), role: .destructive) {
        WKInterfaceDevice.current().play(.retry)
        tasbih.reset()
      }
    }
  }

  /// Adım göstergesi: her adımın doluluğu.
  private func stepBar(_ p: TasbihProgress, theme: WatchTheme) -> some View {
    HStack(spacing: 4) {
      ForEach(Array(DhikrShared.steps.enumerated()), id: \.offset) { i, step in
        let fill = p.done || i < p.step ? 1 : i == p.step ? Double(p.count) / Double(step.target) : 0
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(theme.surface)
            Capsule().fill(i == p.step && !p.done ? theme.gold : theme.accent).frame(width: g.size.width * fill)
          }
        }
        .frame(height: 4)
      }
    }
    .frame(height: 4)
    .padding(.top, 2)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(min(p.step + 1, DhikrShared.steps.count)) / \(DhikrShared.steps.count)")
  }

  private func done(theme: WatchTheme) -> some View {
    VStack(spacing: 6) {
      Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(theme.gold)
      Text(WL.t("dhikrW.done")).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text).multilineTextAlignment(.center)
      Button {
        WKInterfaceDevice.current().play(.click)
        model.tasbih.reset()
      } label: {
        Text(WL.t("dhikrW.again")).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.text)
          .padding(.horizontal, 14).padding(.vertical, 7).background(theme.accentStrong, in: Capsule())
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func controls(_ tasbih: WatchTasbihModel, theme: WatchTheme, p: TasbihProgress) -> some View {
    HStack(spacing: 6) {
      roundButton("arrow.uturn.backward", label: WL.t("dhikrW.undo"), enabled: !p.done && p.count > 0, theme: theme) {
        WKInterfaceDevice.current().play(.click)
        tasbih.undo()
      }
      Text(WL.t("dhikrW.today", String(tasbih.today())))
        .font(.system(size: 12, weight: .medium).monospacedDigit())
        .foregroundStyle(theme.secondary)
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
      roundButton("arrow.counterclockwise", label: WL.t("watch.reset"), enabled: p.count > 0 || p.step > 0 || p.done, theme: theme) {
        confirmReset = true
      }
    }
    .frame(height: 34)
  }

  private func roundButton(_ icon: String, label: String, enabled: Bool, theme: WatchTheme, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.text)
        .frame(width: 34, height: 34).background(theme.surface, in: Circle())
    }
    .buttonStyle(.plain)
    .disabled(!enabled).opacity(enabled ? 1 : 0.35)
    .accessibilityLabel(label)
  }
}
