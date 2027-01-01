import SwiftUI
import AVFoundation

struct MemoryLesson: Decodable, Identifiable {
  struct Word: Decodable {
    let text, meaning, audio: String
    let start, end: Int?
  }
  struct Line: Decodable {
    let arabic, reading, meaning, audio: String
    let start, end: Int?
    let words: [Word]?
    var answer: String { String(arabic.split(separator: " ").last ?? "") }
    var prompt: String { arabic.split(separator: " ").dropLast().joined(separator: " ") + "  …" }
  }

  let id, title, note: String
  let surah: Int?
  let lines: [Line]

  /// Birime göre anahtar: sûrede ayet (`verse*`), duada bölüm (`part*`).
  func label(_ verse: String, _ part: String, _ vars: [String: any CustomStringConvertible] = [:]) -> String {
    t("academy." + (surah == nil ? part : verse), vars)
  }

  /// Okunuş ve anlamlar çeviride yoksa boş kalır; Arapça ve ses aynıdır.
  func translated(_ text: AcademyText) -> MemoryLesson {
    MemoryLesson(
      id: id, title: text.text(title), note: text.text(note), surah: surah,
      lines: lines.enumerated().map { index, line in
        Line(
          arabic: line.arabic, reading: text.value("@r.\(id).\(index)", line.reading),
          meaning: text.meaning(lesson: id, line: index, line.meaning, dua: surah == nil), audio: line.audio, start: line.start, end: line.end,
          words: line.words?.map {
            Word(text: $0.text, meaning: text.value("@w." + $0.audio, $0.meaning), audio: $0.audio, start: $0.start, end: $0.end)
          })
      })
  }

  /// Paketteki Türkçe veri.
  static let source: [MemoryLesson] = LearnCatalog.load([MemoryLesson].self, "learn-memory-tr") ?? []

  private static var cached: (language: AppLanguage, lessons: [MemoryLesson])?

  /// Seçili dilde dersler; dil değişince yeniden kurulur.
  static var all: [MemoryLesson] {
    let text = AcademyText.current
    if let cached, cached.language == text.language { return cached.lessons }
    let lessons = text.language == .tr ? source : source.map { $0.translated(text) }
    cached = (text.language, lessons)
    return lessons
  }

  func meaning(_ index: Int) -> String {
    let text = lines[index].meaning
    // Sûre gruplaması yalnız Türkçede; öbür dillerde anlam ayet ayettir.
    guard Localizer.shared.language == .tr else { return text }
    let range = lines.indices.filter { lines[$0].meaning == text }
    guard surah != nil, let first = range.first, let last = range.last, first < last else { return text }
    return t("shortStudy.group", ["first": first + 1, "last": last + 1]) + "\n" + text
  }

  func choices(_ index: Int) -> [String] {
    let answer = lines[index].answer
    let words = Set(lines.flatMap { $0.arabic.split(separator: " ").map(String.init) })
    return ([answer] + words.subtracting([answer]).shuffled().prefix(2)).shuffled()
  }

  func cursor(_ storage: String) -> Int {
    let saved = Int(LocalStore.string("\(storage).memory.\(id)") ?? "") ?? 0
    return max(0, min(saved, lines.count - 1))
  }
  func done(_ storage: String) -> Bool { LocalStore.string("\(storage).memory.\(id).done") == "1" }
  func save(_ storage: String, _ index: Int) {
    LocalStore.set(id, for: storage + ".memory.last")
    LocalStore.set(String(index), for: "\(storage).memory.\(id)")
    LearnSync.shared.changed()
  }
}

/// Dua recordings can contain several passages. Play one range at a time.
@MainActor @Observable
private final class MemorySound {
  var playing = false
  var failed = false
  var label = ""
  var passageIndex: Int?
  private var playback: Task<Void, Never>?
  private var player: AVAudioPlayer?

  func stop() {
    passageIndex = nil
    playback?.cancel()
    playback = nil
    player?.stop()
    player = nil
    failed = false
    playing = false
  }

  private func local(_ path: String) async throws -> URL {
    if path.hasPrefix("diyanet/") {
      guard let file = DiyanetSound.url(path) else { throw URLError(.fileDoesNotExist) }
      return file
    }
    let remote = path.hasPrefix("https://") ? URL(string: path) : LearnWordAudio.url(path)
    guard let url = remote else { throw URLError(.badURL) }
    if let cached = LearnWordAudio.cached(url) { return cached }
    let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
    try Task.checkCancellation()
    guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { throw URLError(.badServerResponse) }
    _ = try AVAudioPlayer(data: data)
    let file = LearnWordAudio.cacheFile(for: url)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file, options: .atomic)
    return file
  }

  func play(_ lines: [MemoryLesson.Line], repeats: Int = 1, word: MemoryLesson.Word? = nil) {
    stop()
    LearnAudioPlayer.shared.stop()
    QuranAudioPlayer.shared.stop()
    playing = true
    label = t("academy.preparing")
    playback = Task {
      defer { if !Task.isCancelled { playing = false; player = nil } }
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        for pass in 1...repeats {
          for (i, line) in lines.enumerated() {
            try Task.checkCancellation()
            label = repeats > 1 ? t("academy.stopCount", ["n": pass, "count": repeats])
              : lines.count > 1 ? t("academy.stopCount", ["n": i + 1, "count": lines.count]) : t("academy.stop")
            let file = try await local(word?.audio ?? line.audio)
            try Task.checkCancellation()
            if lines.count > 1 { passageIndex = i }
            let mp = try AVAudioPlayer(contentsOf: file)
            player = mp
            mp.currentTime = Double(word?.start ?? line.start ?? 0) / 1000
            let end = Double(word?.end ?? line.end ?? 0) / 1000
            guard mp.play() else { throw URLError(.cannotDecodeContentData) }
            while mp.isPlaying && (end == 0 || mp.currentTime < end) {
              try await Task.sleep(for: .milliseconds(35))
            }
            mp.stop()
            if pass < repeats || i+1 < lines.count { try await Task.sleep(for: .milliseconds(450)) }
          }
        }
      } catch {
        if !Task.isCancelled { failed = true }
      }
    }
  }
}

struct LearnStart: View {
  @Environment(\.tokens) private var tokens
  let storage: String
  let guides: [PrayerGuide]
  let choose: (String, Bool) -> Void
  private var look: LearnLook { tokens.learn }
  private var lessons: [MemoryLesson] { MemoryLesson.all }

  private var resume: (String, String)? {
    let previous = LocalStore.string(storage)
    if previous == "memory", let last = lessons.first(where: { $0.id == LocalStore.string(storage + ".memory.last") }), !last.done(storage) {
      return ("memory", last.title + " · " + last.label("versePosition", "partPosition", ["n": last.cursor(storage) + 1, "count": last.lines.count]))
    }
    if previous == "prayer", let last = guides.first(where: { $0.id == LocalStore.string(storage + ".last." + $0.school) }) {
      return ("prayer", "\(last.title) · \(last.schoolName)")
    }
    return previous == "quran" ? ("quran", t("academy.quranTitle")) : nil
  }

  var body: some View {
    let done = [LearnSection.elifba, .tajweed, .words].reduce(0) { $0 + LearnProgressStore.shared.passedCount($1) }
    let extra = ["gusul", "teyemmum"]
    let school = guides.first?.school ?? "hanafi"
    let prayerDone = guides.filter { $0.savedIndex(storage) >= $0.steps.count }.count
      + extra.filter { LocalStore.string(storage + ".purity." + school + "." + $0) == "1" }.count
    let count = guides.count + extra.count
    let memoryDone = lessons.filter { $0.done(storage) }.count
    Text(t("academy.todayQuestion")).font(.title3.bold()).foregroundStyle(look.ink)
    if let (id, title) = resume {
      Button { choose(id, true) } label: {
        HStack(spacing: 10) {
          Ionicon("play-circle", size: 32, color: look.done)
          VStack(alignment: .leading, spacing: 2) {
            Text(t("academy.resume")).font(.footnote).foregroundStyle(look.muted)
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(look.ink)
          }
          Spacer()
          Ionicon(dirIcon("arrow-forward"), size: 19, color: look.ink)
        }.frame(minHeight: 46)
      }.buttonStyle(PressableStyle())
    }
    entry("quran", t("academy.quranTitle"), t("academy.quranBody"), done > 0 ? t("academy.lessonsDone", ["count": done]) : t("academy.quranStart"))
    entry("prayer", t("academy.prayerTitle"), t("academy.prayerBody"),
          prayerDone > 0 ? t("academy.prayerProgress", ["done": prayerDone, "count": count]) : t("academy.prayerCount", ["count": count]))
    entry("memory", t("academy.memoryTitle"), t("academy.memoryBody"),
          memoryDone > 0 ? t("academy.memoryProgress", ["done": memoryDone, "count": lessons.count]) : t("academy.memoryCount"))
  }

  private func entry(_ id: String, _ title: String, _ body: String, _ detail: String) -> some View {
    let dark = id == "quran"
    let accent = dark ? look.goldLight : look.done
    return Button { choose(id, false) } label: {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 8) {
          Text(title).font(.title3.bold()).foregroundStyle(dark ? look.heroInk : look.ink)
          Text(body).font(.subheadline).lineSpacing(2).foregroundStyle(dark ? look.heroInk.opacity(0.88) : look.tabInk)
          HStack(spacing: 6) {
            Text(detail).font(.footnote.bold()).foregroundStyle(accent)
            Ionicon(dirIcon("arrow-forward"), size: 16, color: accent)
          }.padding(.top, 5)
        }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
        LearnLottie(name: "learn_entry_" + id, onDark: dark).frame(width: 112, height: 112)
      }.padding(.leading, 20).padding(.trailing, 9).padding(.vertical, 20)
        .background(dark ? look.hero : look.card, in: .rect(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(look.gold.opacity(dark ? 0.85 : 0.46)))
    }.buttonStyle(PressableStyle())
  }
}

struct MemoryScreen: View {
  @Environment(\.tokens) private var tokens
  let storage: String
  let linkedLesson: String?
  let close: () -> Void
  @State private var activeID: String?
  @State private var tab = 0
  private var lessons: [MemoryLesson] { MemoryLesson.all }
  private var look: LearnLook { tokens.learn }
  private var active: MemoryLesson? { lessons.first { $0.id == activeID } }

  init(storage: String, linkedLesson: String?, resume: Bool, close: @escaping () -> Void) {
    self.storage = storage
    self.linkedLesson = linkedLesson
    self.close = close
    let initial = linkedLesson ?? (resume ? LocalStore.string(storage + ".memory.last") : nil)
    _activeID = State(initialValue: initial)
  }

  private func back() {
    if active == nil || linkedLesson != nil { close() } else { activeID = nil }
  }

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: active?.title ?? t("academy.memoryShort"), learn: true, onBack: back)
      if let active {
        if active.surah != nil { LearnAudioStrip(section: .tajweed) }
        MemoryPractice(lesson: active, storage: storage, linked: linkedLesson != nil, close: back)
          .id(active.id).learnActiveTime()
      } else {
        ScrollView { library.padding(16).padding(.bottom, 94) }
      }
    }.learnBackground(fullPattern: true).toolbar(.hidden, for: .navigationBar)
  }

  private var library: some View {
    let done = lessons.filter { $0.done(storage) }.count
    let last = lessons.first { $0.id == LocalStore.string(storage + ".memory.last") }
    let list = lessons.filter { tab == 0 ? $0.surah != nil : tab == 1 ? $0.surah == nil : $0.done(storage) }
    return VStack(alignment: .leading, spacing: 13) {
      Text(t("academy.memoryTitle")).font(.title.bold()).foregroundStyle(look.ink)
      Text(t("academy.memoryLessons", ["done": done, "count": lessons.count])).foregroundStyle(look.muted)
      ProgressView(value: Double(done), total: Double(max(1, lessons.count))).tint(look.done)
      if let last, !last.done(storage) {
        LearnButton(title: t("academy.continueWith", ["title": last.title])) { activeID = last.id }
      }
      MemoryTabs(labels: [t("academy.tabSurahs"), t("academy.tabDuas"), t("academy.tabReview")], selected: tab) { tab = $0 }
      if list.isEmpty { Text(t("academy.reviewEmpty")).foregroundStyle(look.muted) }
      ForEach(list) { item in
        let cursor = item.cursor(storage)
        let status = item.done(storage) ? t("academy.studyAgain") : cursor > 0 ? item.label("verseResume", "partResume", ["n": cursor + 1])
          : item.label("verseCount", "partCount", ["count": item.lines.count])
        Button { activeID = item.id } label: {
          HStack {
            VStack(alignment: .leading, spacing: 6) {
              Text(item.title + " · " + status).font(.headline).foregroundStyle(look.ink)
              Text(item.note).font(.subheadline).foregroundStyle(look.muted)
            }.multilineTextAlignment(.leading)
            Spacer()
            Ionicon("chevron-forward", size: 19, color: look.ink)
          }.padding(18).background(look.card, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(look.gold.opacity(0.5)))
        }.buttonStyle(PressableStyle())
      }
      Text(t("academy.memorySources")).font(.footnote).foregroundStyle(look.muted)
    }
  }
}

private struct MemoryTabs: View {
  @Environment(\.tokens) private var tokens
  let labels: [String]
  let selected: Int
  let select: (Int) -> Void
  var body: some View {
    let look = tokens.learn
    HStack(spacing: 0) {
      ForEach(labels.indices, id: \.self) { i in
        Button { select(i) } label: {
          Text(labels[i]).font(.subheadline.weight(.semibold)).foregroundStyle(selected == i ? look.heroInk : look.ink)
            .frame(maxWidth: .infinity, minHeight: 45)
            .background(selected == i ? look.hero : look.chip, in: .rect(cornerRadius: 14))
        }.buttonStyle(PressableStyle()).accessibilityAddTraits(selected == i ? .isSelected : [])
      }
    }.padding(4).background(look.chip, in: .rect(cornerRadius: 18))
  }
}

private struct MemoryPractice: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var phase
  let lesson: MemoryLesson
  let storage: String
  let linked: Bool
  let close: () -> Void
  @State private var index: Int
  @State private var mode = 0
  @State private var repeats = 1
  @State private var mistakes = 0
  @State private var reveal = false
  @State private var picked: String?
  @State private var choices: [String] = []
  @State private var word: MemoryLesson.Word?
  @State private var sound = MemorySound()
  private var look: LearnLook { tokens.learn }
  private var line: MemoryLesson.Line { lesson.lines[index] }
  private var count: Int { lesson.lines.count }
  private var correct: Bool { picked == line.answer }
  private var ready: Bool { lesson.surah == nil || DiyanetPackStore.shared.isReady(.tecvid) }

  init(lesson: MemoryLesson, storage: String, linked: Bool, close: @escaping () -> Void) {
    self.lesson = lesson
    self.storage = storage
    self.linked = linked
    self.close = close
    _index = State(initialValue: lesson.done(storage) ? 0 : lesson.cursor(storage))
  }

  private func move(_ next: Int, _ target: Int? = nil) {
    sound.stop()
    index = next
    mode = target ?? mode
    picked = nil
    reveal = false
    word = nil
    if mode == 2 { choices = lesson.choices(next) }
    if mode < 2 { lesson.save(storage, next) }
  }

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Color.clear.frame(height: 0).id("memory-top")
          if mode == 3 {
            completed
          } else {
            Text(lesson.note).font(.subheadline).foregroundStyle(look.muted)
            MemoryTabs(labels: [t("academy.tabLearn"), t("academy.tabRecall"), t("academy.tabExam")], selected: mode) { selected in
              guard mode != selected else { return }
              if selected == 2 { mistakes = 0 }
              move(mode == 2 || selected == 2 ? 0 : index, selected)
            }
            Text(mode == 2 ? t("academy.questionPosition", ["n": index + 1, "count": count])
                 : lesson.label("versePosition", "partPosition", ["n": index + 1, "count": count]))
              .font(.headline).foregroundStyle(look.done)
            ProgressView(value: Double(index+1), total: Double(count)).tint(look.done)
            if mode == 1 {
              LearnListenRepeatCard(step: .init(id: "\(lesson.id).\(index)", prompt: t("academy.recallPrompt"), arabic: "", audio: nil))
              Text(t("academy.recordNote")).font(.footnote).foregroundStyle(look.muted)
              action(t(reveal ? "academy.hideText" : "academy.showText")) { reveal.toggle() }
            }
            if mode == 2 { Text(t("academy.findLastWord")).font(.title3.bold()).foregroundStyle(look.ink) }
            if mode != 1 || reveal { passage }
            if mode == 0 { listening }
            if mode == 2 { quiz }
            if mode != 2 || correct { next }
            if mode != 2 && index > 0 { action(lesson.label("previousVerse", "previousPart")) { move(index-1) } }
          }
        }.padding(.horizontal, 16).padding(.bottom, 94)
      }.id("\(mode)-\(mode == 0 ? 0 : index)")
        .onChange(of: index) { _, _ in scroll.scrollTo("memory-top", anchor: .top) }
    }
      .onAppear { if mode < 2 { lesson.save(storage, index) } }
      .onChange(of: sound.passageIndex) { _, next in
        if let next, mode == 0 {
          index = next
          word = nil
          lesson.save(storage, next)
        }
      }
      .onDisappear { sound.stop() }
      .onChange(of: phase) { _, value in if value != .active { sound.stop() } }
  }

  private var passage: some View {
    VStack(alignment: .leading, spacing: 14) {
      LearnArabic(text: mode == 2 && !correct ? line.prompt : line.arabic, size: 31, color: look.ink)
      if mode != 2 || correct {
        if !line.reading.isEmpty { Text(line.reading).font(.body.weight(.semibold)).foregroundStyle(look.ink).lineSpacing(3) }
        if !line.meaning.isEmpty { Text(lesson.meaning(index)).font(.subheadline).foregroundStyle(look.tabInk).lineSpacing(3) }
      }
    }.padding(18).background(look.card, in: .rect(cornerRadius: 22))
  }

  @ViewBuilder private var listening: some View {
    if ready {
      HStack(spacing: 10) {
          LearnButton(title: sound.playing ? sound.label : repeats == 1 ? t("academy.listen") : t("academy.listenTimes", ["count": repeats])) {
            if sound.playing { sound.stop() } else { sound.play([line], repeats: repeats) }
          }
          action(t("academy.repeatTimes", ["count": repeats])) { repeats = repeats == 1 ? 3 : repeats == 3 ? 5 : 1 }
        }
      if count > 1 { action(t("academy.listenAll")) { sound.play(lesson.lines) } }
    } else {
      Text(t("academy.needTajweedPack")).foregroundStyle(look.muted)
    }
    if sound.failed { Text(t("academy.audioFailed")).foregroundStyle(look.muted) }
    if let words = line.words {
      Text(t("academy.wordByWord")).font(.headline).foregroundStyle(look.ink)
      FlowLayout(spacing: 6) {
        ForEach(words.indices, id: \.self) { i in
          let part = words[i]
          Button {
            word = part
            sound.play([line], word: part)
          } label: {
            Text(QuranFont.text(part.text)).font(.custom(QuranFont.name, size: 24)).foregroundStyle(look.ink)
              .padding(.horizontal, 10).frame(minHeight: 52)
              .background(word?.text == part.text ? look.chip : look.card, in: .rect(cornerRadius: 14))
          }.buttonStyle(PressableStyle())
        }
      }.environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .trailing)
      if let word, !word.meaning.isEmpty { Text(word.meaning).foregroundStyle(look.ink) }
    }
  }

  @ViewBuilder private var quiz: some View {
    ForEach(choices, id: \.self) { option in
      let selected = option == picked
      Button {
        picked = option
        if !correct { mistakes += 1 }
      } label: {
        HStack {
          LearnArabic(text: option, size: 25, color: look.ink)
          if selected { Ionicon(correct ? "checkmark-circle" : "close-circle", size: 22, color: look.done) }
        }.padding(10).background(selected ? look.chip : look.card, in: .rect(cornerRadius: 16))
          .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? look.gold : look.lock))
      }.buttonStyle(PressableStyle()).disabled(correct)
    }
    if picked != nil { Text(t(correct ? "academy.correct" : "academy.tryOnceMore")).foregroundStyle(look.ink).bold() }
  }

  private var next: some View {
    let last = index + 1 == count
    let title = last ? t(["academy.toRecall", "academy.toExam", "academy.toResult"][mode])
      : mode == 2 ? t("academy.nextQuestion") : lesson.label("nextVerse", "nextPart")
    return LearnButton(title: title) {
      if last {
        if mode == 2 {
          LocalStore.set("1", for: "\(storage).memory.\(lesson.id).done")
          LearnSync.shared.changed()
        }
        if mode == 1 { mistakes = 0 }
        move(0, mode+1)
      } else { move(index+1) }
    }
  }

  @ViewBuilder private var completed: some View {
    LearnLottie(name: "learn_lesson_done").frame(width: 112, height: 112).frame(maxWidth: .infinity)
    Text(t("academy.lessonDone")).font(.title.bold()).foregroundStyle(look.ink)
    Text(t(mistakes == 0 ? "academy.examPerfect" : "academy.examMistakes", ["count": count, "mistakes": mistakes])).foregroundStyle(look.tabInk)
    LearnButton(title: t(linked ? "academy.backToPrayer" : "academy.backToMemory"), action: close)
    action(t("academy.restart")) { move(0, 0) }
  }

  private func action(_ text: String, _ tap: @escaping () -> Void) -> some View {
    Button(text, action: tap).font(.subheadline.bold()).foregroundStyle(look.accent).frame(minHeight: 44)
  }
}


struct RelatedMemory: View {
  @Environment(\.tokens) private var tokens
  let ids: [String]
  let open: (String) -> Void

  var body: some View {
    let look = tokens.learn
    Text(t("academy.memorize")).font(.subheadline.weight(.semibold)).foregroundStyle(look.muted)
    FlowLayout(spacing: 8) {
      ForEach(ids, id: \.self) { id in
        if let lesson = MemoryLesson.all.first(where: { $0.id == id }) {
          Button { open(id) } label: {
            HStack(spacing: 7) {
              Ionicon("book-outline", size: 18, color: look.done)
              Text(lesson.title).font(.subheadline.weight(.semibold)).foregroundStyle(look.ink)
            }.padding(.horizontal, 14).frame(minHeight: 44).background(look.chip, in: .rect(cornerRadius: 16))
          }.buttonStyle(PressableStyle())
        }
      }
    }
  }
}
