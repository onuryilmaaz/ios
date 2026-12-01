import SwiftUI

extension DebugLaunch {
  /// -SalahDebugLearnMenu 1: Öğren `...` alt sayfası açılışta kendiliğinden açılır (yalnız Debug).
  static var learnMenu: Bool {
    #if DEBUG
    return UserDefaults.standard.bool(forKey: "SalahDebugLearnMenu")
    #else
    return false
    #endif
  }
}

/// Öğren ana ekranı ve kurs yolunun `...` düğmesi: özel alt sayfayı (`LearnMenuSheet`) açar.
struct LearnMoreMenu: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var lookStore = LearnLookStore.shared
  /// Kurs yolundan açıldıysa kurs; başlıkta kurs adı görünür.
  var section: LearnSection?
  @State private var open = false

  private var look: LearnLook { LearnLook(style: lookStore.style, isDark: tokens.isDark) }

  var body: some View {
    Button {
      Haptics.impact(.light)
      open = true
    } label: {
      Ionicon("ellipsis-horizontal", size: 18, color: look.ink).frame(width: 35, height: 35)
        .background(look.chip, in: .circle).overlay(Circle().stroke(look.gold.opacity(0.5), lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("learn.title"))
    .sheet(isPresented: $open) {
      LearnMenuSheet(section: section).environment(\.tokens, tokens)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    .task { if DebugLaunch.learnMenu { open = true } }
  }
}

/// `...` alt sayfası (iOS ve Android'de aynı içerik ve sıra): Çalışma, Görünüm ve ses, Hakkında, İlerlemeyi sıfırla.
struct LearnMenuSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @Bindable private var nav = LearnNavigation.shared
  @Bindable private var prefs = LearnPathPrefs.shared
  @Bindable private var audio = LearnAudioPrefs.shared
  @Bindable private var lookStore = LearnLookStore.shared
  @Bindable private var packs = DiyanetPackStore.shared
  var section: LearnSection?
  @State private var settingsOpen = false

  private var look: LearnLook { LearnLook(style: lookStore.style, isDark: tokens.isDark) }

  var body: some View {
    let look = look
    ScrollView {
      VStack(spacing: 18) {
        header(look)
        group(t("learn.menu.groupStudy"), look) {
          row("flag-outline", t("learn.menuGoal"), look, value: "\(LearnProgressStore.shared.settings.goalMinutes) \(t("learn.minutesShort"))") { settingsOpen = true }
          divider(look)
          row("notifications-outline", t("learn.menuReminder"), look, value: reminderValue) { settingsOpen = true }
          divider(look)
          row("refresh-outline", t("learn.menuRedo"), look, chevron: true) { leave { nav.path.append(.onboarding) } }
        }
        group(t("learn.menu.groupLook"), look) {
          row("color-palette-outline", t("learn.look.title"), look)
          looks(look)
          divider(look)
          toggleRow("volume-high-outline", t("learn.path.sounds"), look, isOn: $prefs.soundsOn)
          divider(look)
          toggleRow("wifi", t("learn.audio.autoWifi"), look, isOn: $audio.autoWifi)
          if packs.anyReady, let size = LearnAudioPack.readySizeLabel {
            divider(look)
            row("trash-outline", t("learn.audio.delete", ["size": size]), look, red: true) { leave(confirmDeletePacks) }
          }
          if ReciteModelStore.shared.isReady, AppControlStore.shared.reciteOn {
            divider(look)
            row("trash-outline", t("learn.recite.deleteModel"), look, red: true) { leave(confirmDeleteModel) }
          }
        }
        group(t("learn.menu.groupAbout"), look) {
          row("document-text-outline", t("learn.credits"), look, chevron: true) { leave { nav.path.append(.credits) } }
        }
        card(look) { row("trash-outline", t("learn.menuReset"), look, red: true) { leave(confirmReset) } }
        if let status = LearnSync.shared.statusText {
          Text(status).font(.system(size: 12)).foregroundStyle(look.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
      }
      .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 24)
    }
    .scrollIndicators(.hidden)
    .background(look.canvas.ignoresSafeArea())
    .environment(\.layoutDirection, Localizer.shared.layoutDirection)
    .sheet(isPresented: $settingsOpen) {
      LearnSettingsSheet().environment(\.tokens, tokens).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
  }

  private var reminderValue: String {
    let r = NotificationStore.shared.preferences.learn
    return r.enabled ? String(format: "%02d:%02d", r.hour, r.minute) : t("prayerLock.off")
  }

  // MARK: Parçalar

  private func header(_ look: LearnLook) -> some View {
    HStack {
      Text(learnDirectional(section.map { t($0.titleKey) } ?? t("learn.title"))).font(.system(size: 15, weight: .bold)).foregroundStyle(look.heroInk)
        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 34).frame(height: 38)
        .background { LearnCartouche().fill(look.hero) }
        .overlay { LearnCartouche().stroke(look.gold, lineWidth: 1.5) }
        .accessibilityAddTraits(.isHeader)
      Spacer()
      Button { Haptics.impact(.light); dismiss() } label: {
        Ionicon("close", size: 18, color: look.ink).frame(width: 35, height: 35)
          .background(look.chip, in: .circle).overlay(Circle().stroke(look.gold.opacity(0.5), lineWidth: 1))
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
    }
  }

  private func group<Content: View>(_ title: String, _ look: LearnLook, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.gold).padding(.horizontal, 6)
      card(look, content: content)
    }
  }

  private func card<Content: View>(_ look: LearnLook, @ViewBuilder content: () -> Content) -> some View {
    VStack(spacing: 0, content: content)
      .background(look.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.line, lineWidth: 1))
  }

  private func divider(_ look: LearnLook) -> some View {
    Rectangle().fill(look.gold.opacity(0.25)).frame(height: 1).padding(.leading, 58)
  }

  private func icon(_ name: String, _ look: LearnLook, red: Bool) -> some View {
    let color = red ? tokens.danger : look.accent
    return Ionicon(name, size: 16, color: color).frame(width: 32, height: 32).background(color.opacity(0.12), in: .circle)
  }

  /// 52 pt satır: simge kabı, metin, sağda değer ya da ok. `action == nil` ise dokunulmaz (alt içerik başlığı).
  private func row(
    _ name: String, _ title: String, _ look: LearnLook, value: String? = nil, chevron: Bool = false, red: Bool = false, action: (() -> Void)? = nil
  ) -> some View {
    let content = HStack(spacing: 12) {
      icon(name, look, red: red)
      Text(title).font(.system(size: 16)).foregroundStyle(red ? tokens.danger : look.ink).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
      if let value { Text(value).font(.system(size: 15)).foregroundStyle(look.muted).tabularNumbers() }
      if value != nil || chevron { Ionicon(dirIcon("chevron-forward"), size: 15, color: look.lockInk) }
    }
    .padding(.horizontal, 12).frame(height: 52).contentShape(Rectangle())
    return Group {
      if let action {
        Button { Haptics.impact(.light); action() } label: { content }.buttonStyle(PressableStyle())
      } else {
        content
      }
    }
  }

  private func toggleRow(_ name: String, _ title: String, _ look: LearnLook, isOn: Binding<Bool>) -> some View {
    HStack(spacing: 12) {
      icon(name, look, red: false)
      Text(title).font(.system(size: 16)).foregroundStyle(look.ink).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
      Toggle("", isOn: isOn).labelsHidden().tint(look.accent)
    }
    .padding(.horizontal, 12).frame(height: 52)
    .onChange(of: isOn.wrappedValue) { _, _ in Haptics.impact(.medium) }
    .accessibilityElement(children: .combine)
  }

  /// Görünüm: iki örnek kart yan yana (renk örneği + ad); seçili olan gold çerçeveli ve onay işaretli, dokununca anında değişir.
  private func looks(_ look: LearnLook) -> some View {
    HStack(spacing: 10) {
      sample(.tezhip, t("learn.look.tezhip"), look)
      sample(.cini, t("learn.look.cini"), look)
    }.padding(.horizontal, 12).padding(.bottom, 12)
  }

  private func sample(_ style: LearnLookStyle, _ name: String, _ current: LearnLook) -> some View {
    let preview = LearnLook(style: style, isDark: tokens.isDark)
    let on = lookStore.style == style
    return Button {
      guard !on else { return }
      Haptics.impact(.light)
      lookStore.style = style
    } label: {
      HStack(spacing: 8) {
        HStack(spacing: -6) {
          Circle().fill(preview.hero).overlay(Circle().stroke(current.gold.opacity(0.6), lineWidth: 1)).frame(width: 22, height: 22)
          Circle().fill(preview.accent).frame(width: 22, height: 22)
          Circle().fill(preview.gold).frame(width: 22, height: 22)
        }
        Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(current.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        if on { Ionicon("checkmark-circle", size: 18, color: current.gold) }
      }
      .padding(.horizontal, 10).frame(height: 48).frame(maxWidth: .infinity)
      .background(preview.canvas, in: .rect(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? current.gold : current.line, lineWidth: on ? 2 : 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  // MARK: Eylemler

  /// Alt sayfayı kapatıp eylemi çalıştırır (onay penceresi ve gezinme sayfanın üstünde kalmasın).
  private func leave(_ action: @escaping () -> Void) {
    dismiss()
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      action()
    }
  }

  private func confirmDeleteModel() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.recite.deleteTitle"), t("learn.recite.deleteBody"), confirmText: t("learn.recite.deleteConfirm"), destructive: true) {
      ReciteModelStore.shared.delete()
      Toast.success(t("learn.recite.deleted"))
    }
  }

  private func confirmDeletePacks() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.diyanet.deletePacksTitle"), t("learn.diyanet.deletePacksBody"), confirmText: t("learn.diyanet.deletePacksConfirm"), destructive: true) {
      DiyanetPackStore.shared.deleteAll()
      Toast.success(t("learn.diyanet.packsDeleted"))
    }
  }

  private func confirmReset() {
    Haptics.impact(.light)
    AppAlert.confirm(t("learn.resetTitle"), t("learn.resetBody"), confirmText: t("learn.resetConfirm"), destructive: true) {
      Task {
        // Önce sunucuda silinir; ağ yoksa hata gösterilir ve yerel veri korunur (aksi halde sonraki eşitleme geri getirir).
        guard await LearnSync.shared.resetProgress() else { return }
        LocalStore.remove(LearnReminder.key)
        Haptics.notify(.success)
        Toast.success(t("learn.resetDone"))
      }
    }
  }
}

/// Kilitli (premium) kurs, ünite ya da ders: "Bu bölüm yakında" alt sayfası, tek düğme.
struct LearnLockedSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    VStack(spacing: 14) {
      ZStack {
        LearnStar().fill(look.lock)
        LearnStar().stroke(look.gold, lineWidth: 2)
        Ionicon("lock-closed", size: 24, color: look.lockInk)
      }.frame(width: 72, height: 72).padding(.top, 8)
      Text(t("learn.locked.title")).font(.system(size: 20, weight: .bold)).foregroundStyle(look.ink).multilineTextAlignment(.center)
      Text(t("learn.locked.body")).font(.system(size: 15)).foregroundStyle(look.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      LearnButton(title: t("common.ok")) { Haptics.impact(.light); dismiss() }
    }
    .padding(.horizontal, 20).padding(.bottom, 16)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(look.canvas)
    .environment(\.layoutDirection, Localizer.shared.layoutDirection)
    .presentationDetents([.height(330)])
    .presentationDragIndicator(.visible)
    .accessibilityElement(children: .contain)
  }
}
