import Foundation

#if DEBUG
/// Yalnız Debug: `-SalahDebugRoute learn-demo`. 3 bilgi + 5 soru; metin ve seçenekler learn-tajweed.json'daki ilk dersin
/// kural metinlerinden, terimlerinden, harflerinden ve ilk örnek ayetinden gelir (uydurma dini metin yok).
enum LearnDemo {
  static func lesson(
    tajweed: LearnTajweedData? = LearnCatalog.tajweed, verse: (arabic: String, source: String)? = nil, language: String = Localizer.shared.language.rawValue
  ) -> LearnLesson? {
    guard let data = tajweed, let first = data.lessons.first, let ruleIDs = first.rules, !ruleIDs.isEmpty else { return nil }
    let rules = ruleIDs.compactMap { id in data.rules[id].map { (id, $0) } }
    guard !rules.isEmpty else { return nil }
    let title = LearnCatalog.text(first.title, language: language) ?? first.id
    func body(_ rule: LearnTajweedData.Rule) -> String { LearnCatalog.text(rule.text, language: language) ?? "" }

    var steps: [LearnStep] = []
    // 3 bilgi: ders başlığı, birinci kural, (ikinci kural ya da örnek ayet).
    steps.append(.info(.init(id: "demo.i1", title: title, text: body(rules[0].1), arabic: rules[0].1.termAr, audio: nil)))
    if rules.count > 1 {
      steps.append(.info(.init(id: "demo.i2", title: rules[1].1.termAr ?? rules[1].0, text: body(rules[1].1), arabic: rules[1].1.termAr, audio: nil)))
    } else {
      steps.append(.info(.init(id: "demo.i2", title: title, text: body(rules[0].1), arabic: nil, audio: nil)))
    }
    steps.append(.info(.init(id: "demo.i3", title: verse?.source ?? title, text: t("learn.demo.exampleVerse"), arabic: verse?.arabic, audio: nil)))

    // Seçenek havuzları veriden: bütün kuralların Arapça terimleri, harf grupları, ders başlıkları.
    let terms = data.rules.values.compactMap(\.termAr)
    let titles = data.lessons.compactMap { LearnCatalog.text($0.title, language: language) }

    func choice(_ id: String, prompt: String, arabic: String? = nil, right: LearnChoiceOption, pool: [LearnChoiceOption]) {
      var wrong: [LearnChoiceOption] = []
      for option in pool where option != right && !wrong.contains(option) && wrong.count < 3 { wrong.append(option) }
      guard !wrong.isEmpty else { return }
      var options = wrong
      // Doğru seçenek deterministik bir yere girer (kimliğe göre), hep ilk sırada olmasın.
      let slot = id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff } % (options.count + 1)
      options.insert(right, at: slot)
      steps.append(.choice(.init(id: id, prompt: prompt, arabic: arabic, audio: nil, options: options, correct: slot)))
    }

    // 1-2: kural metni hangi terime ait.
    for (n, rule) in rules.prefix(2).enumerated() {
      guard let term = rule.1.termAr else { continue }
      choice("demo.q\(n + 1)", prompt: t("learn.demo.qTerm", ["text": body(rule.1)]), right: .init(text: nil, arabic: term),
             pool: terms.map { .init(text: nil, arabic: $0) })
    }
    // 3: bu terim hangi kurala ait (terimden kural metnine).
    if let rule = rules.first, let term = rule.1.termAr {
      choice("demo.q3", prompt: t("learn.demo.qText"), arabic: term, right: .init(text: body(rule.1), arabic: nil),
             pool: data.rules.values.map { .init(text: body($0), arabic: nil) }.filter { $0.text?.isEmpty == false })
    }
    // 4: harf grubundaki harf (varsa), değilse dersin başlığı.
    if let letterRule = rules.first(where: { ($0.1.letters ?? "").isEmpty == false }), let letters = letterRule.1.letters {
      let inGroup = letters.split(separator: " ").map(String.init)
      let others = data.rules.values.compactMap(\.letters).flatMap { $0.split(separator: " ").map(String.init) }.filter { !inGroup.contains($0) }
      if let right = inGroup.first {
        choice("demo.q4", prompt: t("learn.demo.qLetter", ["term": letterRule.1.termAr ?? letterRule.0]), right: .init(text: nil, arabic: right),
               pool: others.map { .init(text: nil, arabic: $0) })
      }
    }
    // 5: bu açıklama hangi dersin başlığı.
    choice("demo.q5", prompt: t("learn.demo.qTitle", ["text": body(rules[0].1)]), right: .init(text: title, arabic: nil),
           pool: titles.map { .init(text: $0, arabic: nil) })

    return LearnLesson(id: "demo", section: .tajweed, title: title, steps: steps, recordsProgress: false)
  }
}
#endif
