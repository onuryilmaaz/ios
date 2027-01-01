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

// MARK: - Skor halkası

/// Skor halkası: 0'dan oranına dolar (hareketi azalt açıksa anında).
struct LearnScoreRing: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let ratio: Double
  let icon: String
  var size: CGFloat = 104
  @State private var shown = 0.0

  var body: some View {
    ZStack {
      ForEach(0..<12, id: \.self) { i in
        LearnStar().fill(Gold.s300.opacity(i % 2 == 0 ? 0.9 : 0.55)).frame(width: i % 2 == 0 ? 8 : 5.5, height: i % 2 == 0 ? 8 : 5.5)
          .offset(y: -(size / 2 + 13)).rotationEffect(.degrees(Double(i) * 30))
      }
      Circle().stroke(.white.opacity(0.15), lineWidth: 8)
      Circle().trim(from: 0, to: shown).stroke(Gold.s300, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
      Ionicon(icon, size: size * 0.42, color: Gold.s300)
    }
    .frame(width: size, height: size)
    .environment(\.layoutDirection, .leftToRight)
    .onAppear {
      if reduceMotion { shown = ratio } else { withAnimation(.easeOut(duration: 1.0).delay(0.25)) { shown = ratio } }
    }
  }
}

// MARK: - Ders sonucu

/// Ders sonu ekranı: skor halkası, başarı kutlaması (konfeti, ses, haptic), süre ve skor. Gerçek ders ile debug kutlama aynı görünümü kullanır.
struct LearnLessonResultView: View {
  @Environment(\.tokens) private var tokens
  let result: LearnLessonResult
  /// Namaz dersi: suredeki okunabilen kelime oranı (ders öncesi, sonrası).
  var coverage: (before: Double, after: Double)? = nil
  var onRetry: (() -> Void)?
  let onContinue: () -> Void
  @State private var confetti = 0

  var body: some View {
    let seconds = Int(result.duration.rounded())
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    return VStack(spacing: 16) {
      ScrollView {
        VStack(spacing: 14) {
          VStack(spacing: 10.5) {
            LearnScoreRing(ratio: result.ratio, icon: result.passed ? "checkmark" : "refresh-outline")
              .background { if result.passed { LearnLottie(name: "learn_lesson_done", onDark: true).frame(width: 190, height: 190) } }
            Text(t(result.passed ? "learn.resultPassed" : "learn.resultRetry")).font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
              .multilineTextAlignment(.center)
            if !result.passed {
              Text(t("learn.resultRetryBody")).font(.system(size: 14)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
            }
          }
          .frame(maxWidth: .infinity).padding(24)
          .background(look.hero, in: .rect(cornerRadius: 24))
          .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.gold, lineWidth: 1.5))
          if let coverage { coverageRow(coverage, look) }
          HStack(spacing: 10.5) {
            stat(t("learn.resultScore"), LearnCourseCard.percentText(result.ratio))
            stat(t("learn.resultTime"), t("learn.resultTimeValue", ["min": seconds / 60, "sec": seconds % 60]))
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
    .overlay { if result.passed { LearnConfetti(trigger: confetti).ignoresSafeArea() } }
    .task {
      guard result.passed else { return }
      LearnSounds.play(.success)
      confetti += 1
    }
  }

  private func coverageRow(_ coverage: (before: Double, after: Double), _ look: LearnLook) -> some View {
    let before = LearnCourseCard.percentText(coverage.before), after = LearnCourseCard.percentText(coverage.after)
    return VStack(spacing: 5) {
      Text(t("learn.read.known")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      HStack(spacing: 10.5) {
        Text(verbatim: before).foregroundStyle(tokens.textSecondary)
        Ionicon(dirIcon("arrow-forward"), size: 18, color: look.gold)
        Text(verbatim: after).foregroundStyle(tokens.textPrimary)
      }
      .font(.system(size: 20, weight: .bold)).tabularNumbers()
    }
    .frame(maxWidth: .infinity).padding(.vertical, 14)
    .background(tokens.learn.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.gold.opacity(0.5), lineWidth: 1))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(t("learn.read.known")): \(before), \(after)")
  }

  private func stat(_ label: String, _ value: String) -> some View {
    VStack(spacing: 3.5) {
      Text(value).font(.system(size: 20, weight: .bold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
      Text(label).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
    }
    .frame(maxWidth: .infinity).padding(.vertical, 17.5)
    .background(tokens.learn.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark).gold.opacity(0.5), lineWidth: 1))
  }
}

// MARK: - Ünite tamamlama

struct LearnMedal: Equatable {
  var title: String
  var glyph: String

  /// Ünitenin karakteristik harfi (şemse madalyonun ortası).
  static func glyph(_ section: LearnSection) -> String {
    switch section {
    case .elifba: "ا ب"
    case .tajweed: "ن"
    case .words: "ك"
    case .recite: "ق"
    }
  }
}

/// Ünite tamam: hero zeminde büyük altın şemse madalyon, ortada harf, çevrede küçük yıldızlar.
struct LearnUnitMedalView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let title: String
  let glyph: String
  let onDone: () -> Void
  @State private var confetti = 0
  @State private var shown = false

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    ZStack {
      look.hero.ignoresSafeArea()
      LearnConfetti(trigger: confetti).ignoresSafeArea()
      VStack(spacing: 0) {
        Spacer()
        ZStack {
          LearnRosette(points: 16).stroke(look.goldLight, lineWidth: 2).frame(width: 240, height: 240)
          LearnRosette(points: 16).fill(look.goldLight).frame(width: 200, height: 200)
          LearnStar().fill(look.hero).overlay(LearnStar().stroke(look.goldLight, lineWidth: 3)).frame(width: 140, height: 140)
          LearnRub(radiusRatio: 0.69).stroke(look.goldLight, lineWidth: 2).frame(width: 140, height: 140)
          Text(glyph).font(.system(size: 40, weight: .bold)).foregroundStyle(look.goldLight)
            .environment(\.layoutDirection, .rightToLeft)
        }
        .scaleEffect(shown || reduceMotion ? 1 : 0.5).opacity(shown || reduceMotion ? 1 : 0)
        .background { LearnLottie(name: "learn_unit_done", onDark: true).frame(width: 320, height: 320) }
        .accessibilityHidden(true)
        Text(t("learn.path.unitDone")).font(.system(size: 24, weight: .heavy)).foregroundStyle(look.heroInk).padding(.top, 56)
        Text(learnDirectional(title)).font(.system(size: 15)).foregroundStyle(look.goldLight).multilineTextAlignment(.center).padding(.top, 8).padding(.horizontal, 32)
        Spacer()
        Button { Haptics.impact(.medium); onDone() } label: {
          Text(t("learn.continue")).font(.system(size: 16, weight: .heavy)).foregroundStyle(look.hero)
            .frame(maxWidth: .infinity).frame(height: 54).background(look.goldLight, in: .capsule)
        }.buttonStyle(PressableStyle()).padding(.horizontal, 40).padding(.bottom, 40)
      }
    }
    .accessibilityAddTraits(.isModal)
    .task {
      if reduceMotion { shown = true } else { withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { shown = true } }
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
