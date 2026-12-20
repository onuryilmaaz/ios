import SwiftUI

/// Sure sırası numarası taşıyan 8 köşeli yıldız süsü.
struct QuranSurahStar: View {
  @Environment(\.tokens) private var tokens
  let number: Int
  var size: CGFloat = 38
  var learn = false
  var body: some View {
    let look = tokens.learn
    ZStack {
      LearnStar().fill(learn ? look.accentSoft : (tokens.isDark ? Gold.s700.opacity(0.35) : Gold.s50))
      LearnStar().stroke(learn ? look.gold : tokens.gold, lineWidth: 1)
      Text("\(number)").font(.system(size: size * 0.3, weight: .semibold)).monospacedDigit()
        .foregroundStyle(learn ? look.gold : (tokens.isDark ? Gold.s300 : Gold.s600)).minimumScaleFactor(0.6)
    }.frame(width: size, height: size)
  }
}

/// Sure satırı: yıldız, ad, "N. Cüz · N. Sıra · N Ayet", Arapça ad.
struct QuranSurahRow: View {
  @Environment(\.tokens) private var tokens
  let surah: Surah
  let index: QuranIndex
  let action: () -> Void
  var learn = false
  var body: some View {
    let look = tokens.learn
    let ink = learn ? look.ink : tokens.textPrimary
    let muted = learn ? look.muted : tokens.textSecondary
    let accent = learn ? look.accent : tokens.accent
    let juz = index.juz(ofSurah: surah.id)
    let meta = surah.revelation_order.map { t("quranBrowse.surahMeta", ["juz": juz, "order": $0, "count": surah.verse_count]) }
      ?? t("quranBrowse.surahMetaShort", ["juz": juz, "count": surah.verse_count])
    Button(action: action) {
      HStack(spacing: 12) {
        QuranSurahStar(number: surah.id, learn: learn)
        VStack(alignment: .leading, spacing: 2) {
          Text(surahName(surah, withSuffix: true)).font(.system(size: 15, weight: .medium)).foregroundStyle(ink).lineLimit(1)
          Text(meta).font(.system(size: 12)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
        if QuranDownloads.shared.hasAudio(surah: surah.id) {
          Ionicon("cloud-done-outline", size: 15, color: accent).accessibilityLabel(t("quranOffline.downloaded"))
        }
        Text(surah.name_arabic ?? "").font(.system(size: 18)).foregroundStyle(accent).lineLimit(1)
      }.padding(.horizontal, 14).padding(.vertical, 9).contentShape(.rect)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.6))
    .accessibilityLabel(t("quran.surahA11y", ["id": surah.id, "name": surahName(surah), "count": surah.verse_count]))
  }
}

/// Sure seçme sayfası (aranabilir liste): sık okunanlara ekleme ve okuma ekranında sure değiştirme.
struct SurahPickerSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  var title: String
  var learn = false
  var onPick: (Int) -> Void
  @State private var surahs: [Surah] = []
  @State private var query = ""

  var body: some View {
    let look = tokens.learn
    VStack(spacing: 0) {
      HStack {
        Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(learn ? look.ink : tokens.textPrimary)
        Spacer()
        Button { Haptics.impact(.light); dismiss() } label: {
          Ionicon("close", size: 20, color: learn ? look.muted : tokens.inkMuted).frame(width: 35, height: 35).background(learn ? look.quranCard : tokens.surface, in: .circle)
            .overlay(Circle().stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
      }.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)
      QuranSearchField(text: $query, placeholder: t("quran.search"), clearLabel: t("quran.clearSearch"), learn: learn).padding(.horizontal, 14).padding(.bottom, 8)
      ScrollView {
        let filtered = QuranSearch.surahs(surahs, query: query)
        LazyVStack(spacing: 0) {
          ForEach(Array(filtered.enumerated()), id: \.element.id) { i, s in
            if i > 0 { Rectangle().fill(learn ? look.quranLine : tokens.line).frame(height: 1).padding(.leading, 58) }
            QuranSurahRow(surah: s, index: .shared, action: { Haptics.impact(.light); onPick(s.id); dismiss() }, learn: learn)
          }
        }.background(learn ? look.quranCard : tokens.surface, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
          .padding(.horizontal, 16).padding(.bottom, 24)
        if filtered.isEmpty && !surahs.isEmpty { QuranEmptyView(icon: "search-outline", title: t("quran.notFound"), message: t("quran.notFoundHint"), learn: learn) }
      }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
    }
    .background { if learn { Color.clear.learnBackground() } else { tokens.canvas } }
    .presentationDetents([.large]).presentationDragIndicator(.visible)
    .task { surahs = await QuranService.surahs() }
  }
}

/// Gezgin: Sure / Cüz / Sayfa / Hızlı Git.
struct QuranBrowseView: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  @Bindable private var nav = QuranNavigation.shared
  @State var tab: QuranBrowseTab
  @State private var surahSheet = false
  @State private var pageSheet = false
  @State private var surahs: [Surah] = []
  @State private var query = ""
  @State private var pageQuery = ""
  // Hızlı Git
  @State private var goSurah = 1
  @State private var goVerse = 1
  @State private var goPage = 1
  @State private var goText: Verse?
  @State private var goLoading = true
  @Bindable private var audio = QuranAudioPlayer.shared

  init(initialTab: QuranBrowseTab) { _tab = State(initialValue: initialTab) }

  private var index: QuranIndex { .shared }
  private var tabs: [(QuranBrowseTab, String)] {
    [(.surah, t("quranBrowse.surah")), (.juz, t("quranBrowse.juz")), (.page, t("quranBrowse.page")), (.go, t("quranBrowse.go"))]
  }

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("quran.title"), learn: true)
      selector.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 10)
      switch tab {
      case .surah: surahTab
      case .juz: juzTab
      case .page: pageTab
      case .go: goTab
      }
    }
    .learnBackground().toolbar(.hidden, for: .navigationBar)
    .task { surahs = await QuranService.surahs() }
    .onDisappear { if tab == .go { audio.stop() } }
  }

  private var selector: some View {
    HStack(spacing: 2) {
      ForEach(tabs, id: \.0) { item in
        let on = tab == item.0
        Button { Haptics.selection(); tab = item.0 } label: {
          Text(item.1).font(.system(size: 14, weight: on ? .semibold : .medium)).foregroundStyle(on ? look.tabSelectedInk : look.tabInk)
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).frame(height: 34)
            .background(on ? look.tabSelected : .clear, in: .capsule)
        }.buttonStyle(PressableStyle()).accessibilityAddTraits(on ? .isSelected : [])
      }
    }.padding(3).background(look.chip, in: .capsule)
  }

  private func surah(_ id: Int) -> Surah? { surahs.first { $0.id == id } }
  private func name(_ id: Int) -> String { surah(id).map { surahName($0) } ?? "\(id)" }
  private func openSurah(_ id: Int, verse: Int? = nil) { Haptics.impact(.light); nav.path.append(.surah(id, verse)) }

  // MARK: Sure

  private var surahTab: some View {
    ScrollView {
      VStack(spacing: 12) {
        if let last = QuranReadingStore.shared.lastRead { lastReadCard(last) }
        QuranSearchField(text: $query, placeholder: t("quran.search"), clearLabel: t("quran.clearSearch"), learn: true)
        let filtered = QuranSearch.surahs(surahs, query: query)
        if surahs.isEmpty {
          ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(look.fill).frame(height: 46) }
        } else if filtered.isEmpty {
          QuranEmptyView(icon: "search-outline", title: t("quran.notFound"), message: t("quran.notFoundHint"), learn: true)
        } else {
          LazyVStack(spacing: 0) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { i, s in
              if i > 0 { Rectangle().fill(look.quranLine).frame(height: 1).padding(.leading, 58) }
              QuranSurahRow(surah: s, index: index, action: { openSurah(s.id) }, learn: true)
            }
          }.background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
        }
      }.padding(.horizontal, 16).padding(.bottom, 24)
    }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
  }

  private func lastReadCard(_ last: QuranReadingStore.LastRead) -> some View {
    let date = Date(timeIntervalSince1970: last.updatedAt / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Localizer.shared.locale))
    return Button { openSurah(last.surahId, verse: last.verseNumber) } label: {
      HStack(spacing: 12) {
        QuranSurahStar(number: last.surahId, learn: true)
        VStack(alignment: .leading, spacing: 2) {
          Text(surah(last.surahId).map { surahName($0, withSuffix: true) } ?? last.surahName).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink).lineLimit(1)
          Text(t("quranBrowse.lastRead", ["verse": last.verseNumber])).font(.system(size: 12, weight: .medium)).foregroundStyle(look.accent)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Text(date).font(.system(size: 12)).foregroundStyle(look.muted).tabularNumbers()
      }.padding(14).background(look.quranCard, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
    }.buttonStyle(PressableStyle())
  }

  // MARK: Cüz

  private var juzTab: some View {
    ScrollView {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
        ForEach(1...QuranIndex.juzCount, id: \.self) { n in
          Button { Haptics.impact(.light); nav.openMushaf(index.juzStartPage(n)) } label: {
            VStack(spacing: 2) {
              Text(t("quranBrowse.juzNumber", ["n": n])).font(.system(size: 18, weight: .bold)).monospacedDigit().foregroundStyle(look.accent)
              Text(t("quranBrowse.juz")).font(.system(size: 11)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity, minHeight: 64)
              .background(look.quranCard, in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(look.quranLine, lineWidth: 1))
          }.buttonStyle(PressableStyle())
        }
      }.padding(.horizontal, 16).padding(.bottom, 24)
    }.scrollIndicators(.hidden)
  }

  // MARK: Sayfa

  private var pageTab: some View {
    let numbers = pageQuery.isEmpty ? Array(1...QuranIndex.pageCount) : (1...QuranIndex.pageCount).filter { String($0).contains(pageQuery) }
    return VStack(spacing: 10) {
      HStack(spacing: 7) {
        Ionicon("search", size: 17, color: look.muted)
        TextField(t("quranBrowse.pageSearch"), text: $pageQuery).font(.system(size: 14)).foregroundStyle(look.ink).tint(look.accent)
          .keyboardType(.numberPad)
          .onChange(of: pageQuery) { _, v in pageQuery = String(v.filter(\.isNumber).prefix(3)) }
        if !pageQuery.isEmpty {
          Button { Haptics.impact(.light); pageQuery = "" } label: { Ionicon("close-circle", size: 17, color: look.muted) }
            .buttonStyle(PressableStyle()).accessibilityLabel(t("quran.clearSearch"))
        }
      }.padding(.horizontal, 12.25).frame(height: 38.5).background(look.quranCard, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1)).padding(.horizontal, 16)
      ScrollView {
        if numbers.isEmpty {
          QuranEmptyView(icon: "search-outline", title: t("quranBrowse.pageNone"), learn: true)
        } else {
          LazyVStack(spacing: 0) {
            ForEach(Array(numbers.enumerated()), id: \.element) { i, n in
              if i > 0 { Rectangle().fill(look.quranLine).frame(height: 1).padding(.leading, 14) }
              pageRow(n)
            }
          }.background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
      }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
    }
  }

  private func pageRow(_ n: Int) -> some View {
    let range = index.range(page: n)
    let juz = index.juz(ofPage: n)
    let subtitle: String
    if let range, !surahs.isEmpty {
      subtitle = range.start.surah == range.end.surah
        ? t("quranBrowse.pageMeta", ["name": name(range.start.surah), "juz": juz, "from": range.start.verse, "to": range.end.verse])
        : t("quranBrowse.pageMetaMulti", ["from": name(range.start.surah), "to": name(range.end.surah), "juz": juz])
    } else { subtitle = "" }
    return Button { Haptics.impact(.light); nav.openMushaf(n) } label: {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text(t("quranBrowse.pageTitle", ["n": n])).font(.system(size: 15, weight: .medium)).foregroundStyle(look.ink).tabularNumbers()
          Text(subtitle).font(.system(size: 12)).foregroundStyle(look.muted).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Text(range.flatMap { surah($0.start.surah)?.name_arabic } ?? "").font(.system(size: 17)).foregroundStyle(look.accent).lineLimit(1)
      }.padding(.horizontal, 14).padding(.vertical, 10).contentShape(.rect)
    }.buttonStyle(PressableStyle(pressedOpacity: 0.6))
  }

  // MARK: Hızlı Git

  private var goTab: some View {
    let count = QuranIndex.verseCounts[goSurah - 1]
    return ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text(t("quranBrowse.goHint")).font(.system(size: 14)).foregroundStyle(look.muted)
        HStack(spacing: 10) {
          Button { Haptics.impact(.light); surahSheet = true } label: { menuCapsule(t("quranBrowse.surah"), name(goSurah)) }
            .buttonStyle(PressableStyle()).frame(maxWidth: .infinity)
            .appOptionSheet(isPresented: $surahSheet, title: t("quranBrowse.surah"),
                            options: (1...114).map { AppOption(id: $0, title: "\($0). \(name($0))") }, selected: goSurah) { setSurah($0) }
          Button { Haptics.impact(.light); pageSheet = true } label: { menuCapsule(t("quranBrowse.page"), t("quranBrowse.pageTitle", ["n": goPage])) }
            .buttonStyle(PressableStyle()).frame(maxWidth: .infinity)
            .appOptionSheet(isPresented: $pageSheet, title: t("quranBrowse.page"),
                            options: (1...QuranIndex.pageCount).map { AppOption(id: $0, title: t("quranBrowse.pageTitle", ["n": $0])) }, selected: goPage) { setPage($0) }
        }
        HStack(spacing: 18) {
          stepButton(dirIcon("chevron-back"), enabled: goVerse > 1, label: t("quranBrowse.prevVerse")) { setVerse(goVerse - 1) }
          Text(t("quranBrowse.verseTitle", ["n": goVerse])).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink).tabularNumbers()
            .frame(minWidth: 110)
          stepButton(dirIcon("chevron-forward"), enabled: goVerse < count, label: t("quranBrowse.nextVerse")) { setVerse(goVerse + 1) }
        }.frame(maxWidth: .infinity)
        previewCard
      }.padding(.horizontal, 16).padding(.bottom, 24)
    }.scrollIndicators(.hidden)
      .safeAreaInset(edge: .bottom) { goBar.padding(.horizontal, 16).padding(.bottom, 8) }
      .task(id: "\(goSurah):\(goVerse)-\(Localizer.shared.language.rawValue)") {
        goLoading = true
        let result = await QuranService.verse(surahId: goSurah, verseNumber: goVerse)
        if Task.isCancelled { return }
        goText = result
        goLoading = false
      }
  }

  private func menuCapsule(_ caption: String, _ value: String) -> some View {
    HStack(spacing: 6) {
      VStack(alignment: .leading, spacing: 1) {
        Text(caption).font(.system(size: 11)).foregroundStyle(look.muted)
        Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.7)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Ionicon("chevron-down", size: 14, color: look.muted)
    }.padding(.horizontal, 16).frame(height: 52).background(look.quranCard, in: .capsule).overlay(Capsule().stroke(look.quranLine, lineWidth: 1))
  }

  private func stepButton(_ icon: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Ionicon(icon, size: 20, color: enabled ? look.accent : look.muted).frame(width: 44, height: 44)
        .background(enabled ? look.accentSoft : look.fill, in: .circle)
    }.buttonStyle(PressableStyle()).disabled(!enabled).accessibilityLabel(label)
  }

  private var previewCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(name(goSurah)) \(goSurah):\(goVerse)").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.accent).tabularNumbers()
      if goLoading || goText == nil {
        if goLoading {
          ForEach(0..<3, id: \.self) { i in RoundedRectangle(cornerRadius: 6).fill(look.fill).frame(height: 16).frame(maxWidth: i == 2 ? 140 : .infinity, alignment: .leading) }
        } else {
          Text(t("quranBrowse.previewFailed")).font(.system(size: 14)).foregroundStyle(look.muted)
        }
      } else if let verse = goText {
        Text(QuranFont.text(verse.verse_simplified)).font(.custom(QuranFont.name, size: 24)).lineSpacing(14).foregroundStyle(look.ink)
          .frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .rightToLeft)
        Rectangle().fill(look.quranLine).frame(height: 1)
        Text(verse.translation.text).font(.system(size: 15)).lineSpacing(5).foregroundStyle(look.muted)
      }
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
  }

  private var goBar: some View {
    HStack(spacing: 6) {
      goButton("book-outline", t("quranBrowse.openMeal")) { openSurah(goSurah, verse: goVerse) }
      goButton("albums-outline", t("quranBrowse.openMushaf")) { Haptics.impact(.light); nav.openMushaf(goPage) }
      goButton(audio.state == .playing ? "pause" : "play", t("quranBrowse.listen"), filled: true) { listen() }
    }.padding(6).background(look.quranCard, in: .capsule).overlay(Capsule().stroke(look.quranLine, lineWidth: 1))
  }

  private func goButton(_ icon: String, _ title: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.medium); action() } label: {
      HStack(spacing: 5) {
        Ionicon(icon, size: 15, color: filled ? look.onAccent : look.accent)
        Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(filled ? look.onAccent : look.ink).lineLimit(1).minimumScaleFactor(0.7)
      }.frame(maxWidth: .infinity).frame(height: 42)
        .background(filled ? look.accent : look.chip, in: .capsule)
    }.buttonStyle(PressableStyle())
  }

  private func listen() {
    if audio.state == .playing || audio.state == .loading { audio.stop(); return }
    guard let verse = goText else { return }
    audio.configure([verse])
    audio.play(index: 0)
  }
  private func setSurah(_ id: Int) {
    audio.stop()
    goSurah = id; goVerse = 1; goPage = index.page(of: id, 1)
  }
  private func setPage(_ page: Int) {
    audio.stop()
    let start = index.pageStart(page)
    goPage = page; goSurah = start.surah; goVerse = start.verse
  }
  private func setVerse(_ verse: Int) {
    audio.stop()
    goVerse = min(QuranIndex.verseCounts[goSurah - 1], max(1, verse))
    goPage = index.page(of: goSurah, goVerse)
  }
}
