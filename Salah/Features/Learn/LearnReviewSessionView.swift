import SwiftUI

/// Tekrar oturumu iskeleti: vadesi gelen kartlar ilgili bölüm sağlayıcısından alınır; sağlayıcı ya da içerik yoksa kart atlanır.
/// Kart önce soruyla açılır, "Cevabı göster" sonrası hatırladım / zorlandım / unuttum ile değerlendirilir.
struct LearnReviewSessionView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var cards: [LearnReviewCard] = []
  @State private var loading = true
  @State private var index = 0
  @State private var revealed = false

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("learn.reviewTitle"))
      if loading {
        Spacer(); ProgressView().tint(tokens.accent); Spacer()
      } else if index >= cards.count {
        done
      } else {
        card(cards[index])
      }
    }
    .background(tokens.canvas)
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .task { await load() }
    .onDisappear {
      LearnAudioPlayer.shared.stop()
      QuranAudioPlayer.shared.stop()
    }
    .learnActiveTime()
  }

  private func load() async {
    var loaded: [LearnReviewCard] = []
    for due in LearnReviewStore.shared.due() {
      guard let provider = LearnProviders.shared.provider(forCard: due.id), let card = await provider.reviewCard(id: due.id) else { continue }
      loaded.append(card)
    }
    cards = loaded
    loading = false
  }

  private var done: some View {
    VStack(spacing: 16) {
      Spacer()
      EmptyState(icon: "checkmark-circle-outline", title: t(cards.isEmpty ? "learn.reviewEmpty" : "learn.reviewDone"),
                 message: cards.isEmpty ? nil : t("learn.reviewDoneSub", ["count": cards.count])) { EmptyView() }
      Spacer()
      AppButton(title: t("learn.continue")) { dismiss() }.padding(.horizontal, 16).padding(.bottom, 16)
    }
  }

  private func card(_ card: LearnReviewCard) -> some View {
    VStack(spacing: 14) {
      ScrollView {
        VStack(spacing: 14) {
          Text(t("learn.stepOf", ["current": index + 1, "total": cards.count])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
          VStack(spacing: 14) {
            if let prompt = card.prompt { Text(prompt).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center) }
            if let arabic = card.arabic { LearnArabic(text: arabic, size: 30, color: tokens.textPrimary) }
            if let verse = card.verse { LearnVerseView(verse: verse) }
            if let audio = card.audio { LearnListenButton(audio: audio) }
            if revealed {
              Rectangle().fill(tokens.line).frame(height: 1)
              Text(learnDirectional(card.answer)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.accent).multilineTextAlignment(.center)
              if let arabic = card.answerArabic { LearnArabic(text: arabic, size: 26, color: tokens.textPrimary) }
            }
          }
          .padding(21).frame(maxWidth: .infinity)
          .background(tokens.surface, in: .rect(cornerRadius: 24))
          .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.line, lineWidth: 1))
        }.padding(16)
      }
      Group {
        if revealed {
          HStack(spacing: 7) {
            rate(t("learn.rateForgot"), .forgot, variant: .secondary)
            rate(t("learn.rateHard"), .hard, variant: .secondary)
            rate(t("learn.rateRemembered"), .remembered, variant: .primary)
          }
        } else {
          AppButton(title: t("learn.showAnswer")) { Haptics.impact(.light); revealed = true }
        }
      }.padding(.horizontal, 16).padding(.bottom, 16)
    }
  }

  private func rate(_ title: String, _ rating: LearnReview.Rating, variant: AppButton.Variant) -> some View {
    AppButton(title: title, variant: variant) {
      Haptics.impact(.medium)
      LearnReviewStore.shared.rate(cards[index].id, rating)
      revealed = false
      index += 1
    }
  }
}
