import SwiftUI

/// Yolda görünen ilerleme üç aşamada açılır (ders bitince yola dönüş animasyonu): düğüm dolar, çizgi sonraki düğüme uzar, sonraki düğüm kilitten açılır.
/// Kümeler düğüm kimliği tutar (`bölüm:ders`, `recite:<ayet>`).
@MainActor
@Observable
final class LearnPathReveal {
  private(set) var done: Set<String> = []
  private(set) var lines: Set<String> = []
  private(set) var unlocked: Set<String> = []
  private(set) var ready = false
  @ObservationIgnored private var task: Task<Void, Never>?

  /// Animasyonsuz: üç küme de gerçek duruma eşitlenir.
  func settle(_ actual: Set<String>) {
    task?.cancel()
    done = actual
    lines = actual
    unlocked = actual
    ready = true
  }

  /// Yeni biten düğümler için sahneler. `beforeUnlock` / `afterUnlock` son aşamanın öncesi ve sonrasıdır.
  func play(_ actual: Set<String>, beforeUnlock: @escaping () -> Void, afterUnlock: @escaping () -> Void) {
    task?.cancel()
    task = Task { [weak self] in
      guard let self else { return }
      withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { done = actual }
      try? await Task.sleep(for: .milliseconds(650))
      if Task.isCancelled { return }
      withAnimation(.easeInOut(duration: 0.6)) { lines = actual }
      try? await Task.sleep(for: .milliseconds(750))
      if Task.isCancelled { return }
      beforeUnlock()
      withAnimation(.spring(response: 0.55, dampingFraction: 0.65)) { unlocked = actual }
      afterUnlock()
    }
  }
}

/// Dikey zikzak yol: ünite başlık kartları ve düğümler (lazy). Seçili düğümün kartı düğümün altında açılır.
struct LearnPathList: View {
  static let rowHeight: CGFloat = 112

  @Environment(\.tokens) private var tokens
  @Environment(\.layoutDirection) private var layoutDirection
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let units: [LearnPathUnit]
  let states: [String: LearnNodeState]
  let linesDone: Set<String>
  let unitsDone: Set<String>
  let nodeTitle: (LearnPathNode) -> String
  @Binding var selected: String?
  var top: AnyView?
  let onStart: (LearnPathNode, LearnPathUnit) -> Void
  /// Premium kilitli ünite başlığına ya da düğüme dokunulunca.
  var onLocked: () -> Void = {}
  /// Kaydırılacak kimlik (sıradaki düğüm ya da ünite) ve değiştikçe yeniden kaydırma anahtarı.
  var scrollTarget: String?
  var scrollKey: String = ""
  var scrollAnchor: UnitPoint = .center

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        LazyVStack(spacing: 0) {
          if let top { top.padding(.horizontal, 16).padding(.top, 8).id("top") }
          ForEach(units) { unit in
            header(unit).padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 48).id(unit.id)
            ForEach(Array(unit.nodes.enumerated()), id: \.element.id) { index, node in
              row(unit, index, node).id(node.id)
            }
          }
          Color.clear.frame(height: 230)
        }
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { selected = nil })
      }
      .scrollIndicators(.hidden)
      .task(id: scrollKey) {
        guard let target = scrollTarget else { return }
        try? await Task.sleep(for: .milliseconds(350))
        if Task.isCancelled { return }
        if reduceMotion { proxy.scrollTo(target, anchor: scrollAnchor) } else { withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(target, anchor: scrollAnchor) } }
      }
    }
  }

  // MARK: Başlık

  private func header(_ unit: LearnPathUnit) -> some View {
    let total = unit.lessonIDs.count
    let done = LearnPath.doneCount(unit, states: states)
    let finished = unitsDone.contains(unit.id)
    let featured = unit.nodes.contains { node in state(node, unit) == .current }
    let subtitle = total > 0 ? t("learn.lessonsProgress", ["done": done, "total": total]) : ""
    return LearnPathUnitHeader(title: unit.title, subtitle: subtitle, done: finished, featured: featured, locked: unit.isLocked)
      .onTapGesture {
        selected = nil
        if unit.isLocked { onLocked() }
      }
  }

  // MARK: Düğüm satırı

  private func state(_ node: LearnPathNode, _ unit: LearnPathUnit) -> LearnNodeState {
    switch node.kind {
    case .lesson(let id): states[id] ?? .locked
    case .verses: states[node.id] ?? .open
    case .review: LearnPath.reviewState(unit, states: states)
    case .pick: .open
    }
  }

  private func offset(_ index: Int) -> CGFloat {
    CGFloat(LearnPath.xOffset(index: index, amplitude: 104, rtl: Localizer.shared.language.isRTL))
  }

  private func row(_ unit: LearnPathUnit, _ index: Int, _ node: LearnPathNode) -> some View {
    let premiumLocked = node.isLocked || unit.isLocked
    let st: LearnNodeState = premiumLocked ? .locked : state(node, unit)
    let isSelected = selected == node.id
    let hasNext = index + 1 < unit.nodes.count
    let filled: Bool
    if case .verses(let set) = node.kind { filled = set.allSatisfy { linesDone.contains("recite:\($0.id)") } } else { filled = linesDone.contains(node.id) }
    let title = nodeTitle(node)
    let label = t("learn.path.nodeA11y", ["title": title, "state": t("learn.path.state\(stateName(st))")])
    return ZStack {
      if hasNext {
        let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
        LearnPathDots(dx0: offset(index), dx1: offset(index + 1), step: Self.rowHeight).fill(look.pathRest)
        LearnPathDots(dx0: offset(index), dx1: offset(index + 1), step: Self.rowHeight, progress: filled ? 1 : 0).fill(look.done)
      }
      LearnNodeButton(icon: node.icon, state: st, label: label) {
        Haptics.impact(.light)
        if premiumLocked { onLocked(); return }
        withAnimation(.easeOut(duration: 0.2)) { selected = isSelected ? nil : node.id }
      }
      .overlay(alignment: .top) {
        if isSelected {
          LearnPathCallout(title: title, subtitle: subtitle(node, unit), state: st, caretShift: offset(index)) {
            selected = nil
            onStart(node, unit)
          }
          .offset(x: -offset(index), y: LearnNodeButton.size + 8)
          .transition(.scale(scale: 0.9, anchor: .top).combined(with: .opacity))
        }
      }
      .offset(x: offset(index))
      .opacity(premiumLocked ? 0.55 : 1)
    }
    .environment(\.layoutDirection, .leftToRight)
    .frame(maxWidth: .infinity).frame(height: Self.rowHeight)
    .zIndex(isSelected ? 5 : 0)
  }

  private func subtitle(_ node: LearnPathNode, _ unit: LearnPathUnit) -> String? {
    switch node.kind {
    case .review: t("learn.path.reviewSub")
    case .pick: nil
    default: unit.title
    }
  }

  private func stateName(_ state: LearnNodeState) -> String {
    switch state {
    case .done: "Done"
    case .current: "Current"
    case .open: "Open"
    case .locked: "Locked"
    }
  }
}
