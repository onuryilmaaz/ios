import Testing
import UIKit
@testable import Salah

/// Duvar kağıdı Photos'a kaydedilirken çökmemeli (performChanges bloğu arka kuyrukta çalışır).
@MainActor
struct WallpaperSaveTests {
  @Test func savesRenderedWallpaperWithoutCrashing() async {
    let content = WallpaperContent(id: "t", arabic: "الحمد لله", text: "Hamd Allah'a", source: "Test")
    guard let image = WallpaperExport.image(content, design: .orman, tokens: Tokens(isDark: false)) else {
      Issue.record("render failed"); return
    }
    let result = await WallpaperExport.save(image)
    #expect(result != .failed)
  }
}
