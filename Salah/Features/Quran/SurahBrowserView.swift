import SwiftUI

enum QuranBrowseTab: Int, Hashable, CaseIterable { case surah, juz, page, go }

enum QuranRoute: Hashable {
  case surah(Int, Int?)
  case hifz
  case browse(QuranBrowseTab)
  case settings
  case notes
  case bookmarks
  case hatim
}
@Observable
final class QuranNavigation {
  static let shared = QuranNavigation()
  struct Page: Identifiable { var id: Int }
  var path: [QuranRoute] = []
  var mushaf: Page?
  func openMushaf(_ page: Int) { mushaf = .init(id: min(QuranIndex.pageCount, max(1, page))) }
}

/// Kur'an sekmesinin kökü: kaldığın yer kartları, gezgin kutuları, sık okunan sureler.
struct SurahBrowserView: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  @Bindable private var nav = QuranNavigation.shared
  @State private var surahs: [Surah] = []
  @State private var loading = true
  @State private var query = ""
  @State private var debugOpened = false
  @State private var editing = false
  @State private var picking = false

  private var store: QuranReadingStore { .shared }
  private var index: QuranIndex { .shared }

  var body: some View {
    NavigationStack(path: $nav.path) {
      VStack(spacing: 0) {
        StandardHeader(title: t("quran.title"), showBackButton: false, learn: true) {
          HStack(spacing: 7) {
            roundButton("bookmark-outline", label: t("quranBookmarks.title")) { nav.path.append(.bookmarks) }.tourAnchor("quran.marks")
            roundButton("document-text-outline", label: t("quranNotes.title")) { nav.path.append(.notes) }
            ProfileButton(learn: true)
          }
        }
        QuranSearchField(text: $query, placeholder: t("quran.search"), clearLabel: t("quran.clearSearch"), learn: true)
          .tourAnchor("quran.search")
          .padding(.horizontal, 14).padding(.top, 10.5).padding(.bottom, 7)
        ScrollViewReader { proxy in
          ScrollView {
            VStack(spacing: 14) {
              if !query.isEmpty { searchResults } else if loading { skeleton } else { content }
            }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
          }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).tourScroll(proxy, top: nil)
        }
      }
      .learnBackground().toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: QuranRoute.self) { route in
        switch route {
        case .surah(let id, let focus): SurahDetailView(surahID: id, focusVerse: focus)
        case .hifz: HifzView()
        case .browse(let tab): QuranBrowseView(initialTab: tab)
        case .settings: QuranSettingsView()
        case .notes: QuranNotesView()
        case .bookmarks: QuranBookmarksView()
        case .hatim: HatimPlanView()
        }
      }
      .task { await load(); openDebug() }
      .sheet(isPresented: $picking) {
        SurahPickerSheet(title: t("quranHome.addTitle"), learn: true) { id in
          if !store.favoriteSurahs.contains(id) && store.favoriteSurahs.count < QuranReadingStore.favoriteLimit {
            store.setFavorites(store.favoriteSurahs + [id])
          }
        }.environment(\.tokens, tokens)
      }
      // Sekmeye ilk girişte bir kez (misafir dahil).
      .task(id: TourStore.shared.replayNonce) {
        let tour: Tour = TourStore.shared.isDone("quran") ? .quranNew : .quran
        await TourStore.shared.startIfNeeded(tour) {
          !loading && !picking && query.isEmpty && nav.path.isEmpty && nav.mushaf == nil && TourStore.shared.anchors["quran.search"] != nil
        }
      }
    }
    .fullScreenCover(item: $nav.mushaf) { page in
      MushafReaderView(initialPage: page.id).environment(\.tokens, tokens)
    }
    .onChange(of: nav.path) {
      if nav.path.isEmpty { QuranAudioPlayer.shared.stop() }
    }
  }

  private func roundButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Ionicon(icon, size: 18, color: look.muted).frame(width: 35, height: 35)
        .background(look.quranCard, in: .circle).overlay(Circle().stroke(look.quranLine, lineWidth: 1))
    }.buttonStyle(PressableStyle()).accessibilityLabel(label)
  }

  // MARK: İçerik

  @ViewBuilder
  private var content: some View {
    continueCards
    boxes
    if AppControlStore.shared.isOn("hifz") {
      HifzEntryCard(onOpen: { nav.path.append(.hifz) }, learn: true).tourAnchor("quran.hifz")
    }
    favorites
  }

  private var skeleton: some View {
    VStack(spacing: 14) {
      HStack(spacing: 10.5) {
        RoundedRectangle(cornerRadius: 24).fill(look.fill).frame(height: 196)
        RoundedRectangle(cornerRadius: 24).fill(look.fill).frame(height: 196)
      }
      HStack(spacing: 10.5) {
        ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 21).fill(look.fill).frame(height: 82) }
      }
    }
  }

  private func surah(_ id: Int) -> Surah? { surahs.first { $0.id == id } }

  private var continueCards: some View {
    HStack(spacing: 10.5) {
      mushafCard
      mealCard
    }
  }

  private var mushafCard: some View {
    let page = store.mushafMark?.page ?? store.mushafPage ?? 1
    let started = store.mushafMark != nil || store.mushafPage != nil
    let start = index.pageStart(page)
    let name = surah(start.surah).map { surahName($0) } ?? ""
    let background = look.quranHero
    return Button { Haptics.impact(.light); nav.openMushaf(page) } label: {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 4) {
          Text(t("mushaf.title")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.goldLight)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          LearnLottie(name: "learn_entry_quran", onDark: true)
            .frame(width: 46, height: 46).accessibilityHidden(true)
        }
        Text(name).font(.system(size: 20, weight: .bold)).foregroundStyle(look.heroInk).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading).padding(.top, 3)
        progressBar(Double(page) / Double(QuranIndex.pageCount), fill: look.goldLight, track: look.heroInk.opacity(0.2)).padding(.top, 9)
        Text(t("quranHome.mushafLine", ["surah": "\(t("quranBrowse.surah")) \(start.surah)", "juz": index.juz(ofPage: page), "page": page]))
          .font(.system(size: 12)).foregroundStyle(look.heroInk.opacity(0.78)).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 8)
        Spacer(minLength: 10)
        capsuleLabel(t(started ? "quranHome.continue" : "quranHome.start"), fill: look.goldLight, text: look.quranHero)
      }
      .padding(14).frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
      .background(background, in: .rect(cornerRadius: 24))
    }.buttonStyle(PressableStyle()).tourAnchor("quran.mushaf")
  }

  private var mealCard: some View {
    let last = store.lastRead
    let id = last?.surahId ?? 1
    let verse = last?.verseNumber ?? 1
    let info = surah(id)
    let name = info.map { surahName($0) } ?? last?.surahName ?? ""
    let count = max(1, info?.verse_count ?? QuranIndex.verseCounts[id - 1])
    let background = look.quranCard
    return Button { Haptics.impact(.light); open(id, verse: verse) } label: {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 4) {
          Text(t("quranHome.mealRead")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.accent)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          LearnLottie(name: "learn_entry_translation", onDark: false)
            .frame(width: 46, height: 46).accessibilityHidden(true)
        }
        Text(name).font(.system(size: 20, weight: .bold)).foregroundStyle(look.ink).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading).padding(.top, 3)
        progressBar(Double(verse) / Double(count), fill: look.gold, track: look.ink.opacity(0.12)).padding(.top, 9)
        Text(t("quranHome.mealLine", ["surah": "\(t("quranBrowse.surah")) \(id)", "juz": index.juz(of: id, verse), "verse": verse]))
          .font(.system(size: 12)).foregroundStyle(look.muted).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 8)
        Spacer(minLength: 10)
        capsuleLabel(t(last == nil ? "quranHome.start" : "quranHome.continue"), fill: look.accent, text: look.onAccent)
      }
      .padding(14).frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
      .background(background, in: .rect(cornerRadius: 24)).overlay(RoundedRectangle(cornerRadius: 24).stroke(look.quranLine, lineWidth: 1))
    }.buttonStyle(PressableStyle()).tourAnchor("quran.continue")
  }

  private func progressBar(_ value: Double, fill: Color, track: Color) -> some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(track)
        Capsule().fill(fill).frame(width: g.size.width * min(1, max(0.02, value)))
      }
    }.frame(height: 4).environment(\.layoutDirection, Localizer.shared.layoutDirection)
  }

  private func capsuleLabel(_ title: String, fill: Color, text: Color) -> some View {
    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(text).lineLimit(1).minimumScaleFactor(0.8)
      .frame(maxWidth: .infinity).frame(height: 34).background(fill, in: .capsule)
  }

  private var boxes: some View {
    HStack(spacing: 10.5) {
      box("list-outline", t("quranHome.surahs")) { Haptics.impact(.light); nav.path.append(.browse(.surah)) }.tourAnchor("quran.list")
      box("layers-outline", t("quranHome.juzs")) { Haptics.impact(.light); nav.path.append(.browse(.juz)) }
      box("navigate-outline", t("quranHome.quickGo")) { Haptics.impact(.light); nav.path.append(.browse(.go)) }
      if AppControlStore.shared.isOn("hatim_plan") {
        box("ribbon-outline", t("quranHome.hatim")) { Haptics.impact(.light); nav.path.append(.hatim) }
      } else {
        box("albums-outline", t("quranHome.pages")) { Haptics.impact(.light); nav.path.append(.browse(.page)) }
      }
    }
  }

  private func box(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 8) {
        Ionicon(icon, size: 25, color: look.accent, detail: look.gold)
        Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.7)
      }.frame(maxWidth: .infinity, minHeight: 82).padding(.horizontal, 4)
        .background(look.quranCard, in: .rect(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
    }.buttonStyle(PressableStyle())
  }

  // MARK: Sık okunan sureler

  private var favorites: some View {
    let list = store.favoriteSurahs
    return VStack(alignment: .leading, spacing: 10.5) {
      HStack {
        Text(t("quranHome.favorites")).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink)
        Spacer()
        Button { Haptics.impact(.light); editing.toggle() } label: {
          Ionicon(editing ? "checkmark" : "options-outline", size: 18, color: editing ? look.accent : look.muted).frame(width: 35, height: 35)
            .background(editing ? look.accentSoft : look.quranCard, in: .circle).overlay(Circle().stroke(editing ? look.accent : look.quranLine, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranHome.editFavorites"))
      }
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10.5), GridItem(.flexible())], spacing: 10.5) {
        ForEach(0..<QuranReadingStore.favoriteLimit, id: \.self) { slot in
          if slot < list.count { favoriteBox(list[slot]) } else { addBox }
        }
      }
    }
  }

  private func favoriteBox(_ id: Int) -> some View {
    let info = surah(id)
    return ZStack(alignment: .topTrailing) {
      Button { Haptics.impact(.light); open(id) } label: {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            Text(info.map { surahName($0) } ?? "\(id)").font(.system(size: 14, weight: .semibold)).foregroundStyle(look.ink).lineLimit(1).minimumScaleFactor(0.75)
            Text(t("quran.verseCount", ["count": info?.verse_count ?? QuranIndex.verseCounts[id - 1]])).font(.system(size: 12)).foregroundStyle(look.muted)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(info?.name_arabic ?? "").font(.system(size: 16)).foregroundStyle(look.accent).lineLimit(1)
        }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 62)
          .background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
      }.buttonStyle(PressableStyle()).disabled(editing)
      if editing {
        Button {
          Haptics.impact(.light)
          store.setFavorites(store.favoriteSurahs.filter { $0 != id })
        } label: {
          Ionicon("close", size: 12, color: .white).frame(width: 22, height: 22).background(tokens.danger, in: .circle)
        }.buttonStyle(PressableStyle()).offset(x: 5, y: -5).accessibilityLabel(t("quranHome.removeFavorite"))
      }
    }
  }

  private var addBox: some View {
    Button { Haptics.impact(.light); picking = true } label: {
      HStack(spacing: 6) {
        Ionicon("add", size: 18, color: look.muted)
        Text(t("quranHome.add")).font(.system(size: 14, weight: .medium)).foregroundStyle(look.muted)
      }.frame(maxWidth: .infinity, minHeight: 62)
        .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .contentShape(.rect)
    }.buttonStyle(PressableStyle()).disabled(editing).opacity(editing ? 0.4 : 1)
  }

  // MARK: Arama

  @ViewBuilder
  private var searchResults: some View {
    let filtered = QuranSearch.surahs(surahs, query: query)
    let ref = QuranSearch.reference(query)
    VStack(spacing: 0) {
      if let ref, let info = surah(ref.surah) {
        Button { open(ref.surah, verse: ref.verse) } label: {
          HStack(spacing: 10.5) {
            Ionicon("arrow-forward-circle-outline", size: 22, color: look.accent)
            Text(t("quranHome.goTo", ["name": surahName(info), "verse": ref.verse])).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accent)
              .frame(maxWidth: .infinity, alignment: .leading)
            Ionicon(dirIcon("chevron-forward"), size: 16, color: look.muted)
          }.padding(.horizontal, 14).padding(.vertical, 13).contentShape(.rect)
        }.buttonStyle(PressableStyle(pressedOpacity: 0.6))
        if !filtered.isEmpty { Rectangle().fill(look.quranLine).frame(height: 1) }
      }
      ForEach(Array(filtered.enumerated()), id: \.element.id) { i, s in
        if i > 0 { Rectangle().fill(look.quranLine).frame(height: 1).padding(.leading, 58) }
        QuranSurahRow(surah: s, index: index, action: { open(s.id) }, learn: true)
      }
    }.background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
      .opacity(filtered.isEmpty && ref == nil ? 0 : 1)
    if filtered.isEmpty && ref == nil {
      QuranEmptyView(icon: "search-outline", title: t("quran.notFound"), message: t("quran.notFoundHint"), learn: true)
      if surahs.isEmpty { AppButton(title: t("common.retry"), variant: .secondary) { Task { await load() } } }
    }
  }

  private func open(_ id: Int, verse: Int? = nil) { Haptics.impact(.light); nav.path.append(.surah(id, verse)) }
  private func load() async { loading = true; surahs = await QuranService.surahs(); loading = false }
  private func openDebug() {
    guard !debugOpened, let mode = DebugLaunch.quran else { return }
    debugOpened = true
    #if DEBUG
    QuranDebugSeed.apply(mode)
    #endif
    if ["detail", "flow", "verse", "share"].contains(mode) { nav.path = [.surah(1, nil)] }
    if mode == "mushaf" || mode == "mushafLive" || mode == "fold" { nav.mushaf = .init(id: DebugLaunch.mushafPage ?? 1) }
    if mode == "hifz" { nav.path = [.hifz] }
    switch mode {
    case "browse-surah": nav.path = [.browse(.surah)]
    case "browse-juz": nav.path = [.browse(.juz)]
    case "browse-page": nav.path = [.browse(.page)]
    case "browse-go": nav.path = [.browse(.go)]
    case "settings": nav.path = [.settings]
    case "notes": nav.path = [.notes]
    case "bookmarks": nav.path = [.bookmarks]
    default: break
    }
  }
}

struct QuranSearchField: View {
  @Environment(\.tokens) private var tokens
  @Binding var text: String
  var placeholder: String
  var clearLabel: String
  var learn = false
  var body: some View {
    let look = tokens.learn
    HStack(spacing: 7) {
      Ionicon("search", size: 17, color: learn ? look.muted : tokens.inkSubtle)
      TextField(placeholder, text: $text).font(.system(size: 14)).foregroundStyle(learn ? look.ink : tokens.textPrimary).tint(learn ? look.accent : tokens.accent)
        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
      if !text.isEmpty {
        Button { Haptics.impact(.light); text = "" } label: { Ionicon("close-circle", size: 17, color: learn ? look.muted : tokens.inkSubtle) }
          .buttonStyle(PressableStyle()).accessibilityLabel(clearLabel)
      }
    }.padding(.horizontal, 12.25).frame(height: 38.5).background(learn ? look.quranCard : tokens.surface, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
  }
}

struct QuranEmptyView: View {
  @Environment(\.tokens) private var tokens
  var icon: String
  var title: String
  var message: String = ""
  var learn = false
  var body: some View {
    let look = tokens.learn
    VStack(spacing: 8) {
      Ionicon(icon, size: 32, color: learn ? look.muted : tokens.inkSubtle)
      Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(learn ? look.ink : tokens.textPrimary)
      if !message.isEmpty { Text(message).font(.system(size: 14)).foregroundStyle(learn ? look.muted : tokens.textSecondary).multilineTextAlignment(.center) }
    }.frame(maxWidth: .infinity).padding(.vertical, 32)
  }
}
