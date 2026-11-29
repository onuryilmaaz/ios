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
        Ionicon(active ? "stop-circle-outline" : "volume-high-outline", size: 18, color: tokens.accent)
        Text(needsPack ? t("learn.diyanet.needPack") : t("learn.listen")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.accent)
      }
      .padding(.horizontal, 17.5).frame(height: 42)
      .background(tokens.accentSoft, in: .capsule)
      .opacity(needsPack ? 0.7 : 1)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("learn.listen"))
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
            Text(t("learn.minutesShort")).font(.system(size: 13))
          }
          .foregroundStyle(selected ? tokens.onAccent : tokens.textPrimary)
          .frame(maxWidth: .infinity, minHeight: 84)
          .background(selected ? tokens.accent : tokens.surface, in: .rect(cornerRadius: 21))
          .overlay(RoundedRectangle(cornerRadius: 21).stroke(selected ? Color.clear : tokens.line, lineWidth: 1))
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
      DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden().tint(tokens.accent)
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
