import SwiftUI

extension DebugLaunch {
  /// -SalahDebugLearnAudioStrip <ask|downloading|failed|ready>: ders ekranındaki ses şeridini zorlar (yalnız Debug, indirme yapılmaz).
  static var learnAudioStrip: String? {
    #if DEBUG
    return UserDefaults.standard.string(forKey: "SalahDebugLearnAudioStrip")
    #else
    return nil
    #endif
  }
}

/// Ders ekranında başlığın altındaki 40 pt şerit: ses paketi yoksa indirmeyi gösterir.
/// Wi-Fi'de ve otomatik indirme açıksa kendiliğinden başlar; hücreselde ya da kapalıysa "İndir" sorar. Bitince 2 sn "Sesler hazır".
/// Ses yokken ders yine çalışır (ses düğmeleri pasif).
struct LearnAudioStrip: View {
  @Environment(\.tokens) private var tokens
  let section: LearnSection
  @Bindable private var store = DiyanetPackStore.shared
  @Bindable private var network = LearnNetwork.shared
  @Bindable private var prefs = LearnAudioPrefs.shared
  /// Kullanıcı iptal etti: aynı ekranda kendiliğinden yeniden başlamaz.
  @State private var cancelled = false
  @State private var readyShown = false

  private enum Mode: Equatable {
    case hidden, ask, downloading(Int), ready, failed
  }

  var body: some View {
    if let pack = LearnAudioPack.pack(for: section) {
      let mode = self.mode(pack)
      Group {
        if mode != .hidden { strip(pack, mode) }
      }
      .animation(.easeOut(duration: 0.25), value: mode)
      .task(id: network.isWifi) {
        network.start()
        guard forced == nil, !cancelled, prefs.autoWifi, network.isWifi, store.state(pack) == .missing else { return }
        store.download(pack: pack)
      }
      .onChange(of: store.state(pack)) { old, new in
        guard new == .ready else { return }
        switch old {
        case .downloading, .verifying, .extracting: showReady()
        default: break
        }
      }
      .task { if forced == "ready" { showReady() } }
    }
  }

  private var forced: String? { DebugLaunch.learnAudioStrip }

  private func mode(_ pack: DiyanetPackID) -> Mode {
    switch forced {
    case "ask": return .ask
    case "downloading": return .downloading(40)
    case "failed": return .failed
    case "ready": return readyShown ? .ready : .hidden
    default: break
    }
    switch store.state(pack) {
    case .ready: return readyShown ? .ready : .hidden
    case .missing: return .ask
    case .downloading(let value): return .downloading(Int((value * 100).rounded()))
    case .verifying, .extracting: return .downloading(100)
    case .failed: return .failed
    }
  }

  private func showReady() {
    readyShown = true
    Task {
      try? await Task.sleep(for: .seconds(2))
      readyShown = false
    }
  }

  private func strip(_ pack: DiyanetPackID, _ mode: Mode) -> some View {
    let look = LearnLook(style: LearnLookStore.shared.style, isDark: tokens.isDark)
    return HStack(spacing: 8) {
      leading(mode, look)
      Text(label(pack, mode)).font(.system(size: 13, weight: .medium)).foregroundStyle(mode == .failed ? tokens.danger : look.ink)
        .lineLimit(1).minimumScaleFactor(0.8).tabularNumbers().frame(maxWidth: .infinity, alignment: .leading)
      trailing(pack, mode, look)
    }
    .padding(.horizontal, 16).frame(height: 40)
    .background(look.card)
    .overlay(alignment: .bottom) { Rectangle().fill(look.line).frame(height: 1) }
    .transition(.move(edge: .top).combined(with: .opacity))
    .accessibilityElement(children: .contain)
  }

  @ViewBuilder private func leading(_ mode: Mode, _ look: LearnLook) -> some View {
    switch mode {
    case .downloading: LearnLottie(name: "learn_download", loop: true).frame(width: 28, height: 28)
    case .ready: Ionicon("checkmark-circle", size: 20, color: look.accent).frame(width: 28, height: 28)
    case .failed: Ionicon("alert-circle-outline", size: 20, color: tokens.danger).frame(width: 28, height: 28)
    default: Ionicon("cloud-download-outline", size: 20, color: look.accent).frame(width: 28, height: 28)
    }
  }

  @ViewBuilder private func trailing(_ pack: DiyanetPackID, _ mode: Mode, _ look: LearnLook) -> some View {
    switch mode {
    case .ask:
      textButton(t("learn.recite.download"), look) { start(pack) }
    case .failed:
      textButton(t("learn.audio.retry"), look) { start(pack) }
    case .downloading:
      Button {
        Haptics.impact(.light)
        cancelled = true
        store.cancel(pack: pack)
      } label: {
        Ionicon("close", size: 16, color: look.muted).frame(width: 32, height: 32)
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("learn.recite.cancel"))
    default:
      EmptyView()
    }
  }

  private func textButton(_ title: String, _ look: LearnLook, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(look.accent).lineLimit(1).padding(.horizontal, 6).frame(minHeight: 40)
    }.buttonStyle(PressableStyle())
  }

  private func start(_ pack: DiyanetPackID) {
    Haptics.impact(.medium)
    cancelled = false
    store.download(pack: pack)
  }

  private func label(_ pack: DiyanetPackID, _ mode: Mode) -> String {
    switch mode {
    case .downloading(let percent): t("learn.audio.downloading", ["percent": percent])
    case .ready: t("learn.audio.ready")
    case .failed: t("learn.audio.failed")
    default: t("learn.audio.download", ["size": store.packs[pack]?.sizeLabel ?? ""])
    }
  }
}
