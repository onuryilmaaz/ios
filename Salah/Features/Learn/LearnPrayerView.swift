import SwiftUI
import AVFoundation
import Lottie

struct PrayerGuide: Decodable, Identifiable {
  struct Step: Decodable {
    let title, body, diagram, narration: String
    let rakat, motion: Int?
    let male, female: String?
    let audio: String
    let study: [String]?
    let alternateAudio, alternateNarration: String?
    /// Kadın seçiliyken `body` yerine geçer.
    let alternateBody: String?

    func presented(woman: Bool) -> Step {
      guard rakat != nil else { return self }
      let detail = (woman ? female : male).map { " " + $0 } ?? ""
      return Step(title: title, body: (woman ? alternateBody ?? body : body) + detail,
                  diagram: woman ? diagram.replacingOccurrences(of: "learn_prayer_", with: "learn_prayer_woman_") : diagram,
                  narration: woman ? alternateNarration ?? narration : narration,
                  rakat: rakat, motion: motion, male: nil, female: nil,
                  audio: woman ? alternateAudio ?? audio : audio, study: study, alternateAudio: nil, alternateNarration: nil, alternateBody: nil)
    }

    /// Görünen metinler çevrilir; anlatım sesi ve metni yalnız Türkçede kullanılır.
    func translated(_ text: AcademyText) -> Step {
      Step(title: text.text(title), body: text.text(body), diagram: diagram, narration: narration, rakat: rakat, motion: motion,
           male: male.map(text.text), female: female.map(text.text), audio: audio, study: study,
           alternateAudio: alternateAudio, alternateNarration: alternateNarration, alternateBody: alternateBody.map(text.text))
    }
  }
  let rakats: Int?
  let school, schoolName: String

  private var split: Bool { id == "vitir" && school != "hanafi" }
  var lengthLabel: String {
    if split { return " · " + t("academy.rakats", ["count": "2 + 1"]) }
    return rakats.map { " · " + t("academy.rakats", ["count": $0]) } ?? ""
  }
  func position(_ number: Int) -> String {
    if split && number == 3 { return t("academy.singleRakat") }
    return t("academy.rakatPosition", ["n": number, "count": split ? 2 : rakats ?? 1])
  }

  static var schools: [PrayerGuide] { guides.filter { $0.id == "abdest" } }

  // The original morning lesson condensed the second cycle into one step.
  static func expandedMorningIndex(_ old: Int) -> Int {
    old >= 10 ? min(old, 13) + 5 : max(0, old)
  }

  func progressKey(_ base: String) -> String {
    if school != "hanafi" { return base + "." + school + "." + id }
    return base + "." + id + (id == "sabah" ? ".v2" : "")
  }

  static func playbackPosition(_ fraction: Double, count: Int) -> (index: Int, offset: Double) {
    let position = min(Double(count) - 0.001, max(0, fraction * Double(count)))
    let index = Int(position)
    return (index, position - Double(index))
  }

  func savedIndex(_ base: String) -> Int {
    if let value = Int(LocalStore.string(progressKey(base)) ?? "") { return max(0, value) }
    guard school == "hanafi", id == "sabah" else { return 0 }
    return Self.expandedMorningIndex(Int(LocalStore.string(base + ".sabah") ?? "") ?? 0)
  }

  let id, title, question: String
  let steps: [Step]
  let options: [String]
  let correct: Int

  func translated(_ text: AcademyText) -> PrayerGuide {
    PrayerGuide(rakats: rakats, school: school, schoolName: text.text(schoolName), id: id, title: text.text(title),
                question: text.text(question), steps: steps.map { $0.translated(text) }, options: options.map(text.text), correct: correct)
  }

  /// Paketteki Türkçe veri.
  static let source: [PrayerGuide] = LearnCatalog.load([PrayerGuide].self, "learn-prayer-tr") ?? []

  private static var cached: (language: AppLanguage, guides: [PrayerGuide])?

  /// Seçili dilde rehberler; dil değişince yeniden kurulur.
  static var guides: [PrayerGuide] {
    let text = AcademyText.current
    if let cached, cached.language == text.language { return cached.guides }
    let guides = text.language == .tr ? source : source.map { $0.translated(text) }
    cached = (text.language, guides)
    return guides
  }
}

/// Ses yalnız Türkçede: öbür dillerde "Baştan sona izle" adımları bu saatle ilerler.
struct SilentClock {
  let duration: TimeInterval
  private var banked: TimeInterval
  private var since: Date?
  private(set) var speed: Double

  static func duration(for text: String) -> TimeInterval { max(5, Double(text.count) / 14) }

  init(duration: TimeInterval, fraction: Double = 0, speed: Double = 1, paused: Bool = false, now: Date = Date()) {
    self.duration = duration
    banked = duration * min(1, max(0, fraction))
    since = paused ? nil : now
    self.speed = speed
  }

  func elapsed(at now: Date = Date()) -> TimeInterval {
    min(duration, banked + (since.map { max(0, now.timeIntervalSince($0)) * speed } ?? 0))
  }

  /// Bitişe kalan gerçek süre (hız dahil).
  func remaining(at now: Date = Date()) -> TimeInterval { (duration - elapsed(at: now)) / speed }

  mutating func pause(at now: Date = Date()) {
    banked = elapsed(at: now)
    since = nil
  }

  mutating func resume(at now: Date = Date()) {
    if since == nil { since = now }
  }

  mutating func setSpeed(_ rate: Double, at now: Date = Date()) {
    banked = elapsed(at: now)
    if since != nil { since = now }
    speed = rate
  }
}

struct LearnEntryView: View {
  var body: some View {
    if DebugLaunch.learn == "learn-entry" {
      LearnChoiceView(key: "debug.learn.entry")
    } else if let user = AuthStore.shared.user,
       (user.roles?.contains("admin") == true || PlusFeature.academy.required), !PrayerGuide.guides.isEmpty, DebugLaunch.learn == nil {
      LearnChoiceView(key: "@salah_learn_focus_v1_\(user.id)").id(user.id)
    } else { LearnHubView() }
  }
}

private struct LearnChoiceView: View {
  @State private var showGuide = false
  @State private var showLibrary = false
  @Environment(\.tokens) private var tokens
  let key: String
  @State private var focus: String?
  @State private var activeID: String?
  @State private var resumeMemory = false
  @State private var linkedLesson: String?
  @State private var woman: Bool
  @State private var school: String
  @State private var watching = false

  /// Kimlikten bulunur: dil ya da mezhep değişince güncel metin gelir; mezhepte bu namaz yoksa listeye dönülür.
  private var active: PrayerGuide? { PrayerGuide.guides.first { $0.school == school && $0.id == activeID } }

  init(key: String) {
    self.key = key
    let saved = LocalStore.string(key + ".school")
    _school = State(initialValue: PrayerGuide.schools.first { $0.school == saved }?.school ?? "hanafi")
    _woman = State(initialValue: LocalStore.string(key + ".illustration") == "woman")
    #if DEBUG
    if DebugLaunch.learn == "learn-entry", let lesson = UserDefaults.standard.string(forKey: "SalahDebugMemoryLesson") {
      _linkedLesson = State(initialValue: MemoryLesson.all.first { $0.id == lesson }?.id)
    }
    // -SalahDebugAcademy prayer|memory|guide|film [-SalahDebugSchool maliki -SalahDebugWoman YES -SalahDebugGuide yatsi]
    if DebugLaunch.learn == "learn-entry", let mode = UserDefaults.standard.string(forKey: "SalahDebugAcademy") {
      let defaults = UserDefaults.standard
      _focus = State(initialValue: mode == "memory" ? "memory" : "prayer")
      if let value = defaults.string(forKey: "SalahDebugSchool") { _school = State(initialValue: value) }
      _woman = State(initialValue: defaults.bool(forKey: "SalahDebugWoman"))
      if mode == "guide" || mode == "film" { _activeID = State(initialValue: defaults.string(forKey: "SalahDebugGuide") ?? "abdest") }
      _watching = State(initialValue: mode == "film")
    }
    #endif
  }

  var body: some View {
    if focus == "memory" || linkedLesson != nil {
      MemoryScreen(storage: key, linkedLesson: linkedLesson, resume: resumeMemory) {
        if linkedLesson != nil { linkedLesson = nil } else { choose(nil) }
      }
    } else if focus == "quran" {
      LearnHubView(changeGoal: { choose(nil) })
    } else {
      VStack(spacing: 0) {
        StandardHeader(title: active?.title ?? (PlusFeature.academy.required ? t("plus.featureAcademy") : t("plus.featureLearn")), showBackButton: focus != nil, learn: true, onBack: back)
        ScrollViewReader { scroll in
          ScrollView {
            VStack(alignment: .leading, spacing: 16) {
              LearnRumiLine().id("guide-top")
              if let active {
                if watching {
                  PrayerFilm(guide: active, woman: woman) { watching = false }
                } else {
                  if active.rakats != nil { preferences }
                  if Localizer.shared.language == .tr && !DiyanetPackStore.shared.isReady(.prayer) {
                    PrayerAudioDownload()
                  } else if active.rakats != nil {
                    LearnButton(title: "▶  " + t("academy.watchAll")) {
                      scroll.scrollTo("guide-top", anchor: .top)
                      watching = true
                    }
                  }
                  PrayerPractice(guide: active, key: key, close: back, scroll: scroll, woman: woman, openLesson: { linkedLesson = $0 }).id(active.school)
                }
              } else if let focus, ["gusul", "teyemmum"].contains(focus) {
                heading(t("shortStudy." + focus))
                preferences
                PurityStudy(kind: focus, school: school, storage: key, close: back).id(school)
              } else if focus == "prayer" {
                heading(t("academy.prayerTitle"))
                preferences
                Text(t("academy.alonePreview")).foregroundStyle(tokens.textSecondary)
                card(t("academy.guide"), t("academy.guideNote")) { showGuide = true }
                  .sheet(isPresented: $showGuide) { ResourceShelf(guide: true) }
                card(t("academy.library"), t("academy.libraryNote")) { showLibrary = true }
                  .sheet(isPresented: $showLibrary) { ResourceShelf() }
                ForEach(PrayerGuide.guides.filter { $0.school == school }) { guide in
                  let index = guide.savedIndex(key)
                  card(guide.title + guide.lengthLabel, index >= guide.steps.count ? t("academy.doneRepeat") : t("academy.stepNamed", ["n": index + 1, "count": guide.steps.count, "title": guide.steps[index].title])) {
                    LocalStore.set(guide.id, for: key + ".last." + school)
                    activeID = guide.id
                  }
                  if guide.id == "abdest" {
                    ForEach(["gusul", "teyemmum"], id: \.self) { kind in
                      let done = LocalStore.string(key + ".purity." + school + "." + kind) == "1"
                      card(t("shortStudy." + kind), t(done ? "shortStudy.complete" : "shortStudy." + kind + "Note")) { focus = kind }
                    }
                  }
                }
                Text(t("academy.sources")).font(.footnote).foregroundStyle(tokens.textSecondary)
              } else {
                if let user=AuthStore.shared.user { PlusEntry(id:user.id).id(user.id) }
                LearnStart(storage: key, guides: PrayerGuide.guides.filter { $0.school == school }) { destination, resume in
                  resumeMemory = resume && destination == "memory"
                  choose(destination)
                  if destination == "prayer", resume {
                    activeID = LocalStore.string(key + ".last." + school)
                  }
                }
              }
            }.padding(16).padding(.bottom, 90)
          }.id(active?.id ?? focus ?? "start")
        }
      }.learnBackground(fullPattern: true).toolbar(.hidden, for: .navigationBar)
        // Dışta: mezhep değişip rehber kaybolunca da çalışsın.
        .onChange(of: school) { _, value in
          LocalStore.set(value, for: key + ".school")
          if let id = activeID {
            if active == nil { activeID = nil; watching = false }
            else { LocalStore.set(id, for: key + ".last." + value) }
          }
        }
        .onChange(of: woman) { _, value in
          LocalStore.set(value ? "woman" : "man", for: key + ".illustration")
        }
    }
  }

  private var preferences: some View { PrayerPreferences(school: $school, woman: $woman) }

  private func back() {
    if watching { watching = false }
    else if active != nil { activeID = nil }
    else if focus == "gusul" || focus == "teyemmum" { focus = "prayer" }
    else if focus != nil { choose(nil) }
  }

  private func choose(_ value: String?) {
    focus = value
    if let value { LocalStore.set(value, for: key) }
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.title.bold()).foregroundStyle(tokens.textPrimary)
  }

  private func card(_ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack {
        VStack(alignment: .leading, spacing: 7) {
          Text(title).font(.headline).foregroundStyle(tokens.textPrimary)
          Text(subtitle).font(.subheadline).foregroundStyle(tokens.textSecondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Ionicon("chevron-forward", size: 20, color: tokens.learn.accent)
      }.multilineTextAlignment(.leading).padding(20)
        .background(tokens.learn.card, in: .rect(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(tokens.gold, lineWidth: 1))
    }.buttonStyle(PressableStyle())
  }
}

private struct PrayerPreferences: View {
  private enum Field: String, Identifiable {
    case school, gender
    var id: String { rawValue }
    var icon: String { self == .school ? "book-outline" : "person-outline" }
    var title: String { t("academy." + rawValue) }
  }

  @Binding var school: String
  @Binding var woman: Bool
  @Environment(\.tokens) private var tokens
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var open: Field?
  private var look: LearnLook { tokens.learn }
  private var schools: [PrayerGuide] { PrayerGuide.schools }

  var body: some View {
    let stacked = typeSize >= .xxLarge
    let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
    layout {
      field(.school)
      if stacked {
        look.goldLight.opacity(0.45).frame(height: 1).padding(.horizontal, 18)
      } else {
        look.goldLight.opacity(0.45).frame(width: 1, height: 42)
      }
      field(.gender)
    }
    .background(look.hero, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.gold, lineWidth: 1))
    .sheet(item: $open) { item in
      choices(item)
        .presentationDetents([.height(item == .school ? 386 : 252), .large])
        .presentationDragIndicator(.visible)
    }
  }

  private func value(_ item: Field) -> String {
    if item == .gender { return t(woman ? "academy.woman" : "academy.man") }
    return schools.first { $0.school == school }?.schoolName ?? AcademyText.text("Hanefî")
  }

  private func field(_ item: Field) -> some View {
    Button {
      Haptics.impact(.light)
      open = item
    } label: {
      HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Ionicon(item.icon, size: 16, color: look.goldLight)
            Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(look.goldLight)
          }
          Text(value(item)).font(.title3.bold()).foregroundStyle(look.heroInk)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Ionicon("chevron-down", size: 18, color: look.heroInk)
      }.padding(.horizontal, 18).padding(.vertical, 15).contentShape(Rectangle())
    }.buttonStyle(PressableStyle())
      .accessibilityLabel(item.title).accessibilityValue(value(item))
  }

  private func choices(_ item: Field) -> some View {
    let values = item == .school ? schools.map(\.schoolName) : [t("academy.man"), t("academy.woman")]
    return VStack(spacing: 0) {
      HStack {
        Text(item.title).font(.title3.bold()).foregroundStyle(look.ink)
        Spacer()
        Button { open = nil } label: {
          Ionicon("close", size: 19, color: look.ink).frame(width: 34, height: 34)
            .background(look.chip, in: .circle)
        }.accessibilityLabel(t("common.close"))
      }.padding(.horizontal, 18).padding(.top, 24).padding(.bottom, 12)
      Divider()
      ScrollView {
        VStack(spacing: 9) {
          ForEach(values.indices, id: \.self) { index in
            LearnChoiceRow(title: values[index], chosen: values[index] == value(item)) {
              if item == .school { school = schools[index].school }
              else { woman = index == 1 }
              open = nil
            }
          }
        }.padding(16)
      }
    }.background(look.canvas.ignoresSafeArea())
  }
}

private struct PrayerPractice: View {
  @State private var compare = false
  @Environment(\.tokens) private var tokens
  let guide: PrayerGuide
  let key: String
  let close: () -> Void
  let scroll: ScrollViewProxy
  let woman: Bool
  @State private var index: Int

  let openLesson: (String) -> Void
  init(guide: PrayerGuide, key: String, close: @escaping () -> Void, scroll: ScrollViewProxy, woman: Bool, openLesson: @escaping (String) -> Void) {
    self.openLesson = openLesson
    self.guide = guide
    self.woman = woman
    self.key = guide.progressKey(key)
    self.close = close
    self.scroll = scroll
    _index = State(initialValue: guide.savedIndex(key))
  }

  var body: some View {
    let count = guide.steps.count
    Text(t("academy.schoolGuide", ["school": guide.schoolName])).font(.subheadline).foregroundStyle(tokens.textSecondary)
    if guide.rakats != nil {
      Text(t("academy.movements")).font(.headline).foregroundStyle(tokens.textPrimary)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          ForEach(guide.steps.indices, id: \.self) { n in
            Button("\(n + 1) · " + guide.steps[n].title) { move(n) }
              .padding(14).foregroundStyle(index == n ? tokens.accent : tokens.textPrimary)
              .background(index == n ? tokens.accent.opacity(0.12) : tokens.surface, in: Capsule())
          }
        }
      }
    }
    ProgressView(value: Double(min(index + 1, count)), total: Double(count)).tint(tokens.learn.accent)
    VStack(alignment: .leading, spacing: 16) {
      if index < count {
        let step = guide.steps[index].presented(woman: woman)
        if let number = step.rakat, guide.rakats != nil {
          Text(guide.position(number)).font(.subheadline.bold()).foregroundStyle(tokens.textSecondary)
        }
        Text(t("academy.step", ["n": index + 1, "count": count])).font(.headline).foregroundStyle(tokens.learn.accent)
        Text(step.title).font(.title2.bold())
        PrayerMedia(step: step).id("\(index)-\(woman)")
        Text(step.body).font(.title3).lineSpacing(5)
        if guide.rakats != nil {
          Button(t(compare ? "academy.compareClose" : "academy.compare")) { compare.toggle() }
            .foregroundStyle(tokens.accent).frame(minHeight: 46)
          if compare {
            ForEach(PrayerGuide.guides.filter { $0.id == guide.id }, id: \.school) { variant in
              Text(variant.schoolName).font(.headline).foregroundStyle(tokens.accent)
              if let other = variant.steps.first(where: { $0.title == step.title && $0.rakat == step.rakat })?.presented(woman: woman) {
                LearnLottie(name: other.diagram).frame(width: 124, height: 124).id(other.diagram).frame(maxWidth: .infinity)
                Text(other.body).lineSpacing(4)
              } else { Text(t("academy.compareMissing")) }
            }
          }
        }
        if let ids = step.study {
          RelatedMemory(ids: ids, open: openLesson)
        }
        LearnButton(title: t(index + 1 == count ? "academy.finishLesson" : "academy.nextStep")) { move(index + 1) }
      } else {
        Text(t("academy.lessonDone")).font(.title2.bold())
        if guide.rakats != nil { AfterPrayer() }
        LearnButton(title: t("academy.backToLessons"), action: close)
        Button(t("academy.studyAgain")) { move(0) }
      }
      if index > 0 && index < count { Button(t("academy.previousStep")) { move(index - 1) } }
    }.foregroundStyle(tokens.textPrimary).padding(20).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.learn.card, in: .rect(cornerRadius: 22))
  }

  private func move(_ next: Int) {
    scroll.scrollTo("guide-top", anchor: .top)
    index = next
    LocalStore.set(String(next), for: key)
    LearnSync.shared.changed()
  }
}

private struct PrayerMedia: View {
  let step: PrayerGuide.Step
  @Environment(\.scenePhase) private var phase
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var voice = PrayerVoice()
  @State private var replay = 0
  @State private var repeatLeft = 0
  /// Anlatım sesi yalnız Türkçede; öbür dillerde ses düğmeleri görünmez.
  private var voiced: Bool { Localizer.shared.language == .tr && DiyanetPackStore.shared.isReady(.prayer) }
  private func stopRepeating() {
    repeatLeft = 0
    voice.onEnd = nil
    voice.stop()
  }

  var body: some View {
    VStack(spacing: 6) {
      if voiced {
        Button(repeatLeft == 0 ? t("academy.listenRepeat") : t("academy.stopLeft", ["count": repeatLeft])) {
          if repeatLeft > 0 { stopRepeating() }
          else {
            voice.stop()
            repeatLeft = 3
            voice.onEnd = { repeatLeft = max(0, repeatLeft - 1) }
            voice.toggle(step.audio)
          }
        }.frame(minHeight: 44).foregroundStyle(tokens.accent)
          .task(id: repeatLeft) {
            guard (1...2).contains(repeatLeft) else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && phase == .active { voice.toggle(step.audio) }
          }
      }
      LearnLottie(name: step.diagram).frame(width: 160, height: 160).id(replay)
      HStack(spacing: 20) {
        if voiced {
          if voice.available {
            Button(t(voice.playing ? "academy.stop" : "academy.listen"), systemImage: voice.playing ? "stop.fill" : "speaker.wave.2.fill") {
              repeatLeft = 0
              voice.onEnd = nil
              voice.toggle(step.audio)
            }.frame(minHeight: 44)
          } else {
            Text(t("academy.voiceUnavailable")).font(.footnote)
          }
        }
        if !reduce {
          Button(t("academy.showAgain"), systemImage: "arrow.clockwise") { replay += 1 }.frame(minHeight: 44)
        }
      }.font(.subheadline.bold()).foregroundStyle(tokens.learn.accent)
    }.frame(maxWidth: .infinity)
      .onDisappear { stopRepeating() }
      .onChange(of: phase) { _, value in if value != .active { stopRepeating() } }
  }
}

private struct PrayerAudioDownload: View {
  @Environment(\.tokens) private var tokens
  private let store = DiyanetPackStore.shared

  var body: some View {
    let state = store.state(.prayer)
    switch state {
    case .downloading(let fraction):
      ProgressView(value: fraction).tint(tokens.learn.accent)
      Button(t("academy.downloading", ["percent": LearnCourseCard.percentText(fraction)])) { store.cancel(pack: .prayer) }
        .foregroundStyle(tokens.learn.ink).frame(minHeight: 44)
    case .verifying, .extracting:
      ProgressView(t("academy.unpacking"))
    case .ready:
      EmptyView()
    case .missing, .failed:
      if let info = store.packs[.prayer] {
        if case .failed = state { Text(t("academy.packFailed")).foregroundStyle(tokens.learn.muted) }
        LearnButton(title: t(state == .missing ? "academy.downloadVoice" : "academy.tryAgain") + " · " + info.sizeLabel) {
          store.download(pack: .prayer)
        }
        Text(t("academy.packNote"))
          .font(.footnote).foregroundStyle(tokens.learn.muted)
      } else { Text(t("academy.packMissing")) }
    }
  }
}

@MainActor @Observable
private final class PrayerVoice: NSObject, AVAudioPlayerDelegate {
  // Both illustration variants use downloaded Turkish Muhammet Yolcu clips. Never fall back to system speech.
  private var player: AVAudioPlayer?
  private var clock: SilentClock?
  private var silentTask: Task<Void, Never>?
  private(set) var available = true
  private(set) var paused = false
  var elapsed: TimeInterval { player?.currentTime ?? clock?.elapsed() ?? 0 }
  var duration: TimeInterval { player?.duration ?? clock?.duration ?? 0 }
  var onEnd: (() -> Void)?
  private(set) var speed: Float = 1
  func changeSpeed(_ rate: Float) {
    speed = rate
    player?.rate = rate
    clock?.setSpeed(Double(rate))
    scheduleSilentEnd()
  }
  private var muted = false
  func setMuted(_ value: Bool) { muted = value; player?.volume = value ? 0 : 1 }

  func pause() {
    guard playing else { return }
    player?.pause()
    clock?.pause()
    silentTask?.cancel()
    paused = true
  }

  func resume() {
    guard paused else { return }
    if clock != nil {
      clock?.resume()
      paused = false
      scheduleSilentEnd()
    } else if let player {
      paused = !player.play()
    }
  }
  var playing: Bool { player != nil || clock != nil }

  /// Sessiz adım: ses dosyası yok, süre saatten gelir.
  func silent(duration: TimeInterval, fraction: Double = 0, startPaused: Bool = false) {
    stop()
    available = true
    paused = startPaused
    clock = SilentClock(duration: duration, fraction: fraction, speed: Double(speed), paused: startPaused)
    scheduleSilentEnd()
  }

  private func scheduleSilentEnd() {
    silentTask?.cancel()
    guard !paused, let wait = clock?.remaining() else { return }
    silentTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(wait))
      guard !Task.isCancelled, let self else { return }
      clock = nil
      onEnd?()
    }
  }

  func toggle(_ clip: String, fraction: Double = 0, startPaused: Bool = false) {
    if playing { stop(); return }
    available = true
    paused = false
    guard clip.hasPrefix("muhammet-yolcu-"),
          let url = DiyanetSound.url("diyanet/prayer/\(clip).mp3"),
          let audio = try? AVAudioPlayer(contentsOf: url) else { available = false; return }
    audio.delegate = self
    audio.volume = muted ? 0 : 1
    audio.enableRate = true
    audio.rate = speed
    audio.currentTime = audio.duration * fraction
    paused = startPaused
    guard startPaused ? audio.prepareToPlay() : audio.play() else { available = false; return }
    player = audio
  }

  func stop() {
    paused = false
    player?.stop()
    player = nil
    silentTask?.cancel()
    silentTask = nil
    clock = nil
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    ended(ObjectIdentifier(player), success: flag)
  }

  nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    ended(ObjectIdentifier(player), success: false)
  }

  private nonisolated func ended(_ id: ObjectIdentifier, success: Bool) {
    Task { @MainActor [weak self] in
      guard let self, let active = player, ObjectIdentifier(active) == id else { return }
      player = nil
      available = success
      if success { onEnd?() }
    }
  }
}

// Viewing is independent of the lesson cursor and completion status.
struct PrayerFilm: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.scenePhase) private var phase
  @Environment(\.accessibilityReduceMotion) private var reduce
  let guide: PrayerGuide
  let woman: Bool
  let close: () -> Void
  @State private var voice = PrayerVoice()
  @State private var index = 0
  @State private var finished = false
  @State var muted = false
  @State private var previousIdle = false

  private var running: Bool { voice.playing && !voice.paused }
  private var count: Int { guide.steps.count }

  var body: some View {
    let step = guide.steps[index].presented(woman: woman)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("\(guide.schoolName) · \(t(woman ? "academy.woman" : "academy.man"))")
        Spacer()
        Text(guide.position(step.rakat ?? 1))
      }.font(.subheadline.bold()).foregroundStyle(tokens.textSecondary)
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { _ in
        let elapsed = voice.elapsed
        let duration = max(voice.duration, 0.01)
        let progress = finished ? 1 : min(1, elapsed / duration)
        let offset = index == count - 1 ? 90 * progress : min(90, elapsed * 30)
        let frame = Double(step.motion ?? 0) + (reduce || finished ? 90 : offset)
        VStack(spacing: 12) {
          LottieView(animation: .named(woman ? "learn_prayer_flow_woman" : "learn_prayer_flow_man", subdirectory: "lottie"))
            .configuration(LottieConfiguration(renderingEngine: .mainThread))
            .currentFrame(frame)
            .aspectRatio(340 / 220.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
          PlaybackStrip(fraction: (Double(index) + progress) / Double(count), speed: voice.speed,
            label: { "\(min(count, 1 + Int($0 * Double(count)))) / \(count)" },
            seek: { fraction in
              let target = PrayerGuide.playbackPosition(fraction, count: count)
              play(target.index, fraction: target.offset, paused: voice.paused)
            }, changeSpeed: voice.changeSpeed)
        }
      }
      HStack {
        Text(finished ? t("academy.filmDone") : step.title).font(.title3.bold())
        Spacer()

      }
      HStack(spacing: 12) {
        Button { play(0) } label: { Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44) }
          .accessibilityLabel(t("academy.fromStart"))
        LearnButton(title: t(finished ? "academy.watchAgain" : !voice.available ? "academy.tryAgain" : running ? "academy.pause" : "academy.continue")) {
          if finished { play(0) }
          else if !voice.available { play(index) }
          else if running { voice.pause() }
          else { voice.resume() }
        }
        if Localizer.shared.language == .tr {
          Button {
            muted.toggle()
            voice.setMuted(muted)
          } label: { Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 44, height: 44) }
            .accessibilityLabel(t(muted ? "academy.soundOn" : "academy.soundOff"))
        }
      }.foregroundStyle(tokens.learn.accent)
      if !voice.available { Text(t("academy.recordingFailed")) }
      Text(step.body).font(.body).lineSpacing(4)
      if finished { AfterPrayer() }
      Button(t("academy.stepByStep"), action: close).foregroundStyle(tokens.learn.accent).frame(minHeight: 44)
      Text(t("academy.preview")).font(.footnote).foregroundStyle(tokens.textSecondary)
    }.foregroundStyle(tokens.textPrimary)
      .onAppear {
        previousIdle = UIApplication.shared.isIdleTimerDisabled
        voice.onEnd = {
          if index + 1 < count { play(index + 1) }
          else { finished = true }
        }
        play(0)
      }
      .onChange(of: running) { _, playing in UIApplication.shared.isIdleTimerDisabled = playing || previousIdle }
      .onChange(of: phase) { _, next in if next != .active { voice.pause() } }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
        if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
          voice.pause()
        }
      }
      .onDisappear {
        voice.onEnd = nil
        voice.stop()
        UIApplication.shared.isIdleTimerDisabled = previousIdle
      }
  }

  private func play(_ target: Int, fraction: Double = 0, paused: Bool = false) {
    voice.stop()
    index = target
    finished = false
    voice.setMuted(muted)
    let step = guide.steps[target].presented(woman: woman)
    if Localizer.shared.language == .tr { voice.toggle(step.audio, fraction: fraction, startPaused: paused) }
    else { voice.silent(duration: SilentClock.duration(for: step.body), fraction: fraction, startPaused: paused) }
  }
}

private struct PurityStudy: View {
  @Environment(\.tokens) private var tokens
  let kind, school, storage: String
  let close: () -> Void
  private func copy(_ field: String) -> String { t("shortStudy." + kind + "Guide." + field) }

  var body: some View {
    let look = tokens.learn
    Text(t("shortStudy.pending")).font(.footnote).foregroundStyle(look.muted)
    ForEach(1...4, id: \.self) { n in
      VStack(alignment: .leading, spacing: 8) {
        Text("\(n). " + copy("title\(n)")).font(.headline).foregroundStyle(look.done)
        Text(copy((n == 2 || n == 3 ? school : "body") + String(n))).foregroundStyle(look.ink).lineSpacing(4)
      }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(look.card, in: .rect(cornerRadius: 20))
    }
    if let url = URL(string: "https://islamansiklopedisi.org.tr/" + kind) {
      Link(t("shortStudy.source"), destination: url).font(.footnote).foregroundStyle(look.done)
    }
    LearnButton(title: t("academy.finishLesson")) {
      LocalStore.set("1", for: storage + ".purity." + school + "." + kind)
      LearnSync.shared.changed()
      close()
    }
  }
}

private struct AfterPrayer: View {
  var body: some View {
    if AppControlStore.shared.isOn("dhikr") {
      LearnButton(title: t("academy.toDhikr")) {
        NotificationCenter.default.post(name: Notification.Name("salah.find.tab"), object: RootView.Tab.home)
        HomeNavigation.shared.path.append(.dhikr)
      }
    }
  }
}
