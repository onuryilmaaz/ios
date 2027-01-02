import AudioToolbox
import SwiftUI

// MARK: - Ses efektleri

/// Başarı, ünite tamam ve hata sesleri: sistem sesleri (telif yok), sessiz moda uyar. Menüden kapatılır.
@MainActor
enum LearnSounds {
  enum Effect {
    case success, unit, error

    fileprivate var systemID: SystemSoundID {
      switch self {
      case .success: 1054
      case .unit: 1025
      case .error: 1103
      }
    }
  }

  static func play(_ effect: Effect) {
    guard LearnPathPrefs.shared.soundsOn else { return }
    AudioServicesPlaySystemSound(effect.systemID)
  }
}

// MARK: - Konfeti

/// Altın ve açık vurgu yıldızları (konfeti yerine): yalnız token renkleri, düz parçacıklar (gölge ve parlama yok). `trigger` değişince yeniden patlar.
/// Hareketi azalt açıksa görünmez.
struct LearnConfetti: View {
  var trigger: Int = 0
  var duration: Double = 2.6
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var start: Date?

  private static let count = 54

  var body: some View {
    Group {
      if let start, !reduceMotion {
        TimelineView(.animation) { context in
          let time = context.date.timeIntervalSince(start)
          Canvas { ctx, size in draw(&ctx, size: size, time: time) }
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .onChange(of: trigger) { _, _ in start = Date() }
    .onAppear { if trigger > 0 { start = Date() } }
    .task(id: start) {
      guard start != nil else { return }
      try? await Task.sleep(for: .seconds(duration + 0.1))
      if !Task.isCancelled { start = nil }
    }
  }

  private func draw(_ ctx: inout GraphicsContext, size: CGSize, time: Double) {
    guard time >= 0, time <= duration else { return }
    let colors: [Color] = [Gold.s300, Gold.s300, Gold.s400, Gold.s200, Accent.s300, Accent.s400]
    let fade = max(0, min(1, (duration - time) / 0.7))
    for i in 0..<Self.count {
      let a = Self.unit(i, 1), b = Self.unit(i, 2), c = Self.unit(i, 3), d = Self.unit(i, 4)
      let angle = (-0.5 + a) * .pi * 0.9 - .pi / 2
      let speed = 260 + b * 380
      let x0 = size.width / 2, y0 = size.height * 0.34
      let x = x0 + cos(angle) * speed * time + (c - 0.5) * 30 * time
      let y = y0 + sin(angle) * speed * time + 0.5 * 720 * time * time
      let rotation = (c * 6 + d * 8 * time) * .pi
      let w = 6 + d * 6, h = 9 + a * 6
      var piece = ctx
      piece.opacity = fade
      piece.translateBy(x: x, y: y)
      piece.rotate(by: .radians(rotation))
      piece.fill(LearnOrnaments.polygon(LearnOrnaments.starPoints(center: .zero, radius: (w + h) / 3.4)), with: .color(colors[i % colors.count]))
    }
  }

  /// Parçacık başına sabit sözde rastgele sayı (0..<1).
  private static func unit(_ i: Int, _ salt: Int) -> Double {
    let v = sin(Double(i * 12_989 + salt * 78_233)) * 43_758.5453
    return v - v.rounded(.down)
  }
}

// MARK: - Ders sonucu

/// Ders sonu ekranı: ders tamam, dersin adı, sıradaki ders. İlk denemede doğru %80'in altındaysa bir kez daha önerilir.
/// Gerçek ders ile debug kutlama aynı görünümü kullanır.
struct LearnLessonResultView: View {
  @Environment(\.tokens) private var tokens
  let result: LearnLessonResult
  var title = ""
  var nextTitle: String?
  var onRetry: (() -> Void)?
  let onContinue: () -> Void
  @State private var confetti = 0

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    return VStack(spacing: 16) {
      ScrollView {
        VStack(spacing: 14) {
          VStack(spacing: 10.5) {
            ZStack {
              LearnStar().fill(look.goldLight)
              Ionicon("checkmark", size: 40, color: look.hero)
            }
            .frame(width: 96, height: 96)
            .background { LearnLottie(name: "learn_lesson_done", onDark: true).frame(width: 190, height: 190) }
            .padding(.vertical, 16)
            .accessibilityHidden(true)
            Text(t("learn.plan.lessonDone")).font(.system(size: 22, weight: .bold)).foregroundStyle(look.heroInk)
              .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !title.isEmpty {
              Text(learnDirectional(title)).font(.system(size: 15)).foregroundStyle(look.goldLight).multilineTextAlignment(.center)
            }
            if !result.passed {
              Text(t("learn.plan.lessonAgain")).font(.system(size: 14)).foregroundStyle(look.heroInk.opacity(0.85)).multilineTextAlignment(.center)
            }
          }
          .frame(maxWidth: .infinity).padding(24)
          .background(look.hero, in: .rect(cornerRadius: 24))
          .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.gold, lineWidth: 1.5))
          if let nextTitle {
            VStack(spacing: 4) {
              Text(t("learn.plan.next")).font(.system(size: 13)).foregroundStyle(look.muted)
              Text(learnDirectional(nextTitle)).font(.system(size: 16, weight: .semibold)).foregroundStyle(look.ink).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(14)
            .background(look.card, in: .rect(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.gold.opacity(0.5), lineWidth: 1))
            .accessibilityElement(children: .combine)
          }
        }.padding(16)
      }.scrollIndicators(.hidden)
      VStack(spacing: 7) {
        if !result.passed, let onRetry {
          LearnButton(title: t("learn.tryAgain"), variant: .secondary) { Haptics.impact(.medium); onRetry() }
        }
        LearnButton(title: t("learn.continue")) { Haptics.impact(.medium); onContinue() }
      }.padding(.horizontal, 16).padding(.bottom, 16)
    }
    .overlay { LearnConfetti(trigger: confetti).ignoresSafeArea() }
    .task {
      LearnSounds.play(.success)
      confetti += 1
    }
  }
}

// MARK: - Aşama tamamlama

/// Tam ekran: aşama tamam, yeni aşamanın işareti. Plan bittiyse (`next == nil`) bitiş metni.
struct LearnStageDoneView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let done: LearnPlanStage
  let next: LearnPlanStage?
  let onGo: () -> Void
  @State private var confetti = 0
  @State private var shown = false

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    ZStack {
      look.hero.ignoresSafeArea()
      LearnConfetti(trigger: confetti).ignoresSafeArea()
      VStack(spacing: 0) {
        ScrollView {
          VStack(spacing: 14) {
            ZStack {
              LearnRosette(points: 16).fill(look.goldLight).frame(width: 150, height: 150)
              LearnStar().fill(look.hero).frame(width: 104, height: 104)
              Ionicon("checkmark", size: 44, color: look.goldLight)
            }
            .scaleEffect(shown || reduceMotion ? 1 : 0.5).opacity(shown || reduceMotion ? 1 : 0)
            .background { LearnLottie(name: "learn_unit_done", onDark: true).frame(width: 260, height: 260) }
            .padding(.top, 56).padding(.bottom, 24)
            .accessibilityHidden(true)
            Text(next == nil ? t("learn.plan.allDoneTitle") : t("learn.plan.stageDone", ["stage": t(done.titleKey)]))
              .font(.system(size: 24, weight: .heavy)).foregroundStyle(look.heroInk).accessibilityAddTraits(.isHeader)
            if let next {
              Text(t("learn.plan.newStage", ["stage": t(next.titleKey)])).font(.system(size: 16)).foregroundStyle(look.goldLight)
              LearnStageGlyph(glyph: next.glyph, size: 48, color: look.heroInk).padding(.vertical, 8)
              Text(t(next.subKey)).font(.system(size: 15)).foregroundStyle(look.heroInk.opacity(0.85))
            } else {
              Text(t("learn.plan.allDoneBody")).font(.system(size: 15)).foregroundStyle(look.heroInk.opacity(0.85))
            }
          }
          .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 32)
        }.scrollIndicators(.hidden)
        Button { Haptics.impact(.medium); onGo() } label: {
          Text(next.map { t("learn.plan.goStage", ["n": $0.number]) } ?? t("common.ok"))
            .font(.system(size: 16, weight: .heavy)).foregroundStyle(look.hero)
            .frame(maxWidth: .infinity).frame(height: 54).background(look.goldLight, in: .capsule)
        }.buttonStyle(PressableStyle()).padding(.horizontal, 40).padding(.bottom, 40)
      }
    }
    .accessibilityAddTraits(.isModal)
    .task {
      if reduceMotion { shown = true } else { withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { shown = true } }
      LearnSounds.play(.unit)
      Haptics.notify(.success)
      confetti += 1
    }
  }
}

#if DEBUG
/// Yalnız Debug: `-SalahDebugLearnCelebrate lesson` ders sonu ekranını örnek sonuçla açar.
struct LearnDebugResultView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button { Haptics.impact(.light); dismiss() } label: {
          Ionicon("close", size: 20, color: tokens.ink).frame(width: 35, height: 35)
            .background(tokens.learn.card, in: .circle).overlay(Circle().stroke(tokens.learn.line, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
        Spacer()
      }.padding(.horizontal, 16).frame(height: 56)
      LearnLessonResultView(result: LearnLessonResult(correct: 9, total: 10, duration: 142), onContinue: { dismiss() })
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
  }
}
#endif
