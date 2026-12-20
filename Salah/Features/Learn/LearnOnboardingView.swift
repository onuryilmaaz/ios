import SwiftUI

/// İlk açılış (bir kez; hub menüsünden yeniden açılabilir): okuma düzeyi, günlük hedef, hatırlatma.
struct LearnOnboardingView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var step = 0
  @State private var level: LearnLevel? = LearnProgressStore.shared.settings.level
  @State private var goal = LearnProgressStore.shared.settings.goalMinutes
  @State private var reminderOn = NotificationStore.shared.preferences.learn.enabled
  @State private var time = LearnReminderTime.date(NotificationStore.shared.preferences.learn)
  private let steps = 3

  var body: some View {
    VStack(spacing: 0) {
      header
      ScrollView {
        VStack(alignment: .leading, spacing: 17.5) {
          switch step {
          case 0: levelStep
          case 1: goalStep
          default: reminderStep
          }
        }.padding(16).padding(.top, 7)
      }.scrollIndicators(.hidden)
      LearnButton(title: t(step == steps - 1 ? "learn.onbFinish" : "learn.continue"), disabled: step == 0 && level == nil) { next() }
        .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 7)
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
  }

  private var header: some View {
    HStack {
      Button {
        Haptics.impact(.light)
        if step > 0 { step -= 1 } else { dismiss() }
      } label: {
        Ionicon(dirIcon("chevron-back"), size: 20, color: tokens.ink).frame(width: 35, height: 35)
          .background(tokens.learn.card, in: .circle).overlay(Circle().stroke(tokens.learn.line, lineWidth: 1))
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.back"))
      HStack(spacing: 5.25) {
        ForEach(0..<steps, id: \.self) { i in
          Capsule().fill(i <= step ? tokens.learn.accent : tokens.learn.fill).frame(height: 5)
        }
      }
      .frame(maxWidth: .infinity).padding(.horizontal, 14)
      .accessibilityElement(children: .ignore).accessibilityLabel(t("learn.onbStep", ["step": step + 1, "total": steps]))
      Color.clear.frame(width: 35, height: 35)
    }.padding(.horizontal, 16).frame(height: 56)
  }

  private var levelStep: some View {
    VStack(alignment: .leading, spacing: 10.5) {
      Text(t("learn.onbLevelTitle")).font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary).padding(.bottom, 7)
      ForEach(LearnLevel.allCases, id: \.self) { option in
        let selected = level == option
        Button {
          Haptics.impact(.light)
          level = option
        } label: {
          HStack(spacing: 10.5) {
            Text(t("learn.onbLevel.\(option.rawValue)")).font(.system(size: 16, weight: .medium)).foregroundStyle(tokens.textPrimary)
              .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Ionicon(selected ? "radio-button-on" : "radio-button-off", size: 22, color: selected ? tokens.learn.accent : tokens.inkSubtle)
          }
          .padding(17.5)
          .background(tokens.learn.card, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(selected ? tokens.learn.accent : tokens.learn.line, lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }

  private var goalStep: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(t("learn.onbGoalTitle")).font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary)
      Text(t("learn.onbGoalSub")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary)
      LearnGoalPicker(minutes: $goal).padding(.top, 7)
    }
  }

  private var reminderStep: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(t("learn.onbReminderTitle")).font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary)
      Text(t("learn.onbReminderSub")).font(.system(size: 15)).foregroundStyle(tokens.textSecondary)
      VStack(spacing: 0) {
        HStack {
          Text(t("learn.reminderToggle")).font(.system(size: 16)).foregroundStyle(tokens.textPrimary)
          Spacer()
          Toggle("", isOn: $reminderOn).labelsHidden().toggleStyle(AppToggleStyle(tint: tokens.learn.accent))
        }.padding(.horizontal, 14).padding(.vertical, 10.5)
        if reminderOn { RowDivider(leading: 0); LearnReminderTimeRow(time: $time) }
      }
      .background(tokens.learn.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
      .padding(.top, 7)
    }
  }

  private func next() {
    Haptics.impact(.medium)
    if step < steps - 1 { step += 1; return }
    guard let level else { return }
    LearnProgressStore.shared.finishOnboarding(level: level, goalMinutes: goal)
    LearnReminderTime.apply(LearnReminderTime.reminder(enabled: reminderOn, time: time))
    Haptics.notify(.success)
    dismiss()
  }
}

/// Kaynaklar ve lisanslar (`learn-attributions.json`): ad, lisans, not, bağlantı (tarayıcıda açılır).
struct LearnCreditsView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("learn.credits"))
      ScrollView {
        VStack(alignment: .leading, spacing: 10.5) {
          Text(t("learn.creditsIntro")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.bottom, 3.5)
          ForEach(LearnCatalog.attributions) { item in
            Button {
              guard let url = URL(string: item.link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
              Haptics.impact(.light)
              openURL(url)
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                  Text(item.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                  Ionicon("open-outline", size: 16, color: tokens.inkSubtle)
                }
                Text(t("learn.creditsLicense", ["license": item.license])).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.learn.accent)
                if let note = item.note, !note.isEmpty {
                  Text(note).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.leading)
                }
                Text(item.link).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle).lineLimit(1)
              }
              .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
              .background(tokens.learn.card, in: .rect(cornerRadius: 21))
              .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
            }.buttonStyle(PressableStyle())
          }
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
  }
}
