import SwiftUI

/// Tekrar oturumu iskeleti: vadesi gelen kartlar ilgili bölüm sağlayıcısından alınır; sağlayıcı ya da içerik yoksa kart atlanır.
/// Kart önce soruyla açılır, "Cevabı göster" sonrası hatırladım / zorlandım / unuttum ile değerlendirilir.
struct LearnReviewSessionView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  /// Yol ekranındaki ünite tekrarı: yalnız bu ünitenin kartları; vadesi gelmeyenler çalışılır ama programı değiştirmez.
  var unit: LearnPathUnit?
  @State private var cards: [LearnReviewCard] = []
  @State private var loading = true
  @State private var index = 0
  @State private var revealed = false
  @State private var dueNow: Set<String> = []

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("learn.reviewTitle"))
      if loading {
        Spacer(); AppSpinner(color: tokens.learn.accent); Spacer()
      } else if index >= cards.count {
        done
      } else {
        card(cards[index])
      }
    }
    .learnBackground(fullPattern: true)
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
    let dueIDs = LearnReviewStore.shared.due().map(\.id)
    dueNow = Set(dueIDs)
    let ids = unit.map { LearnPath.reviewCardIDs(unit: $0, deck: LearnReviewStore.shared.cards, today: Date()) } ?? dueIDs
    for id in ids {
      guard let provider = LearnProviders.shared.provider(forCard: id), let card = await provider.reviewCard(id: id) else { continue }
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
      LearnButton(title: t("learn.continue")) { dismiss() }.padding(.horizontal, 16).padding(.bottom, 16)
    }
  }

  private func card(_ card: LearnReviewCard) -> some View {
    VStack(spacing: 14) {
      ScrollView {
        VStack(spacing: 14) {
          Text(t("learn.stepOf", ["current": index + 1, "total": cards.count])).font(.system(size: 13)).foregroundStyle(tokens.textSecondary).tabularNumbers()
          VStack(spacing: 14) {
            if let prompt = card.prompt { Text(prompt).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary).multilineTextAlignment(.center) }
            if let arabic = card.arabic {
              if card.isReading { LearnMihrabWord(arabic: arabic) } else { LearnArabic(text: arabic, size: 30, color: tokens.textPrimary) }
            }
            if let verse = card.verse { LearnVerseView(verse: verse) }
            if let audio = card.audio, !card.isReading { LearnListenButton(audio: audio) }
            if revealed {
              Rectangle().fill(tokens.learn.line).frame(height: 1)
              if card.isReading {
                if !card.answer.isEmpty { LearnReadingText(text: card.answer, size: 22) }
              } else {
                Text(learnDirectional(card.answer)).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.learn.accent).multilineTextAlignment(.center)
              }
              if let arabic = card.answerArabic { LearnArabic(text: arabic, size: 26, color: tokens.textPrimary) }
              if let audio = card.audio, card.isReading { LearnListenButton(audio: audio) }
            }
          }
          .padding(21).frame(maxWidth: .infinity)
          .background(tokens.learn.card, in: .rect(cornerRadius: 24))
          .overlay(RoundedRectangle(cornerRadius: 24).stroke(tokens.learn.line, lineWidth: 1))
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
          LearnButton(title: t("learn.showAnswer")) {
            Haptics.impact(.light)
            revealed = true
            if card.isReading, let audio = card.audio { LearnAudioPlayer.shared.play(audio) }
          }
        }
      }.padding(.horizontal, 16).padding(.bottom, 16)
    }
  }

  private func rate(_ title: String, _ rating: LearnReview.Rating, variant: LearnButton.Variant) -> some View {
    LearnButton(title: title, variant: variant) {
      Haptics.impact(.medium)
      if unit == nil || dueNow.contains(cards[index].id) { LearnReviewStore.shared.rate(cards[index].id, rating) }
      revealed = false
      index += 1
    }
  }
}
