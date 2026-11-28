import Foundation

/// Okuyuş tanıma: Arapça normalize ve kelime hizalaması. `scratchpad-learn/tanima/align.py` ile birebir aynı mantık
/// (yalnız tamsayı aritmetiği); `align-vectors.json` testleri iki platformda aynı sonucu doğrular.
/// Eşitlikte geri izleme önceliği: eşleşme/ikame, sonra silme (skipped), sonra ekleme (extra).
nonisolated enum ReciteAlign {
  /// "Yakın" eşiği (milli): harf mesafesi / uzun kelime uzunluğu <= 250/1000.
  static let closeThresholdMilli = 250

  enum Status: String, Sendable, Equatable { case correct, close, different, skipped }

  struct Word: Equatable, Sendable {
    var expected: String
    var recognized: String?
    var status: Status
  }

  struct Summary: Equatable, Sendable {
    var correct = 0
    var close = 0
    var different = 0
    var skipped = 0
    var extras = 0
    var expectedCount = 0
    var recognizedCount = 0

    /// "Eşleşti" sayılanlar: tam eşleşme ve yakın kelime.
    var matched: Int { correct + close }
  }

  struct Result: Equatable, Sendable {
    var words: [Word]
    var extras: [String]
    var summary: Summary
  }

  // MARK: - Normalize

  private static let removeRanges: [ClosedRange<UInt32>] = [
    0x0610...0x061A, 0x064B...0x065F, 0x0670...0x0670, 0x06D6...0x06ED, 0x08D3...0x08FF, 0x0640...0x0640,
    0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF...0xFEFF, 0x06DD...0x06DD, 0x06DE...0x06DE, 0x06E9...0x06E9,
  ]

  private static let map: [UInt32: UInt32] = [
    0x0671: 0x0627, 0x0622: 0x0627, 0x0623: 0x0627, 0x0625: 0x0627,  // elif çeşitleri -> ا
    0x0649: 0x064A, 0x06CC: 0x064A,  // ى ی -> ي
    0x0629: 0x0647,  // ة -> ه
    0x0624: 0x0621, 0x0626: 0x0621,  // ؤ ئ -> ء
    0x06A9: 0x0643,  // ک -> ك
  ]

  static func normalizeWord(_ word: String) -> String {
    var out = String.UnicodeScalarView()
    for scalar in word.unicodeScalars {
      var cp = scalar.value
      if removeRanges.contains(where: { $0.contains(cp) }) { continue }
      cp = map[cp] ?? cp
      if (0x0621...0x064A).contains(cp), let s = Unicode.Scalar(cp) { out.append(s) }
    }
    return String(out)
  }

  private static func tokens(_ text: String) -> [String] {
    text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
  }

  /// Metni normalize kelime listesine çevirir (boş kalan belirteçler atılır).
  static func normalize(_ text: String) -> [String] {
    tokens(text).map(normalizeWord).filter { !$0.isEmpty }
  }

  /// Normalize kelimeler ve her birinin ekrandaki özgün (harekeli) yazımı; hizalama sonucundaki `words[i]` ↔ `source[i]`.
  static func normalizedWithSource(_ text: String) -> [(source: String, normalized: String)] {
    tokens(text).compactMap { token in
      let n = normalizeWord(token)
      return n.isEmpty ? nil : (token, n)
    }
  }

  // MARK: - Mesafe

  static func levenshtein(_ a: [UInt32], _ b: [UInt32]) -> Int {
    if a == b { return 0 }
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    for (i, ca) in a.enumerated() {
      var cur = [i + 1]
      for (j, cb) in b.enumerated() {
        cur.append(min(prev[j + 1] + 1, cur[j] + 1, prev[j] + (ca == cb ? 0 : 1)))
      }
      prev = cur
    }
    return prev[b.count]
  }

  private static func scalars(_ s: String) -> [UInt32] { s.unicodeScalars.map(\.value) }

  static func wordDistanceMilli(_ a: String, _ b: String) -> Int {
    let x = scalars(a), y = scalars(b)
    let m = max(x.count, y.count)
    if m == 0 { return 0 }
    return (1000 * levenshtein(x, y)) / m
  }

  static func isClose(_ a: String, _ b: String, thresholdMilli: Int) -> Bool {
    let x = scalars(a), y = scalars(b)
    return levenshtein(x, y) * 1000 <= thresholdMilli * max(x.count, y.count)
  }

  // MARK: - Hizalama

  /// `expected` ve `recognized` ham metin.
  static func align(expected: String, recognized: String, thresholdMilli: Int = closeThresholdMilli) -> Result {
    align(expectedWords: normalize(expected), recognizedWords: normalize(recognized), thresholdMilli: thresholdMilli)
  }

  /// Girdiler zaten normalize kelime listesi.
  static func align(expectedWords ref: [String], recognizedWords hyp: [String], thresholdMilli: Int = closeThresholdMilli) -> Result {
    let n = ref.count, m = hyp.count
    var cost = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    if n > 0 { for i in 1...n { cost[i][0] = i * 1000 } }
    if m > 0 { for j in 1...m { cost[0][j] = j * 1000 } }
    // Çift hesaplamayı önlemek için ikame maliyeti bir kez.
    var sub = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    if n > 0, m > 0 {
      for i in 1...n {
        for j in 1...m {
          sub[i][j] = wordDistanceMilli(ref[i - 1], hyp[j - 1])
          cost[i][j] = min(cost[i - 1][j - 1] + sub[i][j], cost[i - 1][j] + 1000, cost[i][j - 1] + 1000)
        }
      }
    }
    enum Kind { case pair(Int, Int), skip(Int), extra(Int) }
    var i = n, j = m
    var steps: [Kind] = []
    while i > 0 || j > 0 {
      if i > 0, j > 0, cost[i][j] == cost[i - 1][j - 1] + sub[i][j] {
        steps.append(.pair(i - 1, j - 1)); i -= 1; j -= 1
      } else if i > 0, cost[i][j] == cost[i - 1][j] + 1000 {
        steps.append(.skip(i - 1)); i -= 1
      } else {
        steps.append(.extra(j - 1)); j -= 1
      }
    }
    steps.reverse()
    var words: [Word] = []
    var extras: [String] = []
    for step in steps {
      switch step {
      case .pair(let ri, let hi):
        let r = ref[ri], h = hyp[hi]
        let status: Status = r == h ? .correct : isClose(r, h, thresholdMilli: thresholdMilli) ? .close : .different
        words.append(Word(expected: r, recognized: h, status: status))
      case .skip(let ri):
        words.append(Word(expected: ref[ri], recognized: nil, status: .skipped))
      case .extra(let hi):
        extras.append(hyp[hi])
      }
    }
    var summary = Summary(extras: extras.count, expectedCount: n, recognizedCount: m)
    for word in words {
      switch word.status {
      case .correct: summary.correct += 1
      case .close: summary.close += 1
      case .different: summary.different += 1
      case .skipped: summary.skipped += 1
      }
    }
    return Result(words: words, extras: extras, summary: summary)
  }

  /// Kelime hata oranı (0...): (ikame + silme + ekleme) / beklenen kelime sayısı. `lenient`: yakın kelime doğru sayılır.
  static func wer(_ result: Result, lenient: Bool = false) -> Double {
    let s = result.summary
    if s.expectedCount == 0 { return s.extras == 0 ? 0 : 1 }
    let bad = s.different + s.skipped + s.extras + (lenient ? 0 : s.close)
    return Double(bad) / Double(s.expectedCount)
  }
}
