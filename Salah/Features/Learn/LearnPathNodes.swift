import SwiftUI

// Yol ekranının parçaları: düğüm, bağlantı çizgisi, ünite başlık kartı, düğüm kartı (callout). Yalnız görünüm.

/// Sallanma: kilitli düğüme dokununca (0'dan tam sayıya animasyonla).
nonisolated struct LearnShake: GeometryEffect {
  var travel: CGFloat = 6
  var shakes: CGFloat = 3
  var animatableData: CGFloat

  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * 2 * shakes), y: 0))
  }
}

nonisolated private struct LearnTriangle: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    p.move(to: CGPoint(x: rect.midX, y: rect.minY))
    p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    p.closeSubpath()
    return p
  }
}

/// Düğümden sonraki düğüme S eğrisi (kaymalar fiziksel x, satır merkezinden).
nonisolated struct LearnPathLine: Shape {
  var dx0: CGFloat
  var dx1: CGFloat
  var step: CGFloat

  func path(in rect: CGRect) -> Path {
    var p = Path()
    let start = CGPoint(x: rect.midX + dx0, y: rect.midY)
    let end = CGPoint(x: rect.midX + dx1, y: rect.midY + step)
    p.move(to: start)
    p.addCurve(to: end, control1: CGPoint(x: start.x, y: start.y + step * 0.5), control2: CGPoint(x: end.x, y: end.y - step * 0.5))
    return p
  }
}

// MARK: - Düğüm

struct LearnNodeButton: View {
  static let size: CGFloat = 72

  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let icon: LearnNodeIcon
  let state: LearnNodeState
  let label: String
  let action: () -> Void
  @State private var pulse = false
  @State private var bounce = false
  @State private var ring: CGFloat
  @State private var disc: CGFloat
  @State private var shake: CGFloat = 0
  @State private var lockOpacity = 0.0
  @State private var lockDrop: CGFloat = 0
  @State private var lockTurn = 0.0

  init(icon: LearnNodeIcon, state: LearnNodeState, label: String, action: @escaping () -> Void) {
    self.icon = icon
    self.state = state
    self.label = label
    self.action = action
    _ring = State(initialValue: state == .done ? 1 : 0)
    _disc = State(initialValue: state == .done ? 1 : 0)
  }

  var body: some View {
    Button {
      if state == .locked, !reduceMotion { withAnimation(.linear(duration: 0.4)) { shake += 1 } }
      action()
    } label: { node }
      .buttonStyle(PressScaleStyle())
      .modifier(LearnShake(animatableData: shake))
      .overlay(alignment: .top) { if state == .current { bubble.offset(y: -54) } }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(label)
      .accessibilityAddTraits(.isButton)
      .onChange(of: state) { old, new in transition(from: old, to: new) }
      .task(id: state) {
        guard state == .current, !reduceMotion else { pulse = false; bounce = false; return }
        pulse = false
        bounce = false
        try? await Task.sleep(for: .milliseconds(60))
        pulse = true
        bounce = true
      }
  }

  private var look: LearnLook { LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark) }

  private var shape: AnyShape { icon == .review ? AnyShape(LearnRosette(points: 12)) : AnyShape(LearnStar()) }

  private var node: some View {
    let look = look
    return ZStack {
      if state == .current { LearnWreath(color: look.goldLight) }
      shape.fill(state == .locked ? look.lock : look.current)
      shape.stroke(state == .locked ? look.lockInk : look.gold, lineWidth: state == .current ? 4 : (state == .open ? 3 : 2))
      LearnRub(radiusRatio: 0.62).stroke(state == .done ? look.goldLight : (state == .locked ? look.lockInk : look.gold), lineWidth: 1)
        .opacity(0.55).frame(width: Self.size, height: Self.size)
      shape.trim(from: 0, to: ring).stroke(look.done, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)).frame(width: Self.size - 6, height: Self.size - 6)
      shape.fill(look.done).scaleEffect(disc).frame(width: Self.size - 2, height: Self.size - 2)
      LearnRub(radiusRatio: 0.62).stroke(look.goldLight, lineWidth: 1).opacity(0.55 * disc).frame(width: Self.size, height: Self.size)
      glyph
      Ionicon("lock-closed", size: 24, color: look.lockInk).rotationEffect(.degrees(lockTurn)).offset(y: lockDrop).opacity(lockOpacity)
    }
    .frame(width: Self.size, height: Self.size)
    .scaleEffect(state == .current && pulse ? 1.06 : 1)
    .animation(state == .current && !reduceMotion ? .easeInOut(duration: 1.0).repeatForever(autoreverses: true) : .default, value: pulse)
    .contentShape(Circle())
  }

  @ViewBuilder private var glyph: some View {
    let look = look
    let ink = tokens.isDark ? look.goldLight : look.hero
    switch state {
    case .done:
      Ionicon("checkmark", size: 32, color: look.goldLight).scaleEffect(disc)
    case .locked:
      Ionicon("lock-closed", size: 24, color: look.lockInk)
    case .current, .open:
      switch icon {
      case .letter: Text("Aa").font(.system(size: 25, weight: .bold)).foregroundStyle(ink)
      case .board: Ionicon("easel-outline", size: 29, color: ink)
      case .word: Ionicon("language-outline", size: 29, color: ink)
      case .mic: Ionicon("mic-outline", size: 29, color: ink)
      case .review: Ionicon("refresh-outline", size: 29, color: ink)
      }
    }
  }

  private var bubble: some View {
    let look = look
    return VStack(spacing: 0) {
      Text(t("learn.path.start")).font(.system(size: 13, weight: .bold)).foregroundStyle(look.heroInk).lineLimit(1)
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 6)
        .background { LearnMihrab(rise: 9).fill(look.hero) }
        .overlay { LearnMihrab(rise: 9).stroke(look.gold, lineWidth: 1.5) }
      LearnTriangle().fill(look.hero).frame(width: 12, height: 7).rotationEffect(.degrees(180)).padding(.top, -1)
    }
    .fixedSize()
    .offset(y: bounce ? -4 : 0)
    .animation(!reduceMotion && bounce ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true) : .default, value: bounce)
    .allowsHitTesting(false)
  }

  private func transition(from old: LearnNodeState, to new: LearnNodeState) {
    if new == .done, old != .done {
      if reduceMotion { ring = 1; disc = 1; return }
      withAnimation(.easeOut(duration: 0.4)) { ring = 1 }
      withAnimation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.3)) { disc = 1 }
    } else if new != .done {
      ring = 0
      disc = 0
    }
    if old == .locked, new != .locked, !reduceMotion {
      lockOpacity = 1
      lockDrop = 0
      lockTurn = 0
      withAnimation(.easeIn(duration: 0.55)) {
        lockDrop = 54
        lockTurn = 28
        lockOpacity = 0
      }
    }
  }
}

private struct PressScaleStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

// MARK: - Ünite başlığı

struct LearnPathUnitHeader: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let subtitle: String
  let done: Bool
  let featured: Bool
  /// Premium kilidi: kartuş soluk, sağda kilit.
  var locked = false

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    ZStack {
      LearnCartouche().fill(look.hero)
      LearnCartouche().stroke(look.gold, lineWidth: 2)
      LearnCartouche(inset: 5).stroke(look.goldLight.opacity(0.7), lineWidth: 0.8)
      VStack(spacing: 2) {
        Text(learnDirectional(title)).font(.system(size: 15, weight: .bold)).foregroundStyle(look.heroInk)
          .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
        if !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundStyle(look.goldLight).tabularNumbers() }
      }
      .padding(.horizontal, 42).padding(.trailing, done || locked ? 28 : 0)
      HStack {
        LearnStar().fill(look.goldLight).frame(width: 12, height: 12)
        Spacer()
        LearnStar().fill(look.goldLight).frame(width: 12, height: 12)
      }.padding(.horizontal, 14)
      if locked {
        HStack {
          Spacer()
          Ionicon("lock-closed", size: 17, color: look.goldLight).accessibilityLabel(t("learn.statusLocked"))
        }.padding(.trailing, 40)
      }
      if done {
        HStack {
          Spacer()
          ZStack {
            LearnRosette(points: 12).fill(look.goldLight)
            LearnStar().fill(look.hero).frame(width: 12, height: 12)
          }
          .frame(width: 26, height: 26)
          .transition(.scale(scale: 0.2).combined(with: .opacity))
          .accessibilityLabel(t("learn.path.unitDone"))
        }.padding(.trailing, 40)
      }
    }
    .frame(maxWidth: .infinity).frame(height: 60)
    .opacity(locked ? 0.55 : 1)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Düğüm kartı

struct LearnPathCallout: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let subtitle: String?
  let state: LearnNodeState
  var caretShift: CGFloat = 0
  let action: () -> Void

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    VStack(spacing: 0) {
      LearnTriangle().fill(look.gold).frame(width: 16, height: 8)
        .overlay { LearnTriangle().fill(look.canvas).frame(width: 12, height: 6).offset(y: 1.5) }
        .offset(x: caretShift)
      VStack(spacing: 10) {
        VStack(spacing: 3) {
          Text(learnDirectional(title)).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink).multilineTextAlignment(.center)
          if let subtitle, !subtitle.isEmpty {
            Text(learnDirectional(subtitle)).font(.system(size: 13)).foregroundStyle(look.muted).multilineTextAlignment(.center)
          }
        }
        if state == .locked {
          HStack(spacing: 6) {
            Ionicon("lock-closed", size: 14, color: look.lockInk)
            Text(t("learn.path.locked")).font(.system(size: 13, weight: .medium)).foregroundStyle(look.muted).multilineTextAlignment(.center)
          }
        } else {
          LearnButton(title: t(state == .done ? "learn.path.retry" : "learn.path.start"), action: action)
        }
      }
      .padding(14)
      .frame(width: 236)
      .background(look.canvas, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.gold, lineWidth: 1.5))
    }
  }
}
