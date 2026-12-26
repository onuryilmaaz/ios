import SwiftUI

/// Bölüm ders listesindeki satır.
struct LearnListRow: Identifiable, Equatable {
  var id: String
  var title: String
}

/// Satır grubu: isteğe bağlı büyük başlık (bölüm), grup adı ve alt satırı (seviye, sure ve kapsama).
struct LearnListGroup: Identifiable, Equatable {
  var id: String
  var heading: String?
  var title: String?
  var subtitle: String?
  var rows: [LearnListRow]
}

/// Okumayı öğren, Tecvid ve Kelimeler'in ortak ders listesi: sıralı kilit, durum, derse geçiş. `top` listenin üstünde (ör. ses paketi kartı).
struct LearnSectionListView: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var nav = LearnNavigation.shared
  let section: LearnSection
  let order: [String]
  let groups: [LearnListGroup]
  var top: AnyView?

  var body: some View {
    let progress = LearnProgressStore.shared
    let numbers = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0 + 1) })
    return VStack(spacing: 0) {
      StandardHeader(title: t(section.titleKey))
      ScrollView {
        VStack(alignment: .leading, spacing: 10.5) {
          if let top { top }
          ForEach(groups) { group in
            if let heading = group.heading {
              Text(heading).font(.system(size: 20, weight: .bold)).foregroundStyle(tokens.textPrimary).padding(.top, 14).padding(.horizontal, 3.5)
            }
            if group.title != nil || group.subtitle != nil {
              VStack(alignment: .leading, spacing: 2) {
                if let title = group.title { Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.textPrimary) }
                if let subtitle = group.subtitle { Text(learnDirectional(subtitle)).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers() }
              }.padding(.top, 7).padding(.horizontal, 3.5).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(group.rows) { row in
              rowView(row, number: numbers[row.id] ?? 0, progress: progress)
            }
          }
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
  }

  private func rowView(_ row: LearnListRow, number: Int, progress: LearnProgressStore) -> some View {
    let unlocked = progress.isUnlocked(section, row.id, order: order)
    let record = progress.record(section, row.id)
    let passed = record.status == .passed
    let status: String = !unlocked ? t("learn.statusLocked")
      : passed ? t("learn.statusPassed", ["score": Int((record.bestScore * 100).rounded())])
      : record.status == .inProgress ? t("learn.statusProgress") : ""
    return Button {
      Haptics.impact(.light)
      if unlocked { nav.path.append(.lesson(section, row.id)) } else { Toast.info(t("learn.lockedToast")) }
    } label: {
      HStack(spacing: 10.5) {
        ZStack {
          Circle().fill(passed ? tokens.learn.accent : tokens.learn.accentSoft)
          if passed {
            Ionicon("checkmark", size: 18, color: tokens.learn.onAccent)
          } else if !unlocked {
            Ionicon("lock-closed", size: 17, color: tokens.inkSubtle)
          } else {
            Text("\(number)").font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent).tabularNumbers()
          }
        }.frame(width: 42, height: 42)
        VStack(alignment: .leading, spacing: 1.75) {
          Text(learnDirectional(row.title)).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.leading)
          if !status.isEmpty { Text(status).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers() }
        }.frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 18, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 17.5).padding(.vertical, 12.25)
      .background(tokens.learn.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
      .opacity(unlocked ? 1 : 0.6)
    }
    .buttonStyle(PressableStyle())
    .accessibilityElement(children: .combine)
  }
}

/// Dersi sağlayıcıdan üretir (ağ gerekebilir), hazır olunca ders ekranını açar; olmazsa "yüklenemedi, tekrar dene".
struct LearnLessonLoaderView: View {
  @Environment(\.tokens) private var tokens
  let section: LearnSection
  let lessonID: String
  /// Alıştırma kipi (ünite tekrarı): ilerleme ve tekrar destesine yazılmaz.
  var practice = false
  @Environment(\.dismiss) private var dismiss
  @State private var lesson: LearnLesson?
  @State private var failed = false
  @State private var lockedOpen = false

  var body: some View {
    Group {
      if let lesson {
        LearnLessonView(lesson: lesson)
      } else {
        VStack(spacing: 0) {
          StandardHeader(title: t(section.titleKey))
          Spacer()
          if failed {
            EmptyState(icon: "cloud-offline-outline", title: t("learn.lessonLoadFailed"), message: t("learn.lessonLoadFailedSub")) {
              LearnButton(title: t("common.retry")) { Task { await load() } }.frame(maxWidth: 220)
            }
          } else {
            AppSpinner(color: tokens.learn.accent)
          }
          Spacer()
        }.frame(maxWidth: .infinity, maxHeight: .infinity).learnBackground(fullPattern: true)
      }
    }
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .sheet(isPresented: $lockedOpen, onDismiss: { dismiss() }) { LearnLockedSheet().environment(\.tokens, tokens) }
    .task { if lesson == nil { await load() } }
  }

  private func load() async {
    failed = false
    // Premium kilidi (katalog erişimi): kilitli ders yüklenmez, "yakında" sayfası açılır ve kapanınca geri dönülür.
    guard !LearnCatalogStore.shared.isLocked(lesson: lessonID, section: section) else {
      if !PlusFlow.shared.unlockLesson(cancel: { dismiss() }, then: { Task { await load() } }) { lockedOpen = true }
      return
    }
    guard let provider = LearnProviders.shared.provider(for: section), var built = await provider.lesson(id: lessonID) else {
      failed = true
      return
    }
    if practice { built.recordsProgress = false }
    #if DEBUG
    // Debug rotası (`learn-*-lesson`) örnek ilerlemeyi bozmaz.
    if DebugLaunch.learn?.hasSuffix("-lesson") == true { built.recordsProgress = false }
    #endif
    lesson = built
  }
}

enum LearnSurahNames {
  /// Seçili dilde sure adları (id -> ad).
  static func load() async -> [Int: String] {
    var out: [Int: String] = [:]
    for surah in await QuranService.surahs() { out[surah.id] = surahName(surah) }
    return out
  }

  static func lookup(_ names: [Int: String]) -> (Int) -> String { { names[$0] ?? "\($0)" } }
}
