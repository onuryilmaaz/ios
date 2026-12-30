import SwiftUI

@Observable
final class SurahDetailModel {
  private(set) var verses: [Verse] = []
  private(set) var surah: Surah?
  private(set) var loading = true
  private(set) var tajweed: [Int: [TajweedSegment]] = [:]
  /// Kelime meali: ayet numarası → kelimeler.
  private(set) var words: [Int: [VerseWord]] = [:]
  private(set) var wordsFailed = false
  private var wordsKey = ""

  func load(_ id: Int) async {
    loading = true
    let language = Localizer.shared.language
    let all = await QuranService.surahs()
    let verses = await QuranService.surah(id)
    guard !Task.isCancelled, Localizer.shared.language == language else { return }
    self.surah = all.first { $0.id == id }
    self.verses = verses
    loading = false
    QuranAudioPlayer.shared.configure(verses, title: self.surah.map { surahName($0) } ?? t("quran.detail"))
    UsageStore.shared.record("quran.surah")
  }
  func loadWords(_ id: Int) async {
    let key = "\(id)-\(QuranService.wordLanguage)"
    guard words.isEmpty || key != wordsKey else { return }
    words = [:]
    wordsKey = key
    wordsFailed = false
    let result = await QuranService.chapterWords(id)
    if Task.isCancelled { return }
    words = result
    wordsFailed = result.isEmpty
  }
  func loadTajweed(_ id: Int) async {
    guard tajweed.isEmpty else { return }
    let result = await QuranService.tajweed(id)
    if !Task.isCancelled { tajweed = result }
  }
}

struct SurahDetailView: View {
  @Environment(\.tokens) private var appTokens
  /// Tezhip (açık/koyu uygulama temasını izler); Sepya seçeneği eski açık kâğıt görünümünde kalır.
  private var sepia: Bool { QuranReadingStore.shared.settings.readingTheme == .sepia }
  private var tokens: Tokens { sepia ? Tokens(isDark: false) : appTokens }
  @Environment(\.dismiss) private var dismiss
  @State private var timing: [Int: [[Int]]] = [:]
  @Bindable private var audio = QuranAudioPlayer.shared
  let surahID: Int
  var focusVerse: Int?
  @State private var currentID: Int
  @State private var focus: Int?
  @State private var model = SurahDetailModel()
  @State private var search = ""
  @State private var readingOnly = false
  @State private var searching = false
  @State private var listeningOptions = false
  @State private var detail: Verse?
  @State private var showWords = false
  @State private var wordIndex: Int?
  @State private var share: Verse?
  @State private var initialFocus = false
  @State private var followVerses = false
  @State private var pickerOpen = false
  @State private var settingsOpen = false
  @State private var noteTarget: QuranVerseRef?
  @State private var visible = Set<Int>()

  init(surahID: Int, focusVerse: Int? = nil) {
    self.surahID = surahID
    self.focusVerse = focusVerse
    _currentID = State(initialValue: surahID)
    _focus = State(initialValue: focusVerse)
  }

  private var name: String { model.surah.map { surahName($0) } ?? t("quran.detail") }
  private var displayed: [Verse] { QuranSearch.verses(model.verses, query: search) }
  private var playingNumber: Int? {
    guard audio.verses.indices.contains(audio.activeIndex), audio.verses[audio.activeIndex].surah_id == currentID else { return nil }
    return audio.verses[audio.activeIndex].verse_number
  }

  private var topVisible: Int { visible.min() ?? focus ?? 1 }

  var body: some View {
    content
      .environment(\.tokens, tokens).environment(\.colorScheme, tokens.isDark ? .dark : .light).statusBar(tokens.isDark ? .light : .dark)
  }

  @ViewBuilder private var content: some View {
    let settings = QuranReadingStore.shared.settings
    let palette = QuranReadingPalette(theme: settings.readingTheme, tokens: tokens)
    VStack(spacing: 0) {
      if !readingOnly { header }
      if searching {
        HStack(spacing: 7) {
          AppSearchField(text: $search, placeholder: t("surah.searchPlaceholder"), clearLabel: t("quran.clearSearch"))
          Button { Haptics.impact(.light); search = ""; searching = false } label: {
            Ionicon("close-circle", size: 20, color: tokens.inkSubtle)
          }.buttonStyle(PressableStyle()).accessibilityLabel(t("surah.closeSearch"))
        }.padding(.horizontal, 14).padding(.bottom, 8)
      }
      if model.loading {
        VStack(spacing: 14) {
          AppSpinner(color: palette.accent)
          Text(t("surah.loading")).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if model.verses.isEmpty {
        VStack {
          QuranEmptyView(icon: "cloud-offline-outline", title: t("surah.loadFailed"))
          AppButton(title: t("common.retry"), variant: .secondary) { Task { await model.load(currentID) } }.padding(16)
        }.frame(maxHeight: .infinity)
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 0) {
              if !readingOnly { cartouche(settings).padding(.horizontal, 14).padding(.bottom, 14) }
              if searching && !search.isEmpty {
                Text(t("surah.searchResults", ["count": displayed.count])).font(.system(size: 12, weight: .medium))
                  .foregroundStyle(tokens.inkSubtle).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 8)
              }
              if displayed.isEmpty { QuranEmptyView(icon: "search-outline", title: t("surah.noMatch")) }
              if !readingOnly && settings.tajweed && settings.showArabic { TajweedLegendView().padding(.horizontal, 14).padding(.bottom, 14) }
              if flowing(settings) {
                flowingText(settings, palette: palette).padding(.horizontal, 14).padding(.bottom, 21)
              } else {
                ForEach(displayed) { verse in
                  verseCard(verse, settings: settings, palette: palette).id(verse.id).padding(.horizontal, 14).padding(.bottom, 21)
                    .onAppear { visible.insert(verse.verse_number) }
                    .onDisappear { visible.remove(verse.verse_number) }
                }
              }
            }.padding(.top, 8).padding(.bottom, 16)
          }
          .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
          .onChange(of: audio.activeIndex) { _, index in
            guard model.verses.indices.contains(index), playingNumber != nil else { return }
            let verse = model.verses[index]
            if !flowing(settings) && displayed.contains(where: { $0.id == verse.id }) {
              withAnimation { proxy.scrollTo(verse.id, anchor: UnitPoint(x: 0.5, y: 0.15)) }
            }
            QuranReadingStore.shared.setLastRead(surahId: currentID, name: name, verse: verse.verse_number)
          }
          .task {
            guard !initialFocus else { return }
            initialFocus = true
            let number = playingNumber ?? focus ?? 1
            QuranReadingStore.shared.setLastRead(surahId: currentID, name: name, verse: number)
            if let verse = model.verses.first(where: { $0.verse_number == number }), number > 1 {
              try? await Task.sleep(for: .milliseconds(250))
              proxy.scrollTo(verse.id, anchor: .top)
            }
            if DebugLaunch.quran == "verse" { detail = model.verses.first }
            if DebugLaunch.quran == "share" { share = model.verses.first }
          }
        }
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if readingOnly {
        roundButton("contract-outline", label: t("common.close")) { readingOnly = false }.padding(16)
      }
    }
    .toolbar(readingOnly ? .hidden : .automatic, for: .tabBar)
    .safeAreaInset(edge: .bottom, spacing: 0) { if !readingOnly && !model.loading && !model.verses.isEmpty { bottomBar(settings).padding(.horizontal, 14).padding(.bottom, 6) } }
    .background { if sepia { palette.canvas.ignoresSafeArea() } else { Color.clear.environment(\.tokens, tokens).learnBackground() } }
    .toolbar(.hidden, for: .navigationBar)
    .task(id: currentID) { Directory.record("surah." + String(currentID)) }
    .task(id: "\(currentID)-\(Localizer.shared.language.rawValue)") { await model.load(currentID) }
    .task(id: "\(currentID)-\(settings.tajweed)") { if settings.tajweed { await model.loadTajweed(currentID) } }
    .task(id: "\(currentID)-\(wordMode(settings))-\(audio.reciter)") {
      timing = [:]
      guard wordMode(settings), audio.reciter == "qf.basit.murattal" else { return }
      let rows = await ChapterTiming.load(currentID)
      if !Task.isCancelled { timing = rows }
    }
    .task(id: "\(currentID)-\(settings.wordByWord)-\(Localizer.shared.language.rawValue)") { if wordMode(settings) { await model.loadWords(currentID) } }
    .sheet(isPresented: $listeningOptions) {
      ListeningOptions().environment(\.tokens, tokens).presentationDetents([.medium, .large])
    }
    .sheet(item: $detail) { verse in VerseDetailView(surahID: currentID, name: name, verse: verse, showWords: showWords, wordIndex: wordIndex).environment(\.tokens, tokens) }
    .fullScreenCover(item: $share) { verse in VerseShareView(verse: verse, surahName: name).environment(\.tokens, tokens) }
    .sheet(isPresented: $pickerOpen) {
      SurahPickerSheet(title: t("quranDetail.pickSurah"), learn: !sepia) { id in switchSurah(id) }.environment(\.tokens, tokens)
    }
    .sheet(item: $noteTarget) { ref in QuranNoteEditor(surah: ref.surah, verse: ref.verse, surahTitle: name, learn: !sepia).environment(\.tokens, tokens) }
    .navigationDestination(isPresented: $settingsOpen) { QuranSettingsView() }
    .quranKeepsScreenOn()
    .onAppear {
      if DebugLaunch.quran == "flow" { QuranReadingStore.shared.updateSettings { $0.layoutMode = .mushaf; $0.showTranslation = false } }
    }
    .onDisappear {
      if !model.verses.isEmpty, !searching, let first = playingNumber ?? visible.min() {
        QuranReadingStore.shared.setLastRead(surahId: currentID, name: name, verse: first)
      }
    }
  }

  /// Akış kipi yalnız Arapça açık, meal kapalıyken.
  private func flowing(_ settings: QuranReadingSettings) -> Bool {
    settings.layoutMode == .mushaf && settings.showArabic && !settings.showTranslation
      && (focus ?? 1) <= 1 && !followVerses && playingNumber == nil
  }

  private func switchSurah(_ id: Int) {
    guard id != currentID else { return }
    audio.stop()
    model = SurahDetailModel()
    visible = []
    search = ""
    searching = false
    initialFocus = false
    followVerses = false
    focus = nil
    currentID = id
  }

  // MARK: Başlık

  private var header: some View {
    HStack(spacing: 7) {
      roundButton(dirIcon("chevron-back"), label: t("common.back")) { dismiss() }
      if !model.verses.isEmpty && !searching {
        roundButton("expand-outline", label: t("listeningOptions.focus")) { readingOnly = true }
      }
      Spacer(minLength: 4)
      Button { Haptics.impact(.light); pickerOpen = true } label: {
        HStack(spacing: 5) {
          Text(model.surah.map { surahName($0, withSuffix: true) } ?? t("quran.detail")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            .lineLimit(1).minimumScaleFactor(0.7)
          Ionicon("chevron-down", size: 14, color: tokens.inkMuted)
        }
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranDetail.pickSurah")).accessibilityAddTraits(.isHeader)
      Spacer(minLength: 4)
      roundButton("search", label: t("surah.searchVerse")) { searching.toggle(); if !searching { search = "" } }
      roundButton("settings-outline", label: t("quranDetail.settings")) { settingsOpen = true }
    }.padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10.5)
  }

  private func roundButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Ionicon(icon, size: 18, color: tokens.ink).frame(width: 35, height: 35)
        .background(tokens.surface, in: .circle).overlay(Circle().stroke(tokens.line, lineWidth: 1))
    }.buttonStyle(PressableStyle()).accessibilityLabel(label)
  }

  private func cartouche(_ settings: QuranReadingSettings) -> some View {
    let palette = MushafPalette(theme: settings.readingTheme == .sepia ? .sepia : .light)
    return VStack(spacing: 6) {
      SurahCartouche(name: model.surah?.name_arabic ?? " ", font: 26, palette: palette)
      Text(model.surah.map { surahName($0, withSuffix: true) + " · " + t("quran.verseCount", ["count": $0.verse_count]) } ?? "")
        .font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
    }
  }

  // MARK: Alt çubuk

  private var hasLatin: Bool { model.verses.contains { !($0.transcription ?? "").isEmpty } }

  private func bottomBar(_ settings: QuranReadingSettings) -> some View {
    let hasLatin = hasLatin
    return VStack(spacing: 6) {
      if audio.state != .idle || audio.failed { playerRow }
      HStack(spacing: 4) {
        barButton("book-outline", t("mushaf.title"), iconOnly: hasLatin) {
          nav(QuranIndex.shared.page(of: currentID, playingNumber ?? topVisible))
        }
        barToggle(t("quranDetail.translation"), on: settings.showTranslation) {
          QuranReadingStore.shared.updateSettings { $0.toggle(\.showTranslation, hasLatin: hasLatin) }
        }
        barToggle(t("quranDetail.arabic"), on: settings.showArabic) {
          QuranReadingStore.shared.updateSettings { $0.toggle(\.showArabic, hasLatin: hasLatin) }
        }
        if hasLatin {
          barToggle(t("quranDetail.latin"), on: settings.showLatin) {
            QuranReadingStore.shared.updateSettings { $0.toggle(\.showLatin, hasLatin: true) }
          }
        }
        barButton(audio.state == .playing ? "pause" : "play", t(audio.state == .playing ? "surah.pause" : "quranDetail.listen"), accent: true, iconOnly: hasLatin) { listen() }
      }.padding(5).background(tokens.surface, in: .capsule).overlay(Capsule().stroke(tokens.line, lineWidth: 1))
    }
  }

  private func nav(_ page: Int) { Haptics.impact(.light); QuranNavigation.shared.openMushaf(page) }

  private func listen() {
    Haptics.impact(.medium)
    if audio.state == .idle {
      if flowing(QuranReadingStore.shared.settings) { followVerses = true }
      let start = topVisible
      audio.play(index: model.verses.firstIndex { $0.verse_number == start } ?? 0)
    } else { audio.toggle() }
  }

  private func barButton(_ icon: String, _ title: String, accent: Bool = false, iconOnly: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if audio.state == .loading && accent { AppSpinner(size: 14, color: tokens.onAccent) }
        else { Ionicon(icon, size: 15, color: accent ? tokens.onAccent : tokens.accent) }
        if !iconOnly { Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(accent ? tokens.onAccent : tokens.textPrimary).lineLimit(1).minimumScaleFactor(0.7) }
      }.padding(.horizontal, 6).frame(minWidth: 44, maxWidth: iconOnly ? 44 : .infinity).frame(height: 40)
        .background(accent ? tokens.accentFill : .clear, in: .capsule)
    }.buttonStyle(PressableStyle()).accessibilityLabel(title)
  }

  private func barToggle(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.medium); action() } label: {
      HStack(spacing: 5) {
        Ionicon(on ? "checkmark-circle" : "ellipse-outline", size: 16, color: on ? tokens.accent : tokens.inkSubtle)
        Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(on ? tokens.textPrimary : tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
      }.padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 40)
    }.buttonStyle(PressableStyle()).accessibilityAddTraits(on ? .isSelected : [])
  }

  private var playerRow: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 8) {
        Text(audio.activeIndex >= 0 && audio.verses.indices.contains(audio.activeIndex) ? t("surah.nthVerse", ["n": audio.verses[audio.activeIndex].verse_number]) : t("quran.verseCount", ["count": audio.verses.count]))
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Spacer()
        QuranDownloadButton(surah: currentID, surahName: name, reciter: audio.reciter)
      }
      if audio.duration > 0 {
        PlaybackStrip(fraction: audio.position / audio.duration, speed: audio.speed,
          label: { "\(time($0 * audio.duration)) / \(time(audio.duration))" },
          seek: { audio.seek($0 * audio.duration) }, changeSpeed: audio.changeSpeed)
      }
      if playingNumber != nil { playbackControls }
      if audio.failed { Text(t("surah.audioFailed")).font(.system(size: 12)).foregroundStyle(tokens.danger) }
    }.padding(.horizontal, 14).padding(.vertical, 10).appPanel(tokens)
  }
  private var playbackControls: some View {
    let mode = audio.repeatMode
    let index = audio.activeIndex
    return HStack(spacing: 6) {
      Button {
        audio.advanceRepeat()
      } label: {
        HStack(spacing: 5) {
          Ionicon("repeat", size: 18, color: tokens.accent)
          Text(audio.segment.isEmpty ? t(mode == .off ? "alarm.custom.repeat" : mode == .single ? "surah.modeVerse" : "quranBrowse.surah") : "\(audio.cursor + 1)/\(audio.segment.count)")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(tokens.accent).lineLimit(1)
        }.padding(.horizontal, 12).frame(height: 34)
          .background(mode == .off ? tokens.fill : tokens.accentSoft, in: .capsule)
      }.buttonStyle(PressableStyle()).accessibilityAddTraits(mode == .off ? [] : .isSelected)
      Button { listeningOptions = true } label: {
        Ionicon("time-outline", size: 20, color: tokens.accent)
          .frame(width: 36, height: 34).background(audio.sleepMinutes != 0 ? tokens.accentSoft : tokens.fill, in: .capsule)
          .frame(width: 44, height: 44).contentShape(.rect)
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("listeningOptions.title"))
      Spacer(minLength: 0)
      playbackButton("play-skip-back", "yearSummary.story.previous", audio.segment.isEmpty ? index > 0 : audio.cursor > 0) { audio.step(-1) }
      playbackButton("stop", "listen.stop", true) { audio.repeatMode = .off; audio.stop() }
      playbackButton("play-skip-forward", "yearSummary.story.next", audio.segment.isEmpty ? index + 1 < audio.verses.count : audio.cursor + 1 < audio.segment.count) { audio.step(1) }
    }
  }

  private func playbackButton(_ icon: String, _ key: String, _ enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Ionicon(icon, size: 17, color: enabled ? tokens.textPrimary : tokens.inkSubtle)
        .frame(width: 44, height: 44).contentShape(.rect)
    }.buttonStyle(PressableStyle()).disabled(!enabled).accessibilityLabel(t(key))
  }

  private func time(_ seconds: Double) -> String { let s = max(0, Int(seconds)); return "\(s / 60):\(String(format: "%02d", s % 60))" }

  // MARK: Ayet kartı

  private func verseCard(_ verse: Verse, settings: QuranReadingSettings, palette p: QuranReadingPalette) -> some View {
    let active = audio.verses.indices.contains(audio.activeIndex) && audio.verses[audio.activeIndex].id == verse.id
    let arabicScale = settings.arabicScale
    let meal = settings.translationScale
    let latin = settings.showLatin ? verse.transcription.flatMap { $0.isEmpty ? nil : $0 } : nil
    // Yalnız Latin açıkken okunuşu olmayan ayet boş kalmasın.
    let showArabic = settings.showArabic || (latin == nil && !settings.showTranslation)
    let script = showArabic || latin != nil
    let marked = QuranBookmarkStore.shared.contains(currentID, verse.verse_number)
    let noted = QuranNoteStore.shared.has(currentID, verse.verse_number)
    let center = settings.translationAlign == .center
    return VStack(spacing: 0) {
      HStack(spacing: 14) {
        Text("\(verse.verse_number)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(tokens.onAccent)
          .frame(width: 21, height: 21).background(p.accent, in: .circle)
        Spacer()
        if !readingOnly {
        cardIcon("language-outline", color: p.secondary, label: t("verse.tabWords")) { openWords(verse) }
        cardIcon("book-outline", color: p.secondary, label: t("surah.tafsir")) { showWords = false; wordIndex = nil; detail = verse }
        cardIcon("share-outline", color: p.secondary, label: t("surah.shareVerse")) { share = verse }
        cardIcon(marked ? "bookmark" : "bookmark-outline", color: marked ? p.accent : p.secondary, label: t(marked ? "quranDetail.unbookmark" : "quranDetail.bookmark"), medium: true) {
          QuranBookmarkStore.shared.toggle(currentID, verse.verse_number)
        }.confirmationPulse(marked)
        cardIcon(noted ? "create" : "create-outline", color: noted ? p.accent : p.secondary, label: t("quranDetail.note")) {
          noteTarget = .init(surah: currentID, verse: verse.verse_number)
        }
        }
      }.padding(.horizontal, 24).padding(.vertical, 12).background(active ? p.accent.opacity(0.1) : p.canvas)
      Rectangle().fill(p.line).frame(height: 1)
      VStack(alignment: .leading, spacing: 3.5) {
        if let latin {
          Text(latin).font(.system(size: 24 * settings.latinScale)).lineSpacing(26 * settings.latinScale).foregroundStyle(p.primary)
        }
        if showArabic {
          if wordMode(settings), let words = model.words[verse.verse_number], !words.isEmpty {
            wordGrid(words, verse: verse, scale: arabicScale, palette: p).padding(.vertical, 4)
          } else {
            QuranArabicText(text: verse.verse_simplified, segments: settings.tajweed ? model.tajweed[verse.verse_number] : nil, color: p.arabic, accent: p.accent,
                            size: 22 * arabicScale, centered: settings.arabicAlign == .center).padding(.vertical, 4)
          }
        }
        if script && settings.showTranslation { Rectangle().fill(p.line).frame(height: 1).padding(.vertical, 7) }
        if settings.showTranslation {
          let text = script ? "\"\(verse.translation.text)\"" : "\(verse.verse_number). \(verse.translation.text)"
          Text(text).font(script ? .system(size: 16 * meal, weight: .medium).italic() : .system(size: 16 * meal)).lineSpacing(12 * meal)
            .foregroundStyle(active ? p.accent : (script ? p.secondary : p.primary))
            .multilineTextAlignment(center ? .center : .leading).frame(maxWidth: .infinity, alignment: center ? .center : .leading)
            .padding(.vertical, script ? 0 : 6)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 4)
    }
    .background(active ? p.accent.opacity(0.06) : p.surface, in: .rect(cornerRadius: 14))
    .clipShape(.rect(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(active ? p.accent : p.line, lineWidth: 1))
    .contentShape(.rect).onTapGesture {
      if readingOnly { readingOnly = false; return }
      Haptics.impact(.light)
      if let index = model.verses.firstIndex(where: { $0.id == verse.id }) { audio.play(index: index) }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(readingOnly ? t("common.close") : t("surah.listenVerse", ["n": verse.verse_number]))
  }

  private func cardIcon(_ icon: String, color: Color, label: String, medium: Bool = false, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(medium ? .medium : .light); action() } label: { Ionicon(icon, size: 18, color: color) }
      .buttonStyle(PressableStyle()).accessibilityLabel(label)
  }

  private func openWords(_ verse: Verse, index: Int? = nil) {
    showWords = true
    wordIndex = index
    detail = verse
  }

  private func wordMode(_ settings: QuranReadingSettings) -> Bool {
    settings.wordByWord && settings.layoutMode == .verses && Localizer.shared.language != .ar
  }

  /// Kelime meali: her Arapça kelimenin altında anlamı, sağdan sola akar.
  private func wordGrid(_ words: [VerseWord], verse: Verse, scale: Double, palette p: QuranReadingPalette) -> some View {
    let active = audio.verses.indices.contains(audio.activeIndex) && audio.verses[audio.activeIndex].id == verse.id
    let highlight = active && audio.reciter == "qf.basit.murattal" ? ChapterTiming.word(timing[verse.id] ?? [], words.count, Int(audio.position * 1000)) : nil
    return FlowLayout(spacing: 10.5) {
      ForEach(Array(words.enumerated()), id: \.offset) { index, word in
        Button { openWords(verse, index: index) } label: {
          VStack(spacing: 3.5) {
            Text(QuranFont.text(word.arabic)).font(.custom(QuranFont.name, size: 22 * scale)).foregroundStyle(p.arabic).fixedSize()
            Text(word.meaning ?? "").font(.system(size: 12 * scale)).foregroundStyle(p.secondary)
              .multilineTextAlignment(.center).frame(maxWidth: 110 * scale).fixedSize(horizontal: false, vertical: true)
              .environment(\.layoutDirection, Localizer.shared.layoutDirection)
          }
          .padding(.horizontal, 7).padding(.vertical, 5.25)
          .background(index == highlight ? p.accent.opacity(0.26) : p.canvas.opacity(0.6), in: .rect(cornerRadius: 10.5))
          .accessibilityElement(children: .combine)
        }.buttonStyle(PressableStyle())
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .environment(\.layoutDirection, .rightToLeft)
  }

  private func flowingText(_ settings: QuranReadingSettings, palette: QuranReadingPalette) -> some View {
    let ornament = QuranReadingStore.shared.mushafOrnament
    let mushafTheme: MushafTheme = settings.readingTheme == .sepia ? .sepia : .light
    let mushaf = MushafPalette(theme: mushafTheme)
    let stopSize = 22 * settings.arabicScale
    // Basılı kâğıt: koyu temada da krem kâğıt üstünde koyu mürekkep.
    let paper = tokens.isDark && !sepia
    let palette = paper ? QuranReadingPalette(paper: mushaf) : palette
    return VStack(spacing: 12) {
      if search.isEmpty && currentID != 1 && currentID != 9 {
        QuranArabicText(text: QuranScripture.basmala, color: palette.accent, accent: palette.accent, size: 20 * settings.arabicScale)
      }
      displayed.reduce(Text("")) { result, verse in
        let stop: Text
        if let image = MushafVerseStop.image(number: verse.verse_number, size: stopSize, palette: mushaf, ornament: ornament, theme: mushafTheme) {
          stop = Text(" ") + Text(Image(uiImage: image)).baselineOffset(-stopSize * 0.2) + Text(" ")
        } else {
          stop = Text(" ﴿\(verse.verse_number)﴾ ").font(.system(size: 14 * settings.arabicScale)).foregroundColor(palette.accent)
        }
        return result + QuranArabicText.styled(text: verse.verse_simplified, segments: settings.tajweed ? model.tajweed[verse.verse_number] : nil,
          color: palette.arabic, accent: palette.accent, size: 26 * settings.arabicScale) + stop
      }.lineSpacing(30 * settings.arabicScale).frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .rightToLeft)
    }.padding(.horizontal, 24).padding(.vertical, 30)
      .background(palette.surface)
      .overlay(MushafFrame(palette: mushaf, band: ornament.frameBand, ornament: ornament))
  }
}


private struct ListeningOptions: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  private let audio = QuranAudioPlayer.shared
  @State private var first = ""
  @State private var last = ""
  @State private var times = 3

  private func digits(_ value: Binding<String>) -> Binding<String> {
    Binding(get: { value.wrappedValue }, set: { text in
      value.wrappedValue = text.compactMap { $0.wholeNumberValue }.map(String.init).joined()
    })
  }

  private var valid: Bool {
    guard let a = Int(first), let b = Int(last) else { return false }
    return a >= 1 && a <= b && b <= audio.verses.count
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text(t("listeningOptions.title")).font(.title3.bold())
          Spacer()
          Button(t("common.close")) { dismiss() }.foregroundStyle(tokens.accent)
        }
        Text(t("listeningOptions.timer")).font(.headline)
        FlowLayout(spacing: 6) {
          ForEach([0, 15, 30, 45, -1], id: \.self) { n in
            let label = n == 0 ? t("listeningOptions.off") : n < 0 ? t("listeningOptions.end") : t("listeningOptions.minutes", ["n": n])
            Chip(title: label, selected: audio.sleepMinutes == n) { audio.setSleep(n) }
          }
        }
        Divider()
        Text(t("listeningOptions.range")).font(.headline)
        HStack {
          InputField(label: t("listeningOptions.first"), text: digits($first), keyboard: .numberPad, maxLength: 3)
          InputField(label: t("listeningOptions.last"), text: digits($last), keyboard: .numberPad, maxLength: 3)
        }
        HStack {
          ForEach([3, 5, 10], id: \.self) { n in
            Chip(title: "\(n)×", selected: n == times) { times = n }
          }
          AppButton(title: t("surah.play"), disabled: !valid) {
            guard valid, let a = Int(first), let b = Int(last) else { return }
            audio.playRange(first: a, last: b, times: times)
            dismiss()
          }
        }
      }.padding(20).foregroundStyle(tokens.textPrimary)
    }.background(tokens.canvas).scrollDismissesKeyboard(.interactively)
      .onAppear {
        let start = (audio.segment.first ?? audio.activeIndex) + 1
        first = String(start)
        last = String(audio.segment.last.map { $0 + 1 } ?? min(start + 4, audio.verses.count))
        if let end = Int(last), !audio.segment.isEmpty { times = audio.segment.count / max(1, end - start + 1) }
      }
  }
}

enum ChapterTiming {
  struct Response: Decodable {
    struct Row: Decodable {
      struct Audio: Decodable { let url: String; let segments: [[Int]]? }
      let id, verse_number: Int
      let audio: Audio?
    }
    let verses: [Row]
  }
  static func word(_ parts: [[Int]], _ count: Int, _ ms: Int) -> Int? {
    guard count > 0, parts.allSatisfy({ $0.count == 4 && (0..<count).contains($0[0]) && $0[1] == $0[0] + 1 && $0[2] >= 0 && $0[3] > $0[2] }),
          Set(parts.map { $0[0] }).count == count else { return nil }
    return parts.first { $0[2] <= ms && ms < $0[3] }?.first
  }
  static func load(_ id: Int) async -> [Int: [[Int]]] {
    guard let url = URL(string: "https://api.quran.com/api/v4/verses/by_chapter/\(id)?audio=2&audio_fields=segments&per_page=300"),
          let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8)),
          let result = try? JSONDecoder().decode(Response.self, from: data) else { return [:] }
    var rows: [Int: [[Int]]] = [:]
    for row in result.verses {
      guard let audio = row.audio,
        QuranAudioSequence.url(surah: id, verse: row.verse_number, globalVerseID: row.id, reciter: "qf.basit.murattal")?.absoluteString == "https://verses.quran.com/" + audio.url else { continue }
      rows[row.id] = audio.segments
    }
    return rows
  }
}
