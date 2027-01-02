import Foundation

/// Ezber ve namaz rehberi ilerlemesi (`@salah_learn_focus_v1_<kullanıcı>.…` anahtarları) ders kayıtları gibi hesaba eşitlenir:
/// kayıt anahtarı `focus:<ek>`. Kalınan yer `bestRatio` = adım / 1000, bitenler `passed`. Birleşmede en ileri olan kazanır.
/// Son çalışılan kurs da burada: `course.<bölüm>` = seçildiği an (saniye), en yeni olan geçerli (`bestRatio` = an / 10^10).
/// Android `LearnFocusSync` ile aynı biçim. Mezhep ve görsel tercihi ilerleme değildir, gönderilmez.
enum LearnFocusSync {
  static let prefix = "focus:"
  static let scale = 1000.0
  static let coursePrefix = "course."
  /// Plan başlangıcı: `plan.<aşama>` = seçildiği an (saniye), `course.` ile aynı düzen.
  static let planPrefix = "plan."

  static func base(_ user: String) -> String { "@salah_learn_focus_v1_\(user)" }

  private static func isFlag(_ name: String) -> Bool { name.hasPrefix("purity.") || name.hasSuffix(".done") }
  private static func isProgress(_ name: String) -> Bool {
    !name.isEmpty && name.count <= 110 && !["school", "illustration", "memory.last"].contains(name) && !name.hasPrefix("last.")
  }

  /// Değeri "seçildiği an" olan kayıtlar (ilerleme değil, seçim).
  private static func isChoice(_ name: String) -> Bool { name.hasPrefix(coursePrefix) || name.hasPrefix(planPrefix) }

  private static func scale(_ name: String) -> Double { isChoice(name) ? 1e10 : scale }

  /// En son seçilen plan başlangıcı; kayıt yoksa nil.
  static func latestPlan(_ local: [String: String]) -> String? {
    local.compactMap { name, value -> (String, Int)? in
      guard name.hasPrefix(planPrefix), let at = Int(value) else { return nil }
      return (String(name.dropFirst(planPrefix.count)), at)
    }.max { ($0.1, $0.0) < ($1.1, $1.0) }?.0
  }

  /// En son çalışılan kurs; kayıt yoksa nil.
  static func latestCourse(_ local: [String: String]) -> LearnSection? {
    local.compactMap { name, value -> (LearnSection, Int)? in
      guard name.hasPrefix(coursePrefix), let at = Int(value), let section = LearnSection(rawValue: String(name.dropFirst(coursePrefix.count))) else { return nil }
      return (section, at)
    }.max { ($0.1, $0.0.rawValue) < ($1.1, $1.0.rawValue) }?.0
  }

  /// Yerel değerleri (ek -> değer) ders kayıtlarına katar; ilerleyen kaydın günü `today` olur.
  static func merge(_ local: [String: String], into lessons: [String: LearnLessonRecord], today: String) -> [String: LearnLessonRecord] {
    var out = lessons
    for (name, value) in local where isProgress(name) {
      var r = out[prefix + name] ?? LearnLessonRecord()
      if isFlag(name) {
        guard value == "1", r.status != .passed else { continue }
        r.status = .passed
        r.bestScore = 1
      } else {
        guard let step = Int(value), step > 0 else { continue }
        let ratio = min(1, Double(step) / scale(name))
        guard ratio > r.bestScore + 1e-12 else { continue }
        if r.status == .notStarted { r.status = .inProgress }
        r.bestScore = ratio
      }
      r.lastDate = today
      out[prefix + name] = r
    }
    return out
  }

  /// Hesaptaki kayıtlardan yerele yazılacak değerler: yalnız daha ileri olanlar; yeni cihazda son çalışılan ezber ve mezhep de bulunur.
  static func updates(_ lessons: [String: LearnLessonRecord], local: [String: String]) -> [String: String] {
    var out: [String: String] = [:]
    let entries = lessons.filter { $0.key.hasPrefix(prefix) }.map { (name: String($0.key.dropFirst(prefix.count)), record: $0.value) }
      .filter { isProgress($0.name) }.sorted { ($0.record.lastDate, $0.name) > ($1.record.lastDate, $1.name) }
    for (name, r) in entries {
      if isFlag(name) {
        if r.status == .passed, local[name] != "1" { out[name] = "1" }
      } else {
        let step = Int((r.bestScore * scale(name)).rounded())
        if step > max(0, local[name].flatMap(Int.init) ?? 0) { out[name] = String(step) }
      }
    }
    if local["memory.last"] == nil,
      let last = entries.first(where: { e in
        e.name.hasPrefix("memory.") && !isFlag(e.name) && lessons[prefix + e.name + ".done"]?.status != .passed
      })
    { out["memory.last"] = String(last.name.dropFirst("memory.".count)) }
    if local["school"] == nil, let guide = entries.first(where: { !$0.name.hasPrefix("memory.") && !isChoice($0.name) }) {
      let parts = guide.name.split(separator: ".").map(String.init)
      let school = parts[0] == "purity" ? (parts.count > 2 ? parts[1] : "hanafi") : parts.count > 1 && parts[1] != "v2" ? parts[0] : "hanafi"
      out["school"] = school
    }
    return out
  }

  // Cihaz deposu

  static func read(_ user: String) -> [String: String] { LocalStore.entries(prefix: base(user) + ".") }
  static func write(_ values: [String: String], user: String) { for (name, value) in values { LocalStore.set(value, for: base(user) + "." + name) } }
  /// İlerlemeyi siler; mezhep ve görsel tercihi kalır.
  static func clear(_ user: String) {
    for name in read(user).keys where name != "school" && name != "illustration" { LocalStore.set(nil, for: base(user) + "." + name) }
  }
}
