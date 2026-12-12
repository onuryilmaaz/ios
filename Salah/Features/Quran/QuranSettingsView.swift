import SwiftUI

/// Okuma ayarları: ekran, hizalama, yazı boyutları, okuma seçenekleri ve okuyan (kâri) listesi.
struct QuranSettingsView: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var audio = QuranAudioPlayer.shared
  @State private var preview: Verse?
  @State private var downloadsOpen = false

  private var store: QuranReadingStore { .shared }

  var body: some View {
    let s = store.settings
    VStack(spacing: 0) {
      StandardHeader(title: "")
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(t("quranSettings.title")).font(.system(size: 28, weight: .bold)).foregroundStyle(tokens.textPrimary).padding(.bottom, 2)
          card { toggleRow(t("quranSettings.keepScreenOn"), hint: t("quranSettings.keepScreenOnHint"), on: s.keepScreenOn) { v in update { $0.keepScreenOn = v } } }
          alignCard(s)
          sizeCard(s)
          readingCard(s)
          ornamentCard(s)
          reciterCard
        }.padding(.horizontal, 16).padding(.bottom, 32)
      }.scrollIndicators(.hidden)
    }
    .background(tokens.canvas).toolbar(.hidden, for: .navigationBar)
    .task { preview = await QuranService.verse(surahId: 1, verseNumber: 1) }
    .onDisappear { QuranReciterPreview.shared.stop() }
    .sheet(isPresented: $downloadsOpen) {
      QuranDownloadsView().environment(\.tokens, tokens).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
  }

  private func update(_ change: (inout QuranReadingSettings) -> Void) { store.updateSettings(change) }

  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 12) { content() }
      .padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.surface, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.line, lineWidth: 1))
  }

  private func heading(_ text: String) -> some View {
    Text(text).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary)
  }

  private func toggleRow(_ title: String, hint: String? = nil, on: Bool, set: @escaping (Bool) -> Void) -> some View {
    Toggle(isOn: Binding(get: { on }, set: { Haptics.impact(.medium); set($0) })) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary)
        if let hint { Text(hint).font(.system(size: 12)).foregroundStyle(tokens.textSecondary) }
      }
    }.tint(tokens.accent)
  }

  private func optionRow<Value: Hashable>(_ options: [(Value, String)], selected: Value, set: @escaping (Value) -> Void) -> some View {
    HStack(spacing: 8) {
      ForEach(options, id: \.0) { option in
        let on = option.0 == selected
        Button { Haptics.impact(.light); set(option.0) } label: {
          Text(option.1).font(.system(size: 13.5, weight: on ? .semibold : .medium)).foregroundStyle(on ? tokens.accent : tokens.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).frame(height: 40)
            .background(on ? tokens.accentSoft : .clear, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? tokens.accent : tokens.line, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityAddTraits(on ? .isSelected : [])
      }
    }
  }

  private func alignCard(_ s: QuranReadingSettings) -> some View {
    card {
      heading(t("quranSettings.translationAlign"))
      optionRow([(QuranTextAlign.start, t("quranSettings.alignStart")), (.center, t("quranSettings.alignCenter"))], selected: s.translationAlign) { v in update { $0.translationAlign = v } }
      heading(t("quranSettings.arabicAlign")).padding(.top, 4)
      optionRow([(QuranArabicAlign.end, t("quranSettings.alignEnd")), (.center, t("quranSettings.alignCenter"))], selected: s.arabicAlign) { v in update { $0.arabicAlign = v } }
    }
  }

  private func sizeCard(_ s: QuranReadingSettings) -> some View {
    card {
      heading(t("quranSettings.translationSize"))
      slider(s.translationScale) { v in update { $0.translationScale = v } }
      Text(preview?.translation.text ?? t("quranSettings.previewFallback")).font(.system(size: 16 * s.translationScale)).lineSpacing(6 * s.translationScale)
        .foregroundStyle(tokens.textPrimary).multilineTextAlignment(s.translationAlign == .center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: s.translationAlign == .center ? .center : .leading)
        .padding(12).background(tokens.canvas, in: .rect(cornerRadius: 14))
      heading(t("quranSettings.arabicSize")).padding(.top, 4)
      slider(s.arabicScale) { v in update { $0.arabicScale = v } }
      Text(QuranFont.text(QuranScripture.basmala)).font(.custom(QuranFont.name, size: 24 * s.arabicScale)).foregroundStyle(tokens.textPrimary)
        .frame(maxWidth: .infinity, alignment: s.arabicAlign == .center ? .center : .leading).environment(\.layoutDirection, .rightToLeft)
        .padding(12).background(tokens.canvas, in: .rect(cornerRadius: 14))
    }
  }

  private func slider(_ value: Double, set: @escaping (Double) -> Void) -> some View {
    HStack(spacing: 10) {
      Text("A").font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
      Slider(value: Binding(get: { value }, set: { set((($0 * 20).rounded() / 20)) }), in: QuranReadingSettings.scaleRange, step: 0.05).tint(tokens.accent)
      Text("A").font(.system(size: 22, weight: .medium)).foregroundStyle(tokens.textSecondary)
    }.environment(\.layoutDirection, .leftToRight).accessibilityLabel(t("surah.fontSize"))
  }

  private func readingCard(_ s: QuranReadingSettings) -> some View {
    card {
      heading(t("quranSettings.reading"))
      optionRow([(QuranLayout.verses, t("quranSettings.layoutVerses")), (.mushaf, t("quranSettings.layoutFlow"))], selected: s.layoutMode) { v in update { $0.layoutMode = v } }
      toggleRow(t("surah.tajweed"), on: s.tajweed) { v in update { $0.tajweed = v } }
      if Localizer.shared.language != .ar {
        toggleRow(t("surah.wordByWord"), on: s.wordByWord) { v in update { $0.wordByWord = v } }
      }
      Text(t("surah.readingTheme")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
      optionRow(QuranReadingTheme.allCases.map { ($0, t($0.labelKey)) }, selected: s.readingTheme) { v in update { $0.readingTheme = v } }
    }
  }

  private func ornamentCard(_ s: QuranReadingSettings) -> some View {
    let palette = MushafPalette(theme: s.readingTheme == .sepia ? .sepia : .light)
    return card {
      heading(t("quranSettings.ornament"))
      HStack(spacing: 10) {
        ForEach(MushafOrnament.allCases, id: \.self) { ornament in
          let on = store.mushafOrnament == ornament
          Button { Haptics.impact(.light); store.setOrnament(ornament) } label: {
            VStack(spacing: 8) {
              MushafOrnamentPreview(ornament: ornament, palette: palette)
              Text(t(ornament.labelKey)).font(.system(size: 13.5, weight: on ? .semibold : .medium)).foregroundStyle(on ? tokens.accent : tokens.textSecondary)
            }
            .padding(8).frame(maxWidth: .infinity)
            .background(on ? tokens.accentSoft : .clear, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(on ? tokens.accent : tokens.line, lineWidth: on ? 2 : 1))
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(on ? .isSelected : [])
        }
      }
    }
  }

  private var reciterCard: some View {
    let preview = QuranReciterPreview.shared
    return card {
      heading(t("quranSettings.reciter"))
      VStack(spacing: 0) {
        ForEach(Array(QuranReciters.all.enumerated()), id: \.element.id) { i, reciter in
          if i > 0 { Rectangle().fill(tokens.line).frame(height: 1) }
          let selected = audio.reciter == reciter.id
          HStack(spacing: 10) {
            Button { Haptics.impact(.light); preview.toggle(reciter.id) } label: {
              ZStack {
                if preview.loadingID == reciter.id { ProgressView().tint(tokens.accent) }
                else { Ionicon(preview.playingID == reciter.id ? "pause" : "play", size: 14, color: tokens.accent) }
              }.frame(width: 34, height: 34).background(tokens.accentSoft, in: .circle)
            }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranSettings.previewReciter", ["name": reciter.name]))
            Button { Haptics.impact(.light); audio.chooseReciter(reciter.id) } label: {
              HStack {
                Text(reciter.name).font(.system(size: 15, weight: selected ? .semibold : .medium)).foregroundStyle(tokens.textPrimary)
                  .frame(maxWidth: .infinity, alignment: .leading)
                if selected { Ionicon("checkmark-circle", size: 20, color: tokens.accent) }
              }.contentShape(.rect)
            }.buttonStyle(PressableStyle(pressedOpacity: 0.6)).accessibilityAddTraits(selected ? .isSelected : [])
          }.padding(.vertical, 8)
        }
      }
      Text(t("quranSettings.audioCredit")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
      Rectangle().fill(tokens.line).frame(height: 1)
      Button { Haptics.impact(.light); downloadsOpen = true } label: {
        HStack(spacing: 10) {
          Ionicon("cloud-download-outline", size: 20, color: tokens.accent)
          Text(t("quranOffline.title")).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
          Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
        }.contentShape(.rect)
      }.buttonStyle(PressableStyle(pressedOpacity: 0.6))
    }
  }
}

/// "Ekran açık kalsın" ayarı: okuma ve mushaf ekranında ekran kararmaz.
private struct QuranKeepScreenOn: ViewModifier {
  func body(content: Content) -> some View {
    let on = QuranReadingStore.shared.settings.keepScreenOn
    content
      .onAppear { UIApplication.shared.isIdleTimerDisabled = on }
      .onChange(of: on) { _, value in UIApplication.shared.isIdleTimerDisabled = value }
      .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
  }
}
extension View {
  func quranKeepsScreenOn() -> some View { modifier(QuranKeepScreenOn()) }
}
