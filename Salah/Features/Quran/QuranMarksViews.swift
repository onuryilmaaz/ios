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

  var body: some View {
    let store = QuranBookmarkStore.shared
    let mark = QuranReadingStore.shared.mushafMark
    let items = store.items.sorted {
      newestFirst ? $0.createdAt > $1.createdAt : ($0.surah, $0.verse) < ($1.surah, $1.verse)
    }
    VStack(spacing: 0) {
      StandardHeader(title: t("quranBookmarks.title"), learn: true) {
        Menu {
          Picker("", selection: $newestFirst) {
            Text(t("quranBookmarks.sortNewest")).tag(true)
            Text(t("quranBookmarks.sortMushaf")).tag(false)
          }
        } label: {
          Ionicon("swap-vertical-outline", size: 18, color: look.muted).frame(width: 35, height: 35)
            .background(look.quranCard, in: .circle).overlay(Circle().stroke(look.quranLine, lineWidth: 1))
        }.accessibilityLabel(t("quranBookmarks.sort"))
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
                Haptics.impact(.light); nav.path.append(.surah(item.surah, item.verse))
              }.contextMenu {
                Button(role: .destructive) { confirmRemove(item) } label: { Label(t("quranBookmarks.remove"), systemImage: "bookmark.slash") }
              }
            }
          }.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
        }.scrollIndicators(.hidden)
      }
    }
    .learnBackground().toolbar(.hidden, for: .navigationBar)
    .task { surahs = await QuranService.surahs() }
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
  @State private var editing: QuranVerseRef?

  var body: some View {
    let items = QuranNoteStore.shared.items.sorted {
      newestFirst ? $0.updatedAt > $1.updatedAt : ($0.surah, $0.verse) < ($1.surah, $1.verse)
    }
    VStack(spacing: 0) {
      StandardHeader(title: t("quranNotes.title"), learn: true) {
        Menu {
          Picker("", selection: $newestFirst) {
            Text(t("quranBookmarks.sortNewest")).tag(true)
            Text(t("quranBookmarks.sortMushaf")).tag(false)
          }
        } label: {
          Ionicon("swap-vertical-outline", size: 18, color: look.muted).frame(width: 35, height: 35)
            .background(look.quranCard, in: .circle).overlay(Circle().stroke(look.quranLine, lineWidth: 1))
        }.accessibilityLabel(t("quranBookmarks.sort"))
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
  @FocusState private var focused: Bool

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
      TextEditor(text: $text).font(.system(size: 16)).foregroundStyle(learn ? look.ink : tokens.textPrimary).tint(learn ? look.accent : tokens.accent).focused($focused)
        .scrollContentBackground(.hidden).padding(10).frame(minHeight: 140)
        .background(learn ? look.quranCard : tokens.surface, in: .rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
        .overlay(alignment: .topLeading) {
          if text.isEmpty { Text(t("quranNotes.placeholder")).font(.system(size: 16)).foregroundStyle(learn ? look.muted : tokens.inkSubtle).padding(.horizontal, 15).padding(.vertical, 18).allowsHitTesting(false) }
        }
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
      .onAppear { text = QuranNoteStore.shared.note(surah, verse)?.text ?? ""; if text.isEmpty { focused = true } }
  }
}
