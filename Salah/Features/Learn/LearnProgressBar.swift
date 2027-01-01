import SwiftUI

/// Dersin ilerleme çubuğu: aşamalı derslerde üç parça ve altında etiketleri, diğerlerinde tek parça.
struct LearnProgressBar: View {
  @Environment(\.tokens) private var tokens
  let session: LearnLessonSession

  var body: some View {
    let stages = session.stageProgress
    if stages.isEmpty {
      bar(session.progress).animation(.easeInOut(duration: 0.25), value: session.progress)
    } else {
      let current = session.current.flatMap { session.lesson.stages[$0.id] }
      HStack(alignment: .top, spacing: 7) {
        ForEach(stages, id: \.stage) { part in
          VStack(spacing: 5) {
            bar(Double(part.done) / Double(part.total))
            Text(t(part.stage.titleKey)).font(.system(size: 11, weight: .semibold))
              .foregroundStyle(part.stage == current ? tokens.learn.accent : tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
          }
        }
      }.animation(.easeInOut(duration: 0.25), value: session.index)
    }
  }

  private func bar(_ value: Double) -> some View {
    GeometryReader { geo in
      Capsule().fill(tokens.learn.fill).overlay(alignment: .leading) {
        if value > 0 { Capsule().fill(tokens.learn.accent).frame(width: max(8, geo.size.width * value)) }
      }
    }.frame(height: 8)
  }
}
