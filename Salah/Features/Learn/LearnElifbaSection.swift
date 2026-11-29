import SwiftUI

/// Okumayı öğren: Diyanet Elifbâ (Ön söz, Giriş, 13 ders ve Son söz). Tekrar kartları `eb:<ders>/<alt ders>/<karo>`.
@MainActor
final class LearnElifbaProvider: LearnDiyanetProvider {
  init() { super.init(section: .elifba) }

  override func reviewCard(id: String) async -> LearnReviewCard? {
    LearnDiyanetBuilder.reviewCard(id: id, data: LearnCatalog.diyanet)
  }
}
