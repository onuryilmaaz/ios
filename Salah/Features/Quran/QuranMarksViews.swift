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
