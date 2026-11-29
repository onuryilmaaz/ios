import SwiftUI

/// Okumayı öğren ve Tecvid'in ortak sağlayıcısı: Diyanet Elifbâ alt dersleri (`LearnDiyanetPlan`). Sesler indirilen pakette.
@MainActor
class LearnDiyanetProvider: LearnSectionProvider {
  let section: LearnSection

  init(section: LearnSection) { self.section = section }

  var lessonOrder: [String] { LearnDiyanetPlan.order(section) }

  func lesson(id: String) async -> LearnLesson? {
    guard let ref = LearnDiyanetPlan.ref(id, section: section) else { return nil }
    return LearnDiyanetBuilder.lesson(ref, section: section)
  }

  func reviewCard(id: String) async -> LearnReviewCard? { nil }

  func rootView() -> AnyView { AnyView(LearnDiyanetListView(section: section)) }
}

/// Bölüm ana ekranı: (ses paketi yoksa) indirme kartı ve Diyanet ders grupları.
struct LearnDiyanetListView: View {
  let section: LearnSection

  var body: some View {
    let language = Localizer.shared.language.rawValue
    let entries = LearnDiyanetPlan.chapters(section)
    var seenParts = Set<String>()
    let groups = entries.map { entry -> LearnListGroup in
      let first = seenParts.insert(entry.part.key).inserted
      return LearnListGroup(
        id: entry.id, heading: first ? LearnCatalog.text(entry.part.title, language: language) : nil,
        title: LearnDiyanetPlan.heading(entry, section: section, language: language), subtitle: nil,
        rows: entry.lessons.map { LearnListRow(id: $0.id, title: LearnCatalog.text($0.lesson.title, language: language) ?? $0.lesson.key) })
    }
    let top = LearnDiyanetPlan.packBySection[section].map { pack in AnyView(DiyanetPackCard(pack: pack)) }
    LearnSectionListView(section: section, order: LearnDiyanetPlan.order(section), groups: groups, top: top)
  }
}

// MARK: - Paket kartı

/// "Sesleri indir (20 MB)": boyut, Wi-Fi önerisi, atıf, ilerleme, iptal. Paket hazırsa görünmez.
struct DiyanetPackCard: View {
  @Environment(\.tokens) private var tokens
  let pack: DiyanetPackID
  @Bindable private var store = DiyanetPackStore.shared

  var body: some View {
    let state = store.state(pack)
    if state != .ready {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10.5) {
          Ionicon("cloud-download-outline", size: 21, color: tokens.learn.accent).frame(width: 42, height: 42).background(tokens.learn.accentSoft, in: .circle)
          Text(t("learn.diyanet.packTitle", ["size": store.packs[pack]?.sizeLabel ?? ""])).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Text(learnDirectional(t("learn.diyanet.packBody"))).font(.system(size: 14)).foregroundStyle(tokens.textSecondary)
        Text(learnDirectional(t("learn.diyanet.packCredit"))).font(.system(size: 12, weight: .medium)).foregroundStyle(tokens.textSecondary)
        switch state {
        case .downloading(let value):
          progress(value, label: t("learn.recite.downloading", ["percent": Int((value * 100).rounded())]))
          LearnButton(title: t("learn.recite.cancel"), variant: .secondary) { Haptics.impact(.light); store.cancel(pack: pack) }
        case .verifying:
          progress(1, label: t("learn.recite.verifying"))
        case .extracting:
          progress(1, label: t("learn.diyanet.packExtracting"))
        case .failed(let failure):
          Text(message(failure)).font(.system(size: 13)).foregroundStyle(tokens.danger)
          LearnButton(title: t("common.retry")) { Haptics.impact(.medium); store.download(pack: pack) }
        default:
          LearnButton(title: t("learn.recite.download")) { Haptics.impact(.medium); store.download(pack: pack) }
        }
      }
      .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
      .background(tokens.learn.card, in: .rect(cornerRadius: 24))
      .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
      .padding(.bottom, 3.5)
    }
  }

  private func message(_ failure: DiyanetPackStore.Failure) -> String {
    switch failure {
    case .network: t("learn.recite.modelNetwork")
    case .verification: t("learn.recite.modelBadHash")
    case .storage: t("learn.diyanet.packStorage")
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
