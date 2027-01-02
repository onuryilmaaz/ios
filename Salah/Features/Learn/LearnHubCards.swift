import SwiftUI

// Öğren ana ekranının kurs kartları (ilerleme halkası). Yalnız görünüm ve özet hesabı.

/// Kursun özeti: ders sayısı, biten, kilit; Dinlet'te hazır sure sayısı.
struct LearnCourseSummary: Equatable, Identifiable {
  var section: LearnSection
  var done: Int
  var total: Int
  var locked: Bool
  /// Dinlet: hazır sure/ayet kümesi sayısı (düğüm sayısı).
  var reciteReady: Int
  var id: String { section.rawValue }
  var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
}

/// "Bugünün dersi" kartının hedefi: kursun sıradaki düğümü.
struct LearnNextStep: Equatable {
  var section: LearnSection
  var node: LearnPathNode
  var unit: LearnPathUnit
  var title: String
  /// Üniteden biten ve toplam ders (Dinlet'te küme).
  var unitDone: Int
  var unitTotal: Int
}

@MainActor
enum LearnCourses {
  /// Geçilmiş dersler (`bölüm:ders`) ve biten Dinlet ayetleri (`recite:<ayet>`).
  static func passedKeys() -> Set<String> {
    var out = Set(LearnProgressStore.shared.lessons.filter { $0.value.status == .passed }.keys)
    for id in ReciteProgressStore.shared.doneIDs { out.insert("recite:\(id)") }
    #if DEBUG
    // -SalahDebugLearnPassed N: her bölümün ilk N dersi bellekte geçilmiş görünür (kaydedilmez).
    let n = UserDefaults.standard.integer(forKey: "SalahDebugLearnPassed")
    if n > 0 {
      for section in LearnSection.allCases {
        for id in (LearnProviders.shared.provider(for: section)?.lessonOrder ?? []).prefix(n) { out.insert(LearnProgressStore.lessonKey(section, id)) }
      }
    }
    #endif
    return out
  }

  static func nodeTitle(_ node: LearnPathNode, surahs: [Surah]) -> String {
    if case .verses(let set) = node.kind, let first = set.first {
      if set.count > 1, let last = set.last, last.s == first.s { return ReciteLabel.text(TopicRef(s: first.s, a: first.a, to: last.to), surahs: surahs) }
      return ReciteLabel.text(first, surahs: surahs)
    }
    return node.title
  }

  static func summary(_ section: LearnSection, units: [LearnPathUnit], passed: Set<String>) -> LearnCourseSummary {
    let locked = LearnCatalogStore.shared.isLocked(course: section)
    if section == .recite {
      let sets = units.flatMap(\.nodes).compactMap { node -> [TopicRef]? in if case .verses(let set) = node.kind { set } else { nil } }
      let done = sets.filter { set in set.allSatisfy { passed.contains("recite:\($0.id)") } }.count
      return LearnCourseSummary(section: section, done: done, total: sets.count, locked: locked, reciteReady: sets.count)
    }
    let ids = units.flatMap(\.lessonIDs)
    let done = ids.filter { passed.contains(LearnProgressStore.lessonKey(section, $0)) }.count
    return LearnCourseSummary(section: section, done: done, total: ids.count, locked: locked, reciteReady: 0)
  }

  /// Kursta sıradaki düğüm (ilk bitmemiş ders ya da Dinlet kümesi); kurs bitmişse nil.
  static func next(_ section: LearnSection, units: [LearnPathUnit], passed: Set<String>, surahs: [Surah]) -> LearnNextStep? {
    for unit in units {
      for node in unit.nodes {
        switch node.kind {
        case .lesson(let id):
          guard !passed.contains(LearnProgressStore.lessonKey(section, id)) else { continue }
          let done = unit.lessonIDs.filter { passed.contains(LearnProgressStore.lessonKey(section, $0)) }.count
          return LearnNextStep(section: section, node: node, unit: unit, title: node.title, unitDone: done, unitTotal: unit.lessonIDs.count)
        case .verses(let set):
          guard !set.allSatisfy({ passed.contains("recite:\($0.id)") }) else { continue }
          let sets = unit.nodes.compactMap { n -> [TopicRef]? in if case .verses(let s) = n.kind { s } else { nil } }
          let done = sets.filter { s in s.allSatisfy { passed.contains("recite:\($0.id)") } }.count
          return LearnNextStep(section: section, node: node, unit: unit, title: nodeTitle(node, surahs: surahs), unitDone: done, unitTotal: sets.count)
        default: continue
        }
      }
    }
    return nil
  }
}

/// Basılınca 0.97'ye küçülen kart düğmesi.
struct LearnCardPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

// MARK: - Kurs kartı

struct LearnCourseCard: View {
  @Environment(\.tokens) private var tokens
  let summary: LearnCourseSummary
  let action: () -> Void

  var body: some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    let section = summary.section
    let sub = section == .recite ? t("learn.course.reciteReady", ["count": summary.reciteReady]) : t("learn.lessonsProgress", ["done": summary.done, "total": summary.total])
    return Button(action: action) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .top) {
          LearnCourseLottie(section: section).frame(width: 64, height: 64)
          Spacer(minLength: 4)
          if summary.locked { lockBadge(look) } else { ring(look) }
        }
        VStack(alignment: .leading, spacing: 3) {
          Text(t(section.titleKey)).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink).lineLimit(2).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .topLeading)
          Text(sub).font(.system(size: 13)).foregroundStyle(look.muted).tabularNumbers().lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      .padding(14).frame(maxWidth: .infinity, alignment: .leading)
      .background(look.quranCard, in: .rect(cornerRadius: 22))
      .overlay(RoundedRectangle(cornerRadius: 22).stroke(look.quranLine, lineWidth: 1))
      .opacity(summary.locked ? 0.6 : 1)
    }
    .buttonStyle(LearnCardPressStyle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(t(section.titleKey)), \(sub)\(summary.locked ? ", " + t("learn.statusLocked") : "")")
    .accessibilityAddTraits(.isButton)
  }

  /// Türkçe'de yüzde işareti başta ("%24"), diğer dillerde sonda; rakamlar Latin kalır.
  static func percentText(_ fraction: Double) -> String {
    let value = Int((min(max(fraction, 0), 1) * 100).rounded())
    return Localizer.shared.language == .tr ? "%\(value)" : "\(value)%"
  }

  private func ring(_ look: LearnLook) -> some View {
    ZStack {
      Circle().stroke(look.lock, lineWidth: 4)
      Circle().trim(from: 0, to: summary.fraction).stroke(look.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
      Text(verbatim: Self.percentText(summary.fraction)).font(.system(size: 10, weight: .bold)).foregroundStyle(look.ink).tabularNumbers()
        .minimumScaleFactor(0.7).lineLimit(1)
    }.frame(width: 36, height: 36).environment(\.layoutDirection, .leftToRight)
  }

  private func lockBadge(_ look: LearnLook) -> some View {
    Ionicon("lock-closed", size: 16, color: look.lockInk).frame(width: 36, height: 36).background(look.lock, in: .circle)
  }
}
