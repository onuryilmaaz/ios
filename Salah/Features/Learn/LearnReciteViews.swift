import SwiftUI

/// "Okuyuşunu dinlet" bölümü: ayet seç, oku, kelime kelime sonuç. Tanıma cihazda yapılır (whisper.cpp); ses hiçbir yere gitmez.
@MainActor
final class LearnReciteProvider: LearnSectionProvider {
  let section = LearnSection.recite
  var lessonOrder: [String] { [] }
  func lesson(id: String) async -> LearnLesson? { nil }
  func reviewCard(id: String) async -> LearnReviewCard? { nil }
  func rootView() -> AnyView { AnyView(LearnReciteListView()) }
}

extension AppControlStore {
  /// Okuyuş tanıma (bölüm ve ezber/tecvid bağlantıları) panelden açık mı.
  var reciteOn: Bool { isOn("learn") && isOn(LearnSection.recite.module) }
}

// MARK: - Model kartı

/// İlk kullanımda "Tanıma modelini indir (55 MB)": boyut, Wi-Fi önerisi, ilerleme, iptal.
struct ReciteModelCard: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var store = ReciteModelStore.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10.5) {
        Ionicon("cloud-download-outline", size: 21, color: tokens.learn.accent).frame(width: 42, height: 42).background(tokens.learn.accentSoft, in: .circle)
        Text(t("learn.recite.modelTitle", ["size": ReciteModel.current.sizeLabel])).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      Text(t("learn.recite.modelBody")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary)
      switch store.state {
      case .downloading(let value):
        progress(value, label: t("learn.recite.downloading", ["percent": Int((value * 100).rounded())]))
        LearnButton(title: t("learn.recite.cancel"), variant: .secondary) { Haptics.impact(.light); store.cancel() }
      case .verifying:
        progress(1, label: t("learn.recite.verifying"))
      case .failed(let failure):
        Text(message(failure)).font(.system(size: 13)).foregroundStyle(tokens.danger)
        LearnButton(title: t("common.retry")) { Haptics.impact(.medium); store.download() }
      default:
        LearnButton(title: t("learn.recite.download")) { Haptics.impact(.medium); store.download() }
      }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.learn.card, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
    .onChange(of: store.state) { _, state in
      if case .failed(let failure) = state { AppAlert.error(t("learn.recite.modelFailed"), message(failure)) }
    }
  }

  private func message(_ failure: ReciteModelStore.Failure) -> String {
    switch failure {
    case .network: t("learn.recite.modelNetwork")
    case .verification: t("learn.recite.modelBadHash")
    case .storage: t("learn.recite.modelStorage")
    }
  }

  private func progress(_ value: Double, label: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      GeometryReader { geo in
        Capsule().fill(tokens.learn.fill).overlay(alignment: .leading) { Capsule().fill(tokens.learn.accent).frame(width: geo.size.width * value) }
      }.frame(height: 6).environment(\.layoutDirection, .leftToRight)
      Text(label).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
    }
  }
}

// MARK: - Liste

struct LearnReciteListView: View {
  @Environment(\.tokens) private var tokens
  @Bindable private var nav = LearnNavigation.shared
  @Bindable private var store = ReciteModelStore.shared
  @State private var surahs: [Surah] = []
  @State private var recent: [TopicRef] = []
  @State private var pickerOpen = false

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t(LearnSection.recite.titleKey))
      ScrollView {
        VStack(alignment: .leading, spacing: 10.5) {
          Text(t("learn.recite.intro")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).padding(.bottom, 3.5)
          if !store.isReady { ReciteModelCard().padding(.bottom, 7) }
          if !recent.isEmpty {
            heading(t("learn.recite.recent"))
            ForEach(recent, id: \.id) { row($0) }
          }
          heading(t("learn.recite.presets"))
          ForEach(ReciteTargets.presets, id: \.id) { row($0) }
          Button { Haptics.impact(.light); pickerOpen = true } label: {
            HStack(spacing: 10.5) {
              Ionicon("add-circle-outline", size: 20, color: tokens.learn.accent)
              Text(t("learn.recite.other")).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.learn.accent)
              Spacer()
              Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
            }
            .padding(.horizontal, 17.5).frame(minHeight: 56)
            .background(tokens.learn.card, in: .rect(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
          }.buttonStyle(PressableStyle()).padding(.top, 7)
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .task {
      surahs = await QuranService.surahs()
      recent = ReciteTargets.recent()
    }
    .onAppear { recent = ReciteTargets.recent(); store.refresh() }
    .sheet(isPresented: $pickerOpen) {
      ReciteVersePickerSheet(surahs: surahs) { ref in
        pickerOpen = false
        nav.path.append(.recite(ref))
      }
      .environment(\.tokens, tokens).presentationDetents([.large]).presentationDragIndicator(.visible)
    }
  }

  private func heading(_ text: String) -> some View {
    Text(text).font(.system(size: 20, weight: .bold)).foregroundStyle(tokens.textPrimary).padding(.top, 14).padding(.horizontal, 3.5)
  }

  private func row(_ ref: TopicRef) -> some View {
    Button { Haptics.impact(.light); nav.path.append(.recite(ref)) } label: {
      HStack(spacing: 10.5) {
        Text(ReciteLabel.text(ref, surahs: surahs)).font(.system(size: 16, weight: .medium)).foregroundStyle(tokens.textPrimary)
          .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.inkSubtle)
      }
      .padding(.horizontal, 17.5).frame(minHeight: 56)
      .background(tokens.learn.card, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
    }.buttonStyle(PressableStyle())
  }
}

enum ReciteLabel {
  /// "Fâtiha 1", "İhlâs 1-4" ya da Âyetü'l-Kürsî.
  static func text(_ ref: TopicRef, surahs: [Surah]) -> String {
    if ref.s == 2, ref.a == 255, ref.to == 255 { return t("learn.ayatKursi") }
    guard let surah = surahs.first(where: { $0.id == ref.s }) else { return "\(ref.s):\(ref.a)" }
    if ref.a == 1, ref.to == surah.verse_count, surah.verse_count > 1 { return surahName(surah) }
    let range = ref.a == ref.to ? "\(ref.a)" : "\(ref.a)-\(ref.to)"
    return t("topics.ref", ["surah": surahName(surah), "verse": range])
  }
}

/// "Başka ayet": sure, sonra ayet numarası.
struct ReciteVersePickerSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let surahs: [Surah]
  let onPick: (TopicRef) -> Void
  @State private var surah: Surah?
  @State private var verse = 1

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(t("learn.recite.other")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        Spacer()
        Button { Haptics.impact(.light); dismiss() } label: {
          Ionicon("close", size: 18, color: tokens.ink).frame(width: 35, height: 35).background(tokens.learn.card, in: .circle)
            .overlay(Circle().stroke(tokens.learn.line, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
      }.padding(16)
      if let surah {
        VStack(spacing: 14) {
          Button { Haptics.impact(.light); self.surah = nil } label: {
            HStack(spacing: 7) {
              Text(surahName(surah)).font(.system(size: 16, weight: .semibold)).foregroundStyle(tokens.textPrimary)
              Spacer()
              Text(t("hifz.change")).font(.system(size: 14, weight: .medium)).foregroundStyle(tokens.learn.accent)
            }
            .padding(.horizontal, 17.5).frame(minHeight: 52)
            .background(tokens.learn.card, in: .rect(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
          }.buttonStyle(PressableStyle())
          HStack(spacing: 14) {
            stepButton("remove", enabled: verse > 1) { verse -= 1 }
            VStack(spacing: 2) {
              Text("\(verse)").font(.system(size: 34, weight: .bold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
              Text(t("learn.recite.verseNumber", ["count": surah.verse_count])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
            }.frame(maxWidth: .infinity)
            stepButton("add", enabled: verse < surah.verse_count) { verse += 1 }
          }
          LearnButton(title: t("learn.recite.start")) { Haptics.impact(.medium); onPick(TopicRef(s: surah.id, a: verse)) }
          Spacer()
        }.padding(.horizontal, 16)
      } else {
        ScrollView {
          LazyVStack(spacing: 8) {
            ForEach(surahs) { item in
              Button { Haptics.impact(.light); surah = item; verse = 1 } label: {
                HStack {
                  Text("\(item.id)").font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary).tabularNumbers().frame(width: 32, alignment: .leading)
                  Text(surahName(item)).font(.system(size: 16)).foregroundStyle(tokens.textPrimary)
                  Spacer()
                  Text("\(item.verse_count)").font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
                }
                .padding(.horizontal, 17.5).frame(minHeight: 48)
                .background(tokens.learn.card, in: .rect(cornerRadius: 17.5))
                .overlay(RoundedRectangle(cornerRadius: 17.5).stroke(tokens.learn.line, lineWidth: 1))
              }.buttonStyle(PressableStyle())
            }
          }.padding(.horizontal, 16).padding(.bottom, 24)
        }.scrollIndicators(.hidden)
      }
    }
    .learnBackground(fullPattern: true)
  }

  private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button { Haptics.impact(.light); action() } label: {
      Ionicon(icon, size: 22, color: enabled ? tokens.learn.accent : tokens.inkSubtle).frame(width: 52, height: 52)
        .background(tokens.learn.accentSoft, in: .circle)
    }.buttonStyle(PressableStyle()).disabled(!enabled)
  }
}

// MARK: - Sonuç

/// Ayet kelimeleri durumuyla: eşleşti (vurgu rengi), farklı (altın, altında duyulan kelime), atlanmış olabilir (soluk, kesik alt çizgi).
struct ReciteResultWords: View {
  @Environment(\.tokens) private var tokens
  let result: ReciteResult

  var body: some View {
    FlowLayout(spacing: 8) {
      ForEach(Array(result.words.enumerated()), id: \.offset) { _, word in chip(word) }
    }
    .environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
  }

  private func chip(_ word: ReciteResult.Word) -> some View {
    let skipped = word.status == .skipped
    let different = word.status == .different
    let color: Color = different ? tokens.learn.gold : skipped ? tokens.textSecondary.opacity(0.7) : tokens.learn.accent
    let background: Color = different ? (tokens.isDark ? Gold.s700.opacity(0.2) : Gold.s50) : skipped ? .clear : tokens.learn.accentSoft
    return VStack(spacing: 3) {
      Text(QuranFont.text(word.source)).font(.custom(QuranFont.name, size: 26)).foregroundStyle(color)
      if let heard = word.heard, different {
        Text(QuranFont.text(heard)).font(.custom(QuranFont.name, size: 15)).foregroundStyle(tokens.textSecondary)
      }
    }
    .padding(.horizontal, 10.5).padding(.vertical, 6)
    .background(background, in: .rect(cornerRadius: 14))
    .overlay(alignment: .bottom) {
      if skipped {
        Path { p in p.move(to: .init(x: 6, y: 0)); p.addLine(to: .init(x: 200, y: 0)) }
          .stroke(tokens.textSecondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
          .frame(height: 1).padding(.horizontal, 4).clipped().padding(.bottom, 3)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(word.source), \(statusText(word.status))")
  }

  private func statusText(_ status: ReciteAlign.Status) -> String {
    switch status {
    case .correct, .close: t("learn.recite.matched")
    case .different: t("learn.recite.different")
    case .skipped: t("learn.recite.skipped")
    }
  }
}

/// Özet, açıklama (eşleşti / farklı / atlanmış olabilir), fazladan duyulanlar ve sabit not.
struct ReciteResultSummary: View {
  @Environment(\.tokens) private var tokens
  let result: ReciteResult

  var body: some View {
    VStack(alignment: .leading, spacing: 10.5) {
      Text(t("learn.recite.summary", ["matched": result.summary.matched, "total": result.summary.expectedCount]))
        .font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
      HStack(spacing: 14) {
        legend(tokens.learn.accent, t("learn.recite.matched"), dashed: false)
        legend(tokens.learn.gold, t("learn.recite.different"), dashed: false)
        legend(tokens.textSecondary.opacity(0.7), t("learn.recite.skipped"), dashed: true)
      }
      let retry = result.words.filter { !$0.matched }.prefix(3)
      if !retry.isEmpty && Localizer.shared.language == .tr {
        Text(t("shortStudy.review")).font(.subheadline.weight(.semibold)).foregroundStyle(tokens.textPrimary)
        LearnArabic(text: retry.map { $0.source }.joined(separator: "   ·   "), size: 24, color: tokens.learn.accent)
      }
      if !result.extras.isEmpty {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(t("learn.recite.extras")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          Text(QuranFont.text(result.extras.joined(separator: " "))).font(.custom(QuranFont.name, size: 16)).foregroundStyle(tokens.textSecondary)
            .environment(\.layoutDirection, .rightToLeft)
        }
      }
      Text(t("learn.recite.note")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.leading)
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(tokens.learn.card, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(tokens.learn.line, lineWidth: 1))
  }

  private func legend(_ color: Color, _ text: String, dashed: Bool) -> some View {
    HStack(spacing: 5) {
      if dashed {
        Rectangle().stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 12, height: 1.5)
      } else {
        Circle().fill(color).frame(width: 8, height: 8)
      }
      Text(text).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
    }
  }
}

// MARK: - Okuma ekranı

/// Ayeti okur, kaydı dinler, kelime kelime sonucu gösterir. `hidden`: metin sonuca kadar gizli (ezberden oku).
struct ReciteReadingView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var scenePhase
  @Bindable private var store = ReciteModelStore.shared
  @State private var model: ReciteReadingModel
  @State private var nextTarget: TopicRef?
  let hidden: Bool
  let allowNext: Bool

  init(target: TopicRef, hidden: Bool = false, allowNext: Bool = true) {
    _model = State(initialValue: ReciteReadingModel(target: target))
    self.hidden = hidden
    self.allowNext = allowNext
  }

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: model.title)
      ScrollView {
        VStack(spacing: 16) {
          if !store.isReady {
            ReciteModelCard()
          } else {
            content
          }
        }.padding(16).padding(.bottom, 84)
      }.scrollIndicators(.hidden)
    }
    .learnBackground(fullPattern: true)
    .toolbar(.hidden, for: .navigationBar)
    .task(id: model.target) {
      await model.loadVerse()
      let count = await QuranService.surahs().first { $0.id == model.target.s }?.verse_count
      nextTarget = allowNext ? ReciteTargets.next(after: model.target, verseCount: count) : nil
    }
    .onAppear { model.recorder.refreshPermission() }
    .onChange(of: scenePhase) { _, next in
      if next == .active { model.recorder.refreshPermission() }
      if next == .background { model.discardRecording() }
    }
    .onDisappear { model.leave() }
    // Yol düğümü: eşleşen kelime oranı >= %80 olan ayet biter (ezber tekrarındaki gizli okumalar sayılmaz).
    .onChange(of: model.result) { _, result in
      if let result, !hidden { ReciteProgressStore.shared.record(model.target, summary: result.summary) }
    }
  }

  @ViewBuilder private var content: some View {
    verseCard
    if let result = model.result {
      ReciteResultSummary(result: result)
      actions
    } else {
      recordControls
      if !hidden, model.phase != .loading { VerseListenButton(refs: [model.target], showsTitle: true, playKey: "learn.recite.qari") }
    }
  }

  private var verseCard: some View {
    VStack(spacing: 12) {
      if let result = model.result {
        ReciteResultWords(result: result)
      } else if model.problem == .verse {
        Text(t("hifz.loadFailed")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
        LearnButton(title: t("common.retry")) { Task { await model.loadVerse() } }.frame(width: 180)
      } else if model.phase == .loading {
        AppSpinner(color: tokens.learn.accent)
      } else if hidden {
        Ionicon("eye-off-outline", size: 28, color: tokens.inkSubtle)
        Text(t("learn.recite.hiddenHint")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center)
      } else {
        LearnArabic(text: model.expected, size: 30, color: tokens.textPrimary)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 140)
    .padding(17.5)
    .background(tokens.learn.card, in: .rect(cornerRadius: 24))
    .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
  }

  private var recordControls: some View {
    VStack(spacing: 12) {
      if model.recorder.permission == .denied {
        Button {
          Haptics.impact(.light)
          if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
          HStack(spacing: 7) {
            Ionicon("mic-off-outline", size: 18, color: tokens.learn.accent)
            Text(t("learn.rec.denied")).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.learn.accent).multilineTextAlignment(.leading)
          }.frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(PressableStyle())
      } else if model.phase == .transcribing {
        AppSpinner(size: 36, color: tokens.learn.accent).frame(width: 84, height: 84)
        Text(t("learn.recite.listening")).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textSecondary)
      } else {
        let recording = model.phase == .recording
        Button { Haptics.impact(.medium); model.toggle() } label: {
          ZStack {
            Circle().fill(tokens.learn.accent.opacity(0.18)).frame(width: 84, height: 84)
              .scaleEffect(recording ? 1 + model.recorder.level * 0.4 : 1)
              .animation(.easeOut(duration: 0.1), value: model.recorder.level)
            Circle().fill(tokens.learn.accent).frame(width: 84, height: 84)
            Ionicon(recording ? "stop" : "mic", size: 32, color: tokens.learn.onAccent)
          }.frame(width: 120, height: 120)
        }
        .buttonStyle(PressableStyle())
        .disabled(model.phase == .loading || model.expected.isEmpty)
        .accessibilityLabel(t(recording ? "learn.recite.tapStop" : "learn.recite.tapStart"))
        if recording {
          Text(duration(model.recorder.elapsed)).font(.system(size: 22, weight: .semibold)).foregroundStyle(tokens.textPrimary).tabularNumbers()
        }
        Text(t(recording ? "learn.recite.tapStop" : "learn.recite.tapStart")).font(.system(size: 14)).foregroundStyle(tokens.textSecondary)
      }
      if let problem = model.problem, problem != .verse {
        Text(t(problem == .noSpeech ? "learn.recite.noSpeech" : "learn.recite.failed")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          .multilineTextAlignment(.center)
      }
    }.frame(maxWidth: .infinity)
  }

  private var actions: some View {
    VStack(spacing: 10.5) {
      LearnButton(title: t("learn.recite.again")) { Haptics.impact(.medium); model.toggle() }
      HStack(spacing: 10.5) {
        VerseListenButton(refs: [model.target], showsTitle: true, playKey: "learn.recite.qari")
        Spacer()
        if let next = nextTarget {
          Button { Haptics.impact(.light); model.setTarget(next) } label: {
            HStack(spacing: 5) {
              Text(t("learn.recite.next")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.learn.accent)
              Ionicon(dirIcon("chevron-forward"), size: 14, color: tokens.learn.accent)
            }.padding(.horizontal, 14).frame(minHeight: 36).background(tokens.learn.accentSoft, in: .capsule)
          }.buttonStyle(PressableStyle())
        }
      }
    }
  }

  private func duration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    return String(format: "%d:%02d", s / 60, s % 60)
  }
}

/// Ezber tekrarından açılan okuma (sayfa olarak): metin gizli, sonuçta görünür. Model yoksa indirme kartı.
struct ReciteReadingSheet: View {
  let target: TopicRef
  var body: some View { ReciteReadingView(target: target, hidden: true, allowNext: false) }
}

/// Tecvid "Kelimeleri kontrol et": mevcut kaydı tanır, sonucu gösterir. Ders skoruna etki etmez.
struct ReciteCheckSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let target: TopicRef
  let samples: [Float]
  @State private var model: ReciteReadingModel

  init(target: TopicRef, samples: [Float]) {
    self.target = target
    self.samples = samples
    _model = State(initialValue: ReciteReadingModel(target: target))
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 16) {
        HStack {
          Text(model.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Spacer()
          Button { Haptics.impact(.light); dismiss() } label: {
            Ionicon("close", size: 18, color: tokens.ink).frame(width: 35, height: 35).background(tokens.learn.card, in: .circle)
              .overlay(Circle().stroke(tokens.learn.line, lineWidth: 1))
          }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
        }
        if let result = model.result {
          VStack { ReciteResultWords(result: result) }
            .padding(17.5).frame(maxWidth: .infinity)
            .background(tokens.learn.card, in: .rect(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
          ReciteResultSummary(result: result)
        } else if let problem = model.problem {
          Text(t(problem == .noSpeech ? "learn.recite.noSpeech" : problem == .verse ? "hifz.loadFailed" : "learn.recite.failed"))
            .font(.system(size: 14)).foregroundStyle(tokens.textSecondary).multilineTextAlignment(.center).padding(.top, 30)
        } else {
          VStack(spacing: 12) {
            AppSpinner(size: 36, color: tokens.learn.accent)
            Text(t("learn.recite.listening")).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textSecondary)
          }.padding(.top, 40)
        }
      }.padding(16)
    }
    .learnBackground(fullPattern: true)
    .task {
      await model.loadVerse()
      if model.problem == nil { model.process(samples) }
    }
    .onDisappear { model.leave() }
  }
}
