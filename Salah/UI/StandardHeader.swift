import SwiftUI

/// RN `<StandardHeader>`. Geri düğmeli (ortalı 17 pt başlık) ya da sekme kökü
/// (`showBackButton: false`, sola hizalı 28 pt başlık) düzeni.
struct StandardHeader<Right: View>: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss

  let title: String
  var showBackButton = true
  /// Kur'an sekmesi: Öğren görünümü (zemin desenli kalır, renkler LearnLook).
  var learn = false
  var onBack: (() -> Void)? = nil
  @ViewBuilder var right: Right

  @State private var report = false
  var body: some View {
    let look = tokens.learn
    Group {
      if showBackButton {
        let side: CGFloat = Right.self == EmptyView.self ? 44 : 88
        HStack(spacing: 6) {
          Button {
            Haptics.impact(.light)
            if let onBack { onBack() } else { dismiss() }
          } label: {
            Ionicon(dirIcon("chevron-back"), size: 19, color: learn ? look.accent : tokens.accent)
              .frame(width: 38, height: 38)
              .background(learn ? look.quranCard : tokens.surface, in: .circle)
              .overlay(Circle().stroke(learn ? look.quranLine : tokens.line, lineWidth: 1))
            .frame(width: 44, height: 44).contentShape(.circle)
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("common.back"))
          .frame(width: side, alignment: .leading)

          Text(title)
            .font(.headline)
            .foregroundStyle(learn ? look.ink : tokens.textPrimary)
            .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .onLongPressGesture { report = true }
            .accessibilityAction(named: Text(t("toolsHub.report"))) { report = true }

          // EmptyView, frame verilse de HStack'ten çıkar. Açık bir yer tutucu
          // iki yanda eşit alan bırakır; başlık düğme yokken de merkezde kalır.
          Color.clear.frame(width: side, height: 44)
            .overlay(alignment: .trailing) { right }
        }
      } else {
        HStack {
          Text(title)
            .font(.title.bold())
            .tracking(-0.5)
            .foregroundStyle(learn ? look.ink : tokens.textPrimary)
            .lineLimit(2).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .onLongPressGesture { report = true }
            .accessibilityAction(named: Text(t("toolsHub.report"))) { report = true }
          right
        }
      }
    }
    .padding(.horizontal, 16)
    .frame(minHeight: 56)
    .sheet(isPresented: $report) { ProblemReport(screen: title) }
    .background { if !learn && tokens.style == nil { tokens.canvas } }
    .overlay(alignment: .bottom) {
      if showBackButton && !learn && tokens.style != nil {
        HStack(spacing: 5) {
          Rectangle().fill(tokens.line).frame(width: 34, height: 1)
          LearnStar().fill(tokens.gold).frame(width: 7, height: 7)
          Rectangle().fill(tokens.line).frame(width: 34, height: 1)
        }.accessibilityHidden(true).allowsHitTesting(false)
      }
    }
  }
}

extension StandardHeader where Right == EmptyView {
  init(title: String, showBackButton: Bool = true, learn: Bool = false, onBack: (() -> Void)? = nil) {
    self.init(title: title, showBackButton: showBackButton, learn: learn, onBack: onBack) { EmptyView() }
  }
}

/// Yuvarlak, kenarlıklı ikon düğmesi (başlığın sağ tarafı vb.).
struct CircleIconButton: View {
  @Environment(\.tokens) private var tokens
  let icon: String
  var size: CGFloat = 38.5
  var iconSize: CGFloat = 18
  var color: Color?
  let accessibilityLabel: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Ionicon(icon, size: iconSize, color: color ?? tokens.accent)
        .frame(width: size, height: size)
        .background(tokens.surface, in: .circle)
        .overlay(Circle().stroke(tokens.line, lineWidth: 1))
        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(accessibilityLabel)
  }
}

struct ProblemReport: View {
  let screen: String
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var message = ""
  var body: some View {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    let info = "Salah \(version) · iOS \(UIDevice.current.systemVersion) · \(screen)"
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Text(t("toolsHub.report")).font(.title2.bold())
          Spacer()
          CircleIconButton(icon: "close", accessibilityLabel: t("common.close")) { dismiss() }
        }
        Text(info).foregroundStyle(tokens.textSecondary)
        TextField(t("toolsHub.what"), text: $message, axis: .vertical)
          .lineLimit(4...12).padding().background(tokens.surface, in: RoundedRectangle(cornerRadius: 16))
        ShareLink(item: info + "\n" + message) {
          Text(t("common.share")).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(tokens.accent).background(tokens.accent.opacity(0.12), in: Capsule())
        }.disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.foregroundStyle(tokens.textPrimary).padding()
    }.learnBackground()
  }
}
