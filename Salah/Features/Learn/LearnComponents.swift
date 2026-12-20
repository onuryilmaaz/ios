import SwiftUI

/// `learn` kapalıysa ekran yerine ModuleClosed; bölüm verilmişse o bölümün modülü de açık olmalı.
struct LearnGate<Content: View>: View {
  let section: LearnSection?
  @ViewBuilder var content: Content

  init(_ section: LearnSection? = nil, @ViewBuilder content: () -> Content) {
    self.section = section
    self.content = content()
  }

  var body: some View {
    let store = AppControlStore.shared
    if store.isOn("learn"), section.map({ store.isOn($0.module) }) ?? true {
      content
    } else {
      ModuleClosedView()
    }
  }
}

/// Kur'an yazı tipiyle Arapça metin (sağdan sola, hizası seçilebilir).
struct LearnArabic: View {
  var text: String
  var size: Double = 26
  var color: Color
  var center = true

  var body: some View {
    Text(QuranFont.text(text)).font(.custom(QuranFont.name, size: size)).foregroundColor(color)
      .lineSpacing(size * 0.5)
      .multilineTextAlignment(center ? .center : .leading)
      .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
      .environment(\.layoutDirection, .rightToLeft)
  }
}

/// Ders ve tekrar ekranları: önde ve etkileşimdeyken aktif süre sayılır (60 sn etkileşimsiz kalınca durur).
private struct LearnActiveModifier: ViewModifier {
  @Environment(\.scenePhase) private var phase
  @State private var clock = LearnActiveClock()

  func body(content: Content) -> some View {
    content
      .onAppear { clock.start() }
      .onDisappear { clock.stop() }
      .onChange(of: phase) { _, next in
        if next == .active { clock.start() } else { clock.stop() }
      }
      .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in clock.touch() })
  }
}

extension View {
  func learnActiveTime() -> some View { modifier(LearnActiveModifier()) }
}

/// Dinle düğmesi (ses yoksa gösterilmez).
struct LearnListenButton: View {
  @Environment(\.tokens) private var tokens
  let audio: LearnAudio
  @Bindable private var player = LearnAudioPlayer.shared

  var body: some View {
    let active = player.playing == audio
    let needsPack = audio.needsPack
    Button {
      Haptics.impact(.light)
      if needsPack { Toast.info(t("learn.diyanet.needPack")); return }
      if active { player.stop() } else { player.play(audio) }
      if player.failed { Toast.error(t("learn.audioFailed")) }
    } label: {
      HStack(spacing: 7) {
        Ionicon(active ? "stop-circle-outline" : "volume-high-outline", size: 18, color: tokens.learn.accent)
        Text(needsPack ? t("learn.diyanet.needPack") : t("learn.listen")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent)
      }
      .padding(.horizontal, 17.5).frame(height: 42)
      .background(tokens.learn.accentSoft, in: .capsule)
      .opacity(needsPack ? 0.7 : 1)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("learn.listen"))
  }
}

struct LearnChoiceRow: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let chosen: Bool
  let action: () -> Void

  var body: some View {
    let look = tokens.learn
    Button {
      Haptics.impact(.light)
      action()
    } label: {
      HStack {
        Text(title).font(.body.weight(chosen ? .bold : .medium))
          .foregroundStyle(chosen ? look.heroInk : look.ink).multilineTextAlignment(.leading)
        Spacer()
        Ionicon(chosen ? "checkmark-circle" : "radio-button-off", size: 22,
                color: chosen ? look.goldLight : look.lockInk)
      }.padding(.horizontal, 18).padding(.vertical, 15)
        .background(chosen ? look.hero : look.card, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(chosen ? look.gold : look.lock, lineWidth: 1))
    }.buttonStyle(PressableStyle()).accessibilityAddTraits(chosen ? .isSelected : [])
  }
}

/// Günlük hedef seçimi: 5 / 10 / 15 dakika.
struct LearnGoalPicker: View {
  @Environment(\.tokens) private var tokens
  @Binding var minutes: Int

  var body: some View {
    HStack(spacing: 10.5) {
      ForEach(LearnSettings.goalChoices, id: \.self) { value in
        let selected = minutes == value
        Button {
          Haptics.impact(.light)
          minutes = value
        } label: {
          VStack(spacing: 2) {
            Text("\(value)").font(.system(size: 28, weight: .bold)).tabularNumbers()
            Text(t("learn.minutesShort")).font(.system(size: 13)).foregroundStyle(selected ? tokens.learn.goldLight : tokens.learn.ink)
          }
          .foregroundStyle(selected ? tokens.learn.heroInk : tokens.learn.ink)
          .frame(maxWidth: .infinity, minHeight: 84)
          .background(selected ? tokens.learn.hero : tokens.learn.card, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(selected ? tokens.learn.gold : tokens.learn.lock, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(value) \(t("learn.minutesShort"))")
      }
    }
  }
}

/// Hatırlatma saati satırı (bildirim ayarları, hedef sayfası ve onboarding ortak kullanır).
struct LearnReminderTimeRow: View {
  @Environment(\.tokens) private var tokens
  @Binding var time: Date

  var body: some View {
    HStack {
      Text(t("learn.reminderTime")).font(.system(size: 16)).foregroundStyle(tokens.textPrimary)
      Spacer()
      AppTimePicker(selection: $time)
    }
    .padding(.horizontal, 14).padding(.vertical, 8.5)
  }
}

enum LearnReminderTime {
  static func date(_ r: LearnReminder) -> Date {
    Calendar.current.date(bySettingHour: r.hour, minute: r.minute, second: 0, of: Date()) ?? Date()
  }

  static func reminder(enabled: Bool, time: Date) -> LearnReminder {
    let c = Calendar.current.dateComponents([.hour, .minute], from: time)
    return LearnReminder(enabled: enabled, hour: c.hour ?? 20, minute: c.minute ?? 0)
  }

  /// Ayarı kaydeder; açılıyorsa ve bildirimler kapalıysa izin akışını işletir (diğer hatırlatmalarla aynı).
  static func apply(_ reminder: LearnReminder) {
    NotificationStore.shared.update { $0.learn = reminder }
    guard reminder.enabled, !NotificationStore.shared.preferences.enabled else { return }
    Task {
      if await !NotificationStore.shared.setEnabled(true) {
        AppAlert.warning(t("settings.location.permission"), t("settings.notifications.permissionMessage"))
      }
    }
  }
}

/// Arayüz dilindeki metin Arapça harfle başlayınca (ör. "خ ص ض ... harfleri") iOS paragraf yönünü ilk harften seçer ve
/// Türkçe cümle sağdan sola dizilir. Başa görünmez yön işareti koyarak paragrafı arayüz dilinin yönüne sabitler.
func learnDirectional(_ text: String) -> String {
  (Localizer.shared.language.isRTL ? "\u{200F}" : "\u{200E}") + text
}

/// Öğren ekranlarının düğmesi: Tezhip'te `AppButton`, Çini'de lacivert/turkuaz görünüm renkleriyle.
struct LearnButton: View {
  typealias Variant = AppButton.Variant
  @Environment(\.tokens) private var tokens
  let title: String
  var variant: Variant = .primary
  var loading = false
  var disabled = false
  var prominent = false
  let action: () -> Void

  var body: some View {
    let look = tokens.learn
    if look.style == .tezhip || (variant != .primary && variant != .secondary) {
      AppButton(title: title, variant: variant, loading: loading, disabled: disabled, prominent: prominent, action: action)
    } else {
      let primary = variant == .primary
      Button(action: action) {
        Group {
          if loading { AppSpinner(color: look.onAccent) } else {
            Text(title).font(.system(size: prominent ? 17 : 15, weight: .semibold)).foregroundStyle(primary ? look.onAccent : look.ink).lineLimit(1)
          }
        }
        .padding(.horizontal, 21).frame(maxWidth: .infinity, minHeight: prominent ? 52 : 42)
        .background(primary ? look.done : look.fill, in: .capsule)
        .opacity(loading || disabled ? 0.5 : 1)
      }
      .buttonStyle(PressableStyle(pressedOpacity: 0.8)).disabled(loading || disabled)
    }
  }
}
