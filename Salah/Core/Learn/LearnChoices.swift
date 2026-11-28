import Foundation

/// Sabit tohumlu rastgelelik: aynı ders kimliği her zaman aynı soru ve seçenek sırasını üretir.
struct LearnRandom: RandomNumberGenerator {
  private var state: UInt64

  init(seed: String) {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in seed.utf8 { h = (h ^ UInt64(byte)) &* 0x1_0000_01b3 }
    state = h
  }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

/// Seçenekli soru üretimi: çeldiriciler doğru cevabı ve birbirini tekrar etmez; önce `primary`, yetmezse `secondary`.
enum LearnChoices {
  static func key(_ option: LearnChoiceOption) -> String {
    (option.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "|" + (option.arabic ?? "")
  }

  /// En çok `count` çeldirici; doğru cevaba ve kendi aralarına eşit olanlar atlanır.
  static func distractors(
    correct: LearnChoiceOption, primary: [LearnChoiceOption], secondary: [LearnChoiceOption] = [], count: Int = 3, seed: String
  ) -> [LearnChoiceOption] {
    var rng = LearnRandom(seed: seed)
    var seen: Set<String> = [key(correct)]
    var out: [LearnChoiceOption] = []
    for group in [primary, secondary] {
      for option in group.shuffled(using: &rng) where out.count < count && seen.insert(key(option)).inserted { out.append(option) }
    }
    return out
  }

  /// Doğru seçeneği çeldiricilerin arasına kimliğe göre sabit bir yere koyar. Çeldirici yoksa nil.
  static func make(
    id: String, prompt: String, arabic: String? = nil, audio: LearnAudio? = nil, verse: LearnVerse? = nil, autoplay: Bool = false,
    right: LearnChoiceOption, primary: [LearnChoiceOption], secondary: [LearnChoiceOption] = []
  ) -> LearnChoiceStep? {
    var options = distractors(correct: right, primary: primary, secondary: secondary, seed: id)
    guard !options.isEmpty else { return nil }
    var rng = LearnRandom(seed: id + "#slot")
    let slot = Int.random(in: 0...options.count, using: &rng)
    options.insert(right, at: slot)
    return LearnChoiceStep(id: id, prompt: prompt, arabic: arabic, audio: audio, options: options, correct: slot, verse: verse, autoplay: autoplay)
  }

  /// Aynı kelimenin iki sorusu yan yana gelmesin diye yerinde yeniden sıralar (karışık sıra korunur).
  static func separating<T>(_ items: [T], group: (T) -> String) -> [T] {
    var list = items
    guard list.count > 2 else { return list }
    for i in 1..<list.count where group(list[i]) == group(list[i - 1]) {
      if let j = (i + 1..<list.count).first(where: { group(list[$0]) != group(list[i - 1]) }) { list.swapAt(i, j) }
    }
    return list
  }
}
