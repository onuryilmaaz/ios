import AVFoundation
import Foundation
import Observation

// MARK: - Ses

/// Ders adımının sesi: uzak adres, pakete giren dosya (klasörlü ya da düz) ya da indirilen Diyanet ses paketindeki yol (`diyanet/...m4a`).
enum LearnAudio: Equatable, Sendable {
  case remote(URL)
  case local(String)
  case diyanet(String)

  var localURL: URL? {
    guard case .local(let path) = self else { return nil }
    let name = (path as NSString).lastPathComponent
    let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
    let folder = (path as NSString).deletingLastPathComponent
    if !folder.isEmpty, let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: folder) { return url }
    return Bundle.main.url(forResource: base, withExtension: ext)
  }

  var url: URL? {
    switch self {
    case .remote(let url): url
    case .local: localURL
    case .diyanet(let path): DiyanetSound.url(path)
    }
  }

  /// Ses paketi indirilmediği için çalınamayan Diyanet sesi.
  var needsPack: Bool {
    guard case .diyanet = self else { return false }
    return url == nil
  }
}

/// Dinle düğmeleri için tek çalıcı.
@MainActor
@Observable
final class LearnAudioPlayer {
  static let shared = LearnAudioPlayer()
  private(set) var playing: LearnAudio?
  private(set) var failed = false
  @ObservationIgnored private var player: AVPlayer?
  @ObservationIgnored private var endObserver: NSObjectProtocol?

  func play(_ audio: LearnAudio) {
    stop()
    guard let url = audio.url else { failed = true; return }
    failed = false
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setActive(true)
    var source = url
    if !url.isFileURL {
      // Kelime sesi: önbellekte varsa oradan, yoksa akıştan çal ve arkada indir.
      if let hit = LearnWordAudio.cached(url) { source = hit } else { LearnWordAudio.prefetch(url) }
    }
    let item = AVPlayerItem(url: source)
    player = AVPlayer(playerItem: item)
    playing = audio
    endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.playing = nil }
    }
    player?.play()
  }

  func stop() {
    player?.pause()
    player = nil
    playing = nil
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    endObserver = nil
  }
}

// MARK: - Adımlar

/// Ayet içindeki bir kelime: tecvid sınıflı parçalar (sınıfsız ayette tek parça).
struct LearnVerseWord: Equatable, Sendable {
  var segments: [TajweedSegment]
  var text: String { segments.map(\.text).joined() }
  /// Kelimedeki tecvid sınıfları (tecvid HTML sınıf adı).
  var classes: Set<String> { Set(segments.compactMap { $0.rule == "end" ? nil : $0.rule }) }
}

/// Ders ve tekrar kartlarında gösterilen ayet: tecvid renkleri yalnız `highlight` sınıflarında görünür.
struct LearnVerse: Equatable, Sendable {
  var surah: Int
  var ayah: Int
  var words: [LearnVerseWord]
  /// Renkli gösterilecek tecvid sınıfları (boşsa düz metin).
  var highlight: Set<String> = []
  /// Kelimeler ayrı kutular olarak (Kelimeler dersleri) ya da akan metin olarak (Tecvid).
  var chips = false
  /// Kutu kipinde bu dersin yeni kelimeleri (kelime sırası, 0'dan).
  var marked: Set<Int> = []
  var translation: String?
  var showsAudio = true
  var ref: TopicRef { TopicRef(s: surah, a: ayah) }
}

/// Bilgi adımı: başlık, metin, isteğe bağlı Arapça (Kur'an yazı tipi), ses ve ayet.
struct LearnInfoStep: Equatable, Sendable {
  var id: String
  var title: String
  var text: String
  var arabic: String?
  var audio: LearnAudio?
  var verse: LearnVerse? = nil
  /// Kelime kartında Arapçanın altındaki Latin okunuş (hep soldan sağa).
  var reading: String? = nil
  /// Arapça yazı boyutu (kelime kartında büyük).
  var arabicSize: Double = 30
}

/// Diyanet karosu: dokununca sesi çalar. İçerik Arapça (Kur'an yazı tipi), düz metin (başlık ve açıklama karoları), paket içi görsel ya da yalnız ses simgesi.
struct LearnTile: Equatable, Sendable, Identifiable {
  enum Content: Equatable, Sendable {
    /// `marked`: odak harfi `{}` içinde işaretli yazı (aynı metin).
    case arabic(String, marked: String?)
    case label(String)
    /// `diyanet-img/` altı göreli görsel yolu; karma karoda yanında açıklama metni olabilir.
    case image(String, label: String?)
    case speaker
  }
  var id: String
  var content: Content
  var header: Bool
  var audio: LearnAudio?
}

struct LearnTileRow: Equatable, Sendable, Identifiable {
  var id: String
  var tiles: [LearnTile]
  /// Diyanet'te gri (vurgulu) satır.
  var highlighted: Bool
  /// "Ritmik oku": satırı baştan sona çalar.
  var ritmik: LearnAudio?
}

/// Sure ya da alıştırma ayeti satırı; `words` doluysa kelimeler ayrı dokunulur (sesleri farklıysa).
struct LearnTileVerse: Equatable, Sendable, Identifiable {
  var id: String
  var number: Int?
  var arabic: String
  var audio: LearnAudio?
  var words: [LearnTile]
}

struct LearnTileGroup: Equatable, Sendable, Identifiable {
  var id: String
  var title: String?
  var titleAudio: LearnAudio?
  var preNote: String?
  var preNoteAudio: LearnAudio?
  var note: String?
  var noteAudio: LearnAudio?
  /// Bütün grubu ritmik okuyan ses.
  var ritmik: LearnAudio?
  var reference: String?
  var rows: [LearnTileRow]
  var verses: [LearnTileVerse]
  var footerVerses: [LearnTileVerse]
}

/// Diyanet alt dersi: başlık (isteğe bağlı başlık görseliyle), açıklama (`**kalın**`, `⟦red:x⟧`, `⟦img:...⟧`), açıklama sesi ve karo grupları. Skora girmez; "Devam" ya da "Okundu" ile geçilir.
struct LearnTileBoardStep: Equatable, Sendable {
  var id: String
  var title: String
  var titleImage: String? = nil
  var description: String?
  var descriptionAudio: LearnAudio?
  var groups: [LearnTileGroup]
}

struct LearnChoiceOption: Equatable, Sendable {
  var text: String?
  var arabic: String?
  /// `text` Latin okunuş: arayüz sağdan sola da olsa soldan sağa yazılır.
  var latin = false
}

/// Seçenekli soru: 2 ile 4 seçenek, `correct` seçenek indeksi.
struct LearnChoiceStep: Equatable, Sendable {
  var id: String
  var prompt: String
  var arabic: String?
  var audio: LearnAudio?
  var options: [LearnChoiceOption]
  var correct: Int
  var verse: LearnVerse? = nil
  /// Soru açılınca sesi kendiliğinden çal.
  var autoplay = false
  /// Cevaplanınca çalınan ve düğmesi görünen ses (cevaptan önce gösterilmez).
  var revealAudio: LearnAudio? = nil
  /// Cevaptan sonra görünen ipucu satırı.
  var tip: String? = nil
  /// false: puana girmez ve yanlışsa sona eklenmez (hatırlama soruları).
  var scored = true
  /// Vakti gelmiş tekrar kartı: ilk denemenin sonucu desteye işlenir.
  var reviewCardID: String? = nil
  /// Seçenekler iki sütun.
  var grid = false

  var isValid: Bool { (2...4).contains(options.count) && options.indices.contains(correct) }
}

/// Ayette kelimeye dokunma sorusu: `targets` doğru kelimelerin sırası (0'dan). Doğru olunca hedef sınıf renkli gösterilir.
struct LearnTapInVerseStep: Equatable, Sendable {
  var id: String
  var prompt: String
  var verse: LearnVerse
  var targets: Set<Int>

  var isValid: Bool { !targets.isEmpty && targets.allSatisfy { verse.words.indices.contains($0) } }
}

/// Kaydet ve karşılaştır: Arapça metin, kâri sesi, kullanıcının kısa kaydı. Değerlendirme yok, skora girmez.
struct LearnListenRepeatStep: Equatable, Sendable {
  var id: String
  var prompt: String
  var arabic: String
  var audio: LearnAudio?
  var verse: LearnVerse? = nil
  /// Kâri sesi yerine sırayla çalınan kelime sesleri (uzun ayetin parçası).
  var wordAudios: [LearnAudio] = []
  /// Kayıt karşılaştırması (ReciteCheck) gösterilir mi (yalnız tam ayet).
  var canCheck = true
  /// Okuma dersinin "Oku" adımı: kartsız, ayet büyük.
  var isReading = false
}

/// Sonraki fazlar için ayrılmış adım türü (ekranı yok; motor bunu atlar).
struct LearnReciteStep: Equatable, Sendable {
  var id: String
  var prompt: String
  var surah: Int
  var ayah: Int
}

enum LearnStep: Equatable, Identifiable, Sendable {
  case info(LearnInfoStep)
  case choice(LearnChoiceStep)
  case tapInVerse(LearnTapInVerseStep)
  case listenRepeat(LearnListenRepeatStep)
  case tileBoard(LearnTileBoardStep)
  case recite(LearnReciteStep)
  case verseWords(LearnVerseWordsStep)
  case spell(LearnSpellStep)
  case match(LearnMatchStep)
  case order(LearnOrderStep)

  var id: String {
    switch self {
    case .tileBoard(let s): s.id
    case .info(let s): s.id
    case .choice(let s): s.id
    case .tapInVerse(let s): s.id
    case .listenRepeat(let s): s.id
    case .recite(let s): s.id
    case .verseWords(let s): s.id
    case .spell(let s): s.id
    case .match(let s): s.id
    case .order(let s): s.id
    }
  }

  /// Bu fazda ekranı olan türler. Diğerleri oturumda atlanır.
  var isPlayable: Bool {
    switch self {
    case .info, .listenRepeat, .tileBoard: true
    case .choice(let s): s.isValid
    case .tapInVerse(let s): s.isValid
    case .recite: false
    case .verseWords(let s): !s.words.isEmpty
    case .spell(let s): !s.syllables.isEmpty
    case .match(let s): s.words.count > 1
    case .order(let s): s.words.count > 1
    }
  }

  /// Seçenek cevaplanmadan geçilemeyen adım.
  var isQuestion: Bool {
    switch self {
    case .choice(let s): s.isValid
    case .tapInVerse(let s): s.isValid
    default: false
    }
  }

  /// Skora giren (ilk denemede doğru sayılan) adım.
  var isScored: Bool {
    if case .choice(let s) = self, !s.scored { return false }
    return isQuestion
  }

  /// Kendi içinde bitirilmeden geçilemeyen puansız adım.
  var needsCompletion: Bool {
    switch self {
    case .spell, .match, .order: true
    default: false
    }
  }
}

/// Bölüm sağlayıcısının ürettiği ders: sıralı adımlar.
struct LearnLesson: Identifiable, Equatable, Sendable {
  var id: String
  var section: LearnSection
  var title: String
  var steps: [LearnStep]
  /// Geçilince tekrar destesine eklenecek kart kimlikleri.
  var reviewCardIDs: [String] = []
  /// Yalnız debug örnek dersi ilerlemeye yazılmaz.
  var recordsProgress = true
  /// Adımın aşaması (adım kimliği ile); boşsa ilerleme çubuğu tek parça.
  var stages: [String: LearnStage] = [:]
  /// Namaz dersi: bitişte "okuyabildiğin kelimeler" satırının suresi.
  var coverageGroup: String? = nil
}

// MARK: - Ders kuralları

enum LearnLessonRules {
  /// İlk denemede doğru oranı bunun altındaysa sonuç ekranı dersi bir kez daha önerir (geçmek için şart değildir).
  static let passThreshold = 0.8

  static func passed(correct: Int, total: Int) -> Bool {
    total == 0 || Double(correct) / Double(total) >= passThreshold - 1e-9
  }

  /// Bölümde sıradaki ders ancak öncekinin geçilmesiyle açılır; ilk ders hep açık.
  static func isUnlocked(_ lessonID: String, order: [String], status: (String) -> LearnLessonStatus) -> Bool {
    guard let index = order.firstIndex(of: lessonID) else { return false }
    return index == 0 || status(order[index - 1]) == .passed
  }
}

struct LearnLessonResult: Equatable, Sendable {
  var correct: Int
  var total: Int
  var duration: TimeInterval
  var ratio: Double { total == 0 ? 1 : Double(correct) / Double(total) }
  var passed: Bool { LearnLessonRules.passed(correct: correct, total: total) }
}

/// Dersin ilerleme durumu: yanlış yapılan soru dersin sonuna bir kez daha eklenir; ilk denemeden doğru sayılır.
@MainActor
@Observable
final class LearnLessonSession {
  let lesson: LearnLesson
  private(set) var queue: [LearnStep]
  private(set) var index = 0
  /// Geçerli soruda seçilen seçenek (cevaplanana kadar nil).
  private(set) var selected: Int?
  private(set) var firstTry: [String: Bool] = [:]
  /// Bitirilen hece, eşleştirme ve sıralama adımları (sıra numarası).
  private var completed = Set<Int>()
  @ObservationIgnored private var requeued = Set<String>()
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private let startedAt: Date
  private(set) var finishedAt: Date?

  init(lesson: LearnLesson, now: @escaping () -> Date = Date.init) {
    self.lesson = lesson
    self.now = now
    startedAt = now()
    queue = lesson.steps.filter(\.isPlayable)
  }

  var current: LearnStep? { queue.indices.contains(index) ? queue[index] : nil }
  var isFinished: Bool { index >= queue.count }
  /// Özgün sorular (tekrar eklenenler sayılmaz).
  var total: Int { lesson.steps.filter(\.isScored).count }
  var correct: Int { firstTry.values.filter { $0 }.count }
  /// 0...1, çubuk için. Sona eklenen tekrar soruları payda büyütür.
  var progress: Double { queue.isEmpty ? 1 : min(1, Double(index) / Double(queue.count)) }

  var canContinue: Bool {
    guard let current else { return false }
    if current.isQuestion { return selected != nil }
    if current.needsCompletion { return completed.contains(index) }
    return true
  }

  /// Puansız etkinlik bitti: "Devam" açılır.
  func completeStep() { completed.insert(index) }

  /// İlerleme çubuğunun parçaları: aşama, geçilen ve toplam adım. Adımı olmayan aşama yoktur.
  var stageProgress: [(stage: LearnStage, done: Int, total: Int)] {
    LearnStage.allCases.compactMap { stage in
      let steps = queue.indices.filter { lesson.stages[queue[$0].id] == stage }
      return steps.isEmpty ? nil : (stage, steps.filter { $0 < index }.count, steps.count)
    }
  }

  /// Seçeneği (ya da dokunulan kelimenin sırasını) işaretler; doğruysa true. Cevaplanmış soruya tekrar cevap verilmez.
  @discardableResult
  func answer(_ option: Int) -> Bool {
    guard selected == nil, let step = current else { return false }
    let right: Bool
    switch step {
    case .choice(let choice):
      guard choice.options.indices.contains(option) else { return false }
      right = option == choice.correct
    case .tapInVerse(let tap):
      guard tap.verse.words.indices.contains(option) else { return false }
      right = tap.targets.contains(option)
    default: return false
    }
    selected = option
    guard step.isScored else { return right }
    if firstTry[step.id] == nil { firstTry[step.id] = right }
    if !right, requeued.insert(step.id).inserted { queue.append(step) }
    return right
  }

  /// Geçerli sorunun doğru cevabı seçildi mi (alt çubuk iletisi için).
  var answeredRight: Bool? {
    guard let selected, let step = current else { return nil }
    switch step {
    case .choice(let choice): return selected == choice.correct
    case .tapInVerse(let tap): return tap.targets.contains(selected)
    default: return nil
    }
  }

  func advance() {
    guard canContinue else { return }
    selected = nil
    index += 1
    if isFinished, finishedAt == nil { finishedAt = now() }
  }

  var result: LearnLessonResult {
    LearnLessonResult(correct: correct, total: total, duration: (finishedAt ?? now()).timeIntervalSince(startedAt))
  }
}
