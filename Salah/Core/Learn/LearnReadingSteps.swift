import Foundation

// Okuma kursunun puansız adımları: ayet kelimeleri, hece, eşleştirme, sıralama.

struct LearnReadingWord: Equatable, Sendable {
  var arabic: String
  /// Latin okunuş (Arapça arayüzde nil).
  var reading: String?
  var audio: LearnAudio?
  /// Bu dersin yeni kelimesi.
  var isNew = false
}

struct LearnVerseWordsStep: Equatable, Sendable {
  var id: String
  var title: String
  var words: [LearnReadingWord]
}

struct LearnSyllable: Equatable, Sendable {
  var arabic: String
  var reading: String?
}

struct LearnSpellStep: Equatable, Sendable {
  var id: String
  var syllables: [LearnSyllable]
  var word: LearnReadingWord
}

struct LearnMatchStep: Equatable, Sendable {
  var id: String
  var words: [LearnReadingWord]
  /// Okunuş (ya da ses) sütununun sırası: `words` indeksleri.
  var order: [Int]
}

struct LearnOrderStep: Equatable, Sendable {
  var id: String
  var ref: TopicRef
  /// Doğru sırayla.
  var words: [String]
  /// Karışık sıra: `words` indeksleri.
  var bank: [Int]

  /// Aynı yazılı iki kelime birbirinin yerine geçer.
  func accepts(_ word: Int, at slot: Int) -> Bool {
    words.indices.contains(word) && words.indices.contains(slot) && words[word] == words[slot]
  }
}
