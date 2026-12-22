import SwiftUI

/// Ayet seçimi (not düzenleyici sheet'i için).
struct QuranVerseRef: Identifiable, Hashable {
  var surah: Int
  var verse: Int
  var id: String { "\(surah):\(verse)" }
}

private func quranDate(_ ms: Double) -> String {
  Date(timeIntervalSince1970: ms / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Localizer.shared.locale))
}

/// Notlar ve işaretler için ortak satır: sure adı + ayet, ek metin, tarih.
private struct QuranMarkRow: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  let surah: Int
  let verse: Int
  let surahTitle: String
  /// Not metni; yoksa ayetin meali yüklenir.
  var note: String?
  var noteLines = 2
  let date: Double
  let action: () -> Void
  @State private var snippet: String?

  var body: some View {
    let text = note ?? snippet
    Button(action: action) {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text(t("quranBookmarks.rowTitle", ["name": surahTitle, "verse": verse])).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.accent).lineLimit(1)
          Spacer()
          Text(quranDate(date)).font(.system(size: 12)).foregroundStyle(look.muted).tabularNumbers()
        }
        if let text, !text.isEmpty {
          Text(text).font(.system(size: 14)).foregroundStyle(note == nil ? look.muted : look.ink).lineLimit(noteLines).multilineTextAlignment(.leading)
        }
      }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(look.quranCard, in: .rect(cornerRadius: 21)).overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
    }.buttonStyle(PressableStyle())
      .task(id: "\(surah):\(verse)-\(Localizer.shared.language.rawValue)") {
        guard note == nil else { return }
        snippet = await QuranService.verse(surahId: surah, verseNumber: verse)?.translation.text
      }
  }
}

struct QuranBookmarksView: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  @Bindable private var nav = QuranNavigation.shared
  @State private var surahs: [Surah] = []
  @State private var newestFirst = true
  @State private var sortSheet = false
  @State private var optionsFor: QuranBookmarkStore.Bookmark?

  var body: some View {
    let store = QuranBookmarkStore.shared
    let mark = QuranReadingStore.shared.mushafMark
    let items = store.items.sorted {
      newestFirst ? $0.createdAt > $1.createdAt : ($0.surah, $0.verse) < ($1.surah, $1.verse)
    }
    VStack(spacing: 0) {
      StandardHeader(title: t("quranBookmarks.title"), learn: true) {
        Button { Haptics.impact(.light); sortSheet = true } label: {
          Ionicon("swap-vertical-outline", size: 18, color: look.muted).frame(width: 35, height: 35)
            .background(look.quranCard, in: .circle).overlay(Circle().stroke(look.quranLine, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranBookmarks.sort"))
          .appOptionSheet(isPresented: $sortSheet, title: t("quranBookmarks.sort"), options: [
            AppOption(id: true, title: t("quranBookmarks.sortNewest")),
            AppOption(id: false, title: t("quranBookmarks.sortMushaf")),
          ], selected: newestFirst) { newestFirst = $0 }
      }
      if items.isEmpty && mark == nil {
        QuranEmptyView(icon: "bookmark-outline", title: t("quranBookmarks.empty"), message: t("quranBookmarks.emptyHint"), learn: true).padding(.horizontal, 32).frame(maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 10) {
            if let mark {
              Button { Haptics.impact(.light); nav.openMushaf(mark.page) } label: {
                HStack(spacing: 10) {
                  Ionicon("bookmark", size: 20, color: look.gold)
                  Text(t("quranBookmarks.mushafMark", ["page": mark.page, "line": mark.line + 1])).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                  Ionicon(dirIcon("chevron-forward"), size: 16, color: look.muted)
                }.padding(14).background(look.accentSoft, in: .rect(cornerRadius: 21))
                  .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
              }.buttonStyle(PressableStyle())
            }
            ForEach(items) { item in
              QuranMarkRow(surah: item.surah, verse: item.verse, surahTitle: title(item.surah), date: item.createdAt) {
                // Uzun basış menüyü açtıysa parmak kalkınca sureye gidilmesin.
                guard optionsFor == nil else { return }
                Haptics.impact(.light); nav.path.append(.surah(item.surah, item.verse))
              }.simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                Haptics.impact(.medium)
                optionsFor = item
              })
            }
          }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
        }.scrollIndicators(.hidden)
      }
    }
    .learnBackground().toolbar(.hidden, for: .navigationBar)
    .task { surahs = await QuranService.surahs() }
    .appOptionSheet(
      isPresented: Binding(get: { optionsFor != nil }, set: { if !$0 { optionsFor = nil } }),
      title: optionsFor.map { t("quranBookmarks.rowTitle", ["name": title($0.surah), "verse": $0.verse]) },
      options: [AppOption(id: "remove", title: t("quranBookmarks.remove"), icon: "trash-outline", destructive: true)]
    ) { _ in if let item = optionsFor { confirmRemove(item) } }
  }

  private func title(_ id: Int) -> String { surahs.first { $0.id == id }.map { surahName($0) } ?? "\(id)" }
  private func confirmRemove(_ item: QuranBookmarkStore.Bookmark) {
    AppAlert.confirm(t("quranBookmarks.remove"), t("quranBookmarks.removeMessage", ["name": title(item.surah), "verse": item.verse]),
      confirmText: t("quranBookmarks.remove"), destructive: true) { QuranBookmarkStore.shared.remove(item.surah, item.verse) }
  }
}

struct QuranNotesView: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  @State private var surahs: [Surah] = []
  @State private var newestFirst = true
  @State private var sortSheet = false
  @State private var editing: QuranVerseRef?

  var body: some View {
    let items = QuranNoteStore.shared.items.sorted {
      newestFirst ? $0.updatedAt > $1.updatedAt : ($0.surah, $0.verse) < ($1.surah, $1.verse)
    }
    VStack(spacing: 0) {
      StandardHeader(title: t("quranNotes.title"), learn: true) {
        Button { Haptics.impact(.light); sortSheet = true } label: {
          Ionicon("swap-vertical-outline", size: 18, color: look.muted).frame(width: 35, height: 35)
            .background(look.quranCard, in: .circle).overlay(Circle().stroke(look.quranLine, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranBookmarks.sort"))
          .appOptionSheet(isPresented: $sortSheet, title: t("quranBookmarks.sort"), options: [
            AppOption(id: true, title: t("quranBookmarks.sortNewest")),
            AppOption(id: false, title: t("quranBookmarks.sortMushaf")),
          ], selected: newestFirst) { newestFirst = $0 }
      }
      if items.isEmpty {
        QuranEmptyView(icon: "document-text-outline", title: t("quranNotes.empty"), message: t("quranNotes.emptyHint"), learn: true).padding(.horizontal, 32).frame(maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(items) { item in
              QuranMarkRow(surah: item.surah, verse: item.verse, surahTitle: title(item.surah), note: item.text, noteLines: 3, date: item.updatedAt) {
                Haptics.impact(.light); editing = .init(surah: item.surah, verse: item.verse)
              }
            }
          }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
        }.scrollIndicators(.hidden)
      }
    }
    .learnBackground().toolbar(.hidden, for: .navigationBar)
    .task { surahs = await QuranService.surahs() }
    .sheet(item: $editing) { ref in
      QuranNoteEditor(surah: ref.surah, verse: ref.verse, surahTitle: title(ref.surah), learn: true).environment(\.tokens, tokens)
    }
  }

  private func title(_ id: Int) -> String { surahs.first { $0.id == id }.map { surahName($0) } ?? "\(id)" }
}

/// Not düzenleyici: ayet başına bir not; boş metinle kaydetmek notu siler.
struct QuranNoteEditor: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let surah: Int
  let verse: Int
  let surahTitle: String
  var learn = false
  @State private var text = ""

  var body: some View {
    let look = tokens.learn
    let existing = QuranNoteStore.shared.has(surah, verse)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(t("quranNotes.editorTitle", ["name": surahTitle, "verse": verse])).font(.system(size: 17, weight: .semibold)).foregroundStyle(learn ? look.ink : tokens.textPrimary)
        Spacer()
        Button { Haptics.impact(.light); dismiss() } label: {
          Ionicon("close", size: 20, color: learn ? look.muted : tokens.inkMuted).frame(width: 35, height: 35).background(learn ? look.quranCard : tokens.surface, in: .circle)
            .overlay(Circle().stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
      }
      AppTextArea(text: $text, placeholder: t("quranNotes.placeholder"), minHeight: 140, autofocus: QuranNoteStore.shared.note(surah, verse)?.text.isEmpty ?? true)
      AppButton(title: t("common.save")) {
        Haptics.impact(.medium)
        QuranNoteStore.shared.set(surah, verse, text: text)
        dismiss()
      }
      if existing {
        AppButton(title: t("quranNotes.delete"), variant: .danger) {
          Haptics.impact(.light)
          AppAlert.confirm(t("quranNotes.delete"), t("quranNotes.deleteMessage"), confirmText: t("quranNotes.delete"), destructive: true) {
            QuranNoteStore.shared.remove(surah, verse)
            dismiss()
          }
        }
      }
      Spacer(minLength: 0)
    }.padding(16).background { if learn { Color.clear.learnBackground() } else { tokens.canvas } }
      .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
      .onAppear { text = QuranNoteStore.shared.note(surah, verse)?.text ?? "" }
  }
}

// MARK: - Personal library

enum LibraryKind: String, CaseIterable {
  case playlists, collections, search
  var key: String { "quranLibrary." + rawValue }
  var icon: String {
    switch self {
    case .playlists: "play-outline"
    case .collections: "bookmark-outline"
    case .search: "search-outline"
    }
  }
}

struct LibraryRef: Codable, Hashable {
  var surah: Int
  var verse = 0
  func label(_ surahs: [Surah]) -> String {
    let name = surahs.first { $0.id == surah }.map { surahName($0) } ?? String(surah)
    return verse == 0 ? name : name + " · " + t("surah.nthVerse", ["n": verse])
  }
}

struct LibraryList: Codable, Identifiable {
  var name: String
  var refs: [LibraryRef]
  var id = UUID().uuidString

  mutating func toggle(_ ref: LibraryRef) {
    if let index = refs.firstIndex(of: ref) { refs.remove(at: index) }
    else { refs.append(ref) }
  }

  func queue() -> [Verse] {
    refs.flatMap { ref -> [Verse] in
      guard (1...114).contains(ref.surah) else { return [] }
      let offset = QuranIndex.verseCounts.prefix(ref.surah - 1).reduce(0, +)
      return (1...QuranIndex.verseCounts[ref.surah - 1]).map { number in
        Verse(id: offset + number, surah_id: ref.surah, verse_number: number, verse_simplified: "",
              page_number: nil, juz_number: nil, transcription: nil, translation: .init(text: ""))
      }
    }
  }
}

@Observable private final class LibraryShelves {
  static let shared = LibraryShelves()
  private var data: [String: [LibraryList]] = [:]
  func read(_ key: String) -> [LibraryList] {
    data[key] ?? (DebugLaunch.isIsolated ? [] : LocalStore.decode([LibraryList].self, key) ?? [])
  }
  func write(_ lists: [LibraryList], key: String) {
    data[key] = lists
    if !DebugLaunch.isIsolated { LocalStore.encode(lists, for: key) }
  }
}

struct LibraryShortcuts: View {
  @Environment(\.tokens) private var colors
  var body: some View {
    HStack(spacing: 0) {
      ForEach(LibraryKind.allCases, id: \.self) { kind in
        Button { QuranNavigation.shared.path.append(.library(kind)) } label: {
          VStack(spacing: 5) {
            Ionicon(kind.icon, size: 19, color: colors.accent)
            Text(t(kind.key)).font(.system(size: 12, weight: .semibold)).foregroundStyle(colors.textPrimary)
              .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
          }.frame(maxWidth: .infinity).padding(10).contentShape(Rectangle())
        }.buttonStyle(PressableStyle())
      }
    }.appPanel(colors)
  }
}

struct LibraryAction: View {
  @Environment(\.tokens) private var colors
  var icon: String
  var label: String
  var selected = false
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Ionicon(icon, size: 18, color: colors.accent)
        Text(label).font(.system(size: 14, weight: .semibold)).foregroundStyle(colors.textPrimary)
        Spacer()
        if selected { Ionicon("checkmark", size: 18, color: colors.accent) }
      }.padding(13).appPanel(colors)
    }.buttonStyle(PressableStyle())
  }
}

struct ComparisonCard: View {
  @Environment(\.tokens) private var colors
  var author: MealAuthor
  var verse: Verse
  @State private var text: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(author.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(colors.accent)
      Text(text ?? t("common.loading")).font(.system(size: 15)).lineSpacing(5).foregroundStyle(colors.textPrimary)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(14).appPanel(colors)
      .task(id: verse.id) {
        if verse.translation.author?.id == author.id { text = verse.translation.text }
        else {
          let result = await QuranService.translation(surah: verse.surah_id, verse: verse.verse_number, author: author.id)
          if !Task.isCancelled { text = result?.text ?? t("verse.loadFailed") }
        }
      }
  }
}

struct QuranLibraryView: View {
  var kind: LibraryKind
  @State private var surahs: [Surah] = []
  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t(kind.key), learn: true)
      if kind == .search { TranslationSearch(surahs: surahs) }
      else {
        ScrollView {
          VStack(spacing: 10) { LibraryLists(kind: kind, surahs: surahs) }.padding(16)
        }.scrollDismissesKeyboard(.interactively)
      }
    }.learnBackground().toolbar(.hidden, for: .navigationBar)
      .task(id: Localizer.shared.language) { surahs = await QuranService.surahs() }
  }
}

struct LibraryLists: View {
  @Environment(\.tokens) private var colors
  var kind: LibraryKind
  var surahs: [Surah]
  var target: LibraryRef?
  @State private var name = ""
  @State private var selected: String?
  @State private var picker = false
  private let storage = LibraryShelves.shared
  private let audio = QuranAudioPlayer.shared
  private var key: String { "quran.library.v1." + kind.rawValue + "." + (AuthStore.shared.user?.id ?? "guest") }
  private var lists: [LibraryList] { storage.read(key) }
  private var current: LibraryList? { lists.first { $0.id == selected } }

  private func change(_ item: LibraryList, _ edit: (inout LibraryList) -> Void) {
    var all = lists
    guard let i = all.firstIndex(where: { $0.id == item.id }) else { return }
    edit(&all[i])
    if audio.playlistID == item.id { audio.stop() }
    storage.write(all, key: key)
  }

  var body: some View {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if current != nil {
      LibraryAction(icon: "chevron-back-outline", label: t(kind.key)) { selected = nil; name = "" }
    }
    InputField(placeholder: t("quranLibrary.name"), text: $name, maxLength: 48)
      .onAppear {
        if kind == .playlists, selected == nil, let item = lists.first(where: { $0.id == audio.playlistID }) {
          selected = item.id
          name = item.name
        }
      }
    if current == nil || clean != current?.name {
      AppButton(title: t("common.save"), disabled: clean.isEmpty) {
        if let current { change(current) { $0.name = clean } }
        else {
          let item = LibraryList(name: clean, refs: [target].compactMap { $0 })
          storage.write([item] + lists, key: key)
          if target == nil { selected = item.id } else { name = "" }
        }
      }
    }
    if let current { details(current) }
    else {
      ForEach(lists) { item in
        LibraryAction(icon: target == nil ? kind.icon : "add-outline", label: item.name + " · " + String(item.refs.count),
                      selected: target.map { item.refs.contains($0) } ?? false) {
          if let target { change(item) { $0.toggle(target) } }
          else { selected = item.id; name = item.name }
        }
      }
      if kind == .collections && target == nil { hint }
    }
  }

  private var hint: some View { Text(t("quranLibrary.hint")).font(.subheadline).foregroundStyle(colors.textSecondary) }

  @ViewBuilder private func details(_ item: LibraryList) -> some View {
    if kind == .playlists {
      LibraryAction(icon: "add-outline", label: t("quranLibrary.add")) { picker = true }
        .sheet(isPresented: $picker) {
          SurahPickerSheet(title: t("quranLibrary.add"), learn: true, allowed: Set(1...114).subtracting(item.refs.map(\.surah))) { id in
            change(item) { $0.refs.append(LibraryRef(surah: id)) }
          }
        }
    } else if item.refs.isEmpty { hint }
    ForEach(item.refs, id: \.self) { ref in
      let active = audio.playlistID == item.id && audio.verses.indices.contains(audio.activeIndex) && audio.verses[audio.activeIndex].surah_id == ref.surah
      HStack {
        Button {
          if kind == .playlists {
            let queue = item.queue()
            guard let index = queue.firstIndex(where: { $0.surah_id == ref.surah }) else { return }
            audio.stop()
            audio.configure(queue, title: item.name)
            audio.repeatMode = .off
            audio.playlistID = item.id
            audio.play(index: index)
          } else { QuranNavigation.shared.path.append(.surah(ref.surah, ref.verse)) }
        } label: {
          HStack {
            Ionicon(kind == .playlists ? "play-outline" : "book-outline", size: 18, color: colors.accent)
            Text(ref.label(surahs)).font(.system(size: 15)).foregroundStyle(active ? colors.accent : colors.textPrimary)
            Spacer()
          }.padding(10).contentShape(Rectangle())
        }.buttonStyle(PressableStyle())
        if let i = item.refs.firstIndex(of: ref), i > 0 {
          CircleIconButton(icon: "chevron-up-outline", accessibilityLabel: t("quranLibrary.up")) {
            change(item) { $0.refs.swapAt(i, i - 1) }
          }
        }
        CircleIconButton(icon: "close", accessibilityLabel: t("common.delete")) { change(item) { $0.toggle(ref) } }
      }.padding(6).appPanel(colors)
    }
    LibraryAction(icon: "trash-outline", label: t("common.delete")) {
      AppAlert.confirm(t("common.delete"), item.name, confirmText: t("common.delete"), destructive: true) {
        if audio.playlistID == item.id { audio.stop() }
        storage.write(lists.filter { $0.id != item.id }, key: key)
        selected = nil
        name = ""
      }
    }
  }
}

private struct TranslationSearch: View {
  @Environment(\.tokens) private var colors
  var surahs: [Surah]
  @State private var query = ""
  @State private var filter: Int?
  @State private var picker = false
  private struct Hit: Identifiable, Sendable {
    let surah: Int
    let number: Int
    let text: String
    var id: Int { surah * 1000 + number }
  }
  @State private var extra: String?
  @State private var chapters: [Int: [String]]?
  @State private var results: [Hit]?
  private let downloads = QuranDownloads.shared

  var body: some View {
    let count = chapters?.count ?? 0
    let version = chapters?.count ?? -1
    let lang = Localizer.shared.language.rawValue
    let busy = downloads.textProgress != nil
    let slug = lang == "tr" ? extra : nil
    let edition = slug ?? lang
    VStack(spacing: 10) {
      AppSearchField(text: $query, placeholder: t("quranLibrary.search"), clearLabel: t("quran.clearSearch"))
      if QuranService.authors.count > 1 {
        ScrollView(.horizontal) {
          HStack(spacing: 6) {
            ForEach(QuranService.authors) { author in
              let value = author.id == "diyanet" ? nil : author.id
              Chip(title: author.short, selected: value == slug) {
                if extra != value { chapters = nil; results = nil; extra = value; filter = nil }
              }
            }
          }
        }.scrollIndicators(.hidden)
      }
      if count > 0 {
        LibraryAction(icon: "book-outline", label: filter.map { LibraryRef(surah: $0).label(surahs) } ?? t("quranLibrary.all"), selected: filter != nil) {
          if filter != nil { filter = nil } else { picker = true }
        }
      }
      Text(t("quranLibrary.ready") + " · \(count)/114").font(.subheadline).foregroundStyle(colors.textSecondary)
      if let progress = downloads.textProgress {
        LibraryAction(icon: "close", label: t("common.cancel") + " · " + String(Int(progress * 100)) + "%") { downloads.cancelText() }
      } else if chapters != nil && count < 114 {
        AppButton(title: t("quranOffline.textDownload")) { downloads.downloadAllText(extra: slug) }
      }
      if chapters == nil || (!query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && results == nil) {
        AppSpinner(color: colors.accent)
      }
      if count > 0 && results?.isEmpty == true { Text(t("quranLibrary.empty")).foregroundStyle(colors.textSecondary) }
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(results ?? []) { verse in
            Button { QuranNavigation.shared.path.append(.surah(verse.surah, verse.number)) } label: {
              VStack(alignment: .leading, spacing: 6) {
                Text(LibraryRef(surah: verse.surah, verse: verse.number).label(surahs)).font(.subheadline.bold()).foregroundStyle(colors.accent)
                Text(verse.text).font(.system(size: 15)).lineSpacing(5).foregroundStyle(colors.textPrimary)
              }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading).padding(14).appPanel(colors)
            }.buttonStyle(PressableStyle())
          }
        }
      }.scrollDismissesKeyboard(.interactively).id("\(query)|\(filter ?? 0)")
    }.padding(16)
      .sheet(isPresented: $picker) {
        SurahPickerSheet(title: t("quranLibrary.all"), learn: true, allowed: Set((chapters ?? [:]).keys)) { filter = $0 }
      }
      .task(id: "\(edition)|\(busy)") {
        #if DEBUG
        if DebugLaunch.quran != nil, slug == nil {
          chapters = Dictionary(uniqueKeysWithValues: (1...114).compactMap { id -> (Int, [String])? in
            let rows = QuranPreview.verses(surahID: id)
            return rows.isEmpty ? nil : (id, rows.map { $0.translation.text })
          })
          return
        }
        #endif
        let loaded = await Task.detached(priority: .userInitiated) {
          var map = [Int: [String]]()
          for id in 1...114 {
            let key = slug.map { QuranService.extraKey(id, $0) } ?? QuranEndpoints.surahCacheKey(id, lang: lang)
            guard let raw = await MainActor.run(body: { LocalStore.string(key) }) else { continue }
            if slug != nil {
              map[id] = try? JSONDecoder().decode([String].self, from: Data(raw.utf8))
              continue
            }
            if let rows = try? JSONDecoder().decode([Verse].self, from: Data(raw.utf8)), !rows.isEmpty { map[id] = rows.map { $0.translation.text } }
          }
          return map
        }.value
        if !Task.isCancelled { chapters = loaded }
      }
      .task(id: "\(edition)|\(version)|\(filter ?? 0)|\(query)") {
        results = nil
        let q = QuranSearch.normalize(query)
        guard !q.isEmpty, let chapters else { return }
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        let ids = filter.map { [$0] } ?? chapters.keys.sorted()
        let found = await Task.detached(priority: .userInitiated) {
          ids.flatMap { id in
            (chapters[id] ?? []).enumerated().compactMap { i, text -> Hit? in
              QuranSearch.normalize(text).contains(q) ? Hit(surah: id, number: i + 1, text: text) : nil
            }
          }
        }.value
        if !Task.isCancelled { results = found }
      }
  }
}
