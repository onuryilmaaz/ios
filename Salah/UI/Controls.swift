import SwiftUI

struct AppButton: View {
  enum Variant { case primary, secondary, danger, outline }

  @Environment(\.tokens) private var tokens
  let title: String
  var variant: Variant = .primary
  var loading = false
  var disabled = false
  var prominent = false
  let action: () -> Void

  var body: some View {
    let isDisabled = loading || disabled
    Button(action: action) {
      Text(title)
        .font(.system(size: prominent ? 17 : 15, weight: .semibold))
        .foregroundStyle(textColor)
        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
        .opacity(loading ? 0 : 1)
      .padding(.horizontal, 21)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity, minHeight: prominent ? 54 : 48)
      .background(background, in: .rect(cornerRadius: 16))
      .overlay {
        if variant == .outline {
          RoundedRectangle(cornerRadius: 16).strokeBorder(tokens.accent.opacity(0.55), lineWidth: 1)
        }
      }
      .overlay { if loading { AppSpinner(color: loaderColor) } }
      .opacity(disabled && !loading ? 0.5 : 1)
      .contentShape(.rect(cornerRadius: 16))
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.8))
    .disabled(isDisabled)
    .accessibilityLabel(title)
    .accessibilityValue(loading ? t("common.loading") : "")
  }

  private var background: Color {
    switch variant {
    case .primary: tokens.accent
    case .secondary: tokens.accentSoft
    case .danger: tokens.isDark ? Color(hex: 0xef4444) : Color(hex: 0xdc2626)
    case .outline: .clear
    }
  }

  private var textColor: Color {
    switch variant {
    case .primary: tokens.onAccent
    case .secondary, .outline: tokens.accent
    case .danger: .white
    }
  }

  private var loaderColor: Color {
    switch variant {
    case .primary: tokens.onAccent
    case .danger: .white
    default: tokens.inkMuted
    }
  }
}

struct InputField: View {
  @Environment(\.tokens) private var tokens
  var label: String?
  var placeholder = ""
  @Binding var text: String
  var keyboard: UIKeyboardType = .default
  var error: String?
  var maxLength: Int?
  var leftIcon: String?
  var isPassword = false
  var contentType: UITextContentType?
  var prominent = false
  var autofocus = false
  @FocusState private var focused: Bool
  @State private var revealed = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let label {
        FieldLabel(label)
      }
      HStack(spacing: 8.75) {
        if let leftIcon {
          Ionicon(leftIcon, size: 19, color: focused ? tokens.accent : tokens.inkMuted)
        }
        Group {
          if isPassword && !revealed {
            SecureField("", text: $text, prompt: prompt)
          } else {
            TextField("", text: $text, prompt: prompt)
          }
        }
        .font(.system(size: prominent ? 16 : 15))
        .foregroundStyle(tokens.textPrimary)
        .tint(tokens.accent)
        .keyboardType(keyboard)
        .textContentType(contentType)
        .textInputAutocapitalization(keyboard == .emailAddress || contentType == .username || isPassword ? .never : .sentences)
        .autocorrectionDisabled(keyboard == .emailAddress || contentType == .username || isPassword)
        .focused($focused)
        .accessibilityLabel(label ?? placeholder)
        if isPassword {
          Button {
            let restoreFocus = focused
            revealed.toggle()
            if restoreFocus { DispatchQueue.main.async { focused = true } }
          } label: {
            Ionicon(revealed ? "eye-outline" : "eye-off-outline", size: 20, color: tokens.textSecondary)
              .frame(width: 44, height: 44).contentShape(.rect)
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t(revealed ? "input.hidePassword" : "input.showPassword"))
        }
      }
      .padding(.leading, prominent ? 16 : 14)
      .padding(.trailing, isPassword ? 4 : (prominent ? 16 : 14))
      .frame(minHeight: prominent ? 54 : 48)
      .background(tokens.surface, in: .rect(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(borderColor, lineWidth: focused ? 2 : 1))
      .contentShape(.rect)
      .onTapGesture { focused = true }
      .onChange(of: text) { _, value in
        if let maxLength, value.count > maxLength { text = String(value.prefix(maxLength)) }
      }
      .onAppear { if autofocus { focused = true } }
      if let error {
        Text(error)
          .font(.system(size: 13))
          .foregroundStyle(tokens.isDark ? Color(hex: 0xf87171) : Color(hex: 0xdc2626))
          .padding(.top, 5.25)
      }
    }
    .padding(.bottom, 14)
  }

  private var prompt: Text { Text(placeholder).foregroundStyle(tokens.inkMuted) }

  private var borderColor: Color {
    if error != nil { return tokens.isDark ? Color(hex: 0xf87171) : Color(hex: 0xef4444) }
    if focused { return tokens.accent }
    if tokens.style != nil { return tokens.line }
    return tokens.lineStrong
  }
}

/// Form alanı etiketi: 13 pt, orta kalınlık.
struct FieldLabel: View {
  @Environment(\.tokens) private var tokens
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle(tokens.style != nil ? tokens.inkMuted : (tokens.inkSecondary))
      .padding(.bottom, 5.25)
  }
}

/// Seçim çipi (nafile/oruç türü vb.).
struct Chip: View {
  @Environment(\.tokens) private var tokens
  let title: String
  let selected: Bool
  /// Salah Plus isteyen seçenek: küçük altın yıldız.
  var plus = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Text(title)
        if plus { Ionicon("sparkles", size: 11, color: tokens.gold) }
      }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(selected ? tokens.onAccent : tokens.ink)
        .padding(.horizontal, 12.25)
        .padding(.vertical, 9)
        .background(selected ? tokens.accent : tokens.surface, in: .capsule)
        .overlay(Capsule().strokeBorder(selected ? .clear : tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct PlainMenuIcon: View {
  @Environment(\.tokens) private var tokens
  let icon: String
  var size: CGFloat = 31.5
  var tint: Color? = nil

  var body: some View {
    Text(Ionicon.glyph(icon))
      .font(.custom("Ionicons", fixedSize: size * 0.54))
      .foregroundStyle(tint ?? tokens.accent)
      .frame(width: size, height: size)
      .background(tokens.accentSoft, in: Circle())
      .accessibilityHidden(true)
  }
}

struct SectionLabel: View {
  @Environment(\.tokens) private var tokens
  let text: String
  let decorated: Bool
  init(_ text: String, decorated: Bool = true) {
    self.text = text
    self.decorated = decorated
  }

  var body: some View {
    HStack(spacing: 8) {
      if decorated { LearnStar().fill(tokens.gold).frame(width: 11, height: 11).accessibilityHidden(true) }
      Text(text).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.ink)
    }
      .accessibilityAddTraits(.isHeader)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.leading, 3.5)
      .padding(.bottom, 7)
  }
}

/// Satırları ince çizgiyle ayrılmış kart (liste grupları).
struct GroupedCard<Content: View>: View {
  @Environment(\.tokens) private var tokens
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) { content }
      .appPanel(tokens)
  }
}

/// Liste satırları arasındaki 1 pt çizgi (`ml-4 h-px bg-slate-100 dark:bg-slate-800`).
struct RowDivider: View {
  @Environment(\.tokens) private var tokens
  var leading: CGFloat = 14

  var body: some View {
    Rectangle()
      .fill(tokens.style != nil ? tokens.line.opacity(0.6) : (tokens.fill))
      .frame(height: 1)
      .padding(.leading, leading)
  }
}

/// Basit akış (sarma) yerleşimi: çipler satır sığmazsa alta geçer.
struct FlowLayout: Layout {
  var spacing: CGFloat = 8

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > 0 && x + size.width > width {
        x = 0
        y += rowHeight + spacing
        rowHeight = 0
      }
      x += size.width + spacing
      maxX = max(maxX, x - spacing)
      rowHeight = max(rowHeight, size.height)
    }
    // Ölçüm ve yerleştirme aynı genişliği kullanmalı; daralan bounds ek satır
    // oluşturup alttaki etiketin üstüne taşabiliyordu. RTL'yi SwiftUI aynalar.
    return CGSize(width: width.isFinite ? width : maxX, height: y + rowHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > bounds.minX && x + size.width > bounds.maxX {
        x = bounds.minX
        y += rowHeight + spacing
        rowHeight = 0
      }
      view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
      x += size.width + spacing
      rowHeight = max(rowHeight, size.height)
    }
  }
}


struct AppSearchField: View {
  @Environment(\.tokens) private var tokens
  @Binding var text: String
  var placeholder: String
  var clearLabel: String
  var learn = false
  var keyboard: UIKeyboardType = .default
  @FocusState private var focused: Bool

  var body: some View {
    let look = tokens.learn
    let accent = learn ? look.accent : tokens.accent
    let muted = learn ? look.muted : tokens.textSecondary
    HStack(spacing: 8) {
      Ionicon("search", size: 18, color: focused ? accent : muted)
        .accessibilityHidden(true)
      TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(muted))
        .font(.system(size: 15)).foregroundStyle(learn ? look.ink : tokens.textPrimary)
        .tint(accent).focused($focused).keyboardType(keyboard)
        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
        .onSubmit { focused = false }
        .accessibilityLabel(placeholder)
      if !text.isEmpty {
        Button { Haptics.impact(.light); text = "" } label: {
          Ionicon("close-circle", size: 19, color: muted)
            .frame(width: 44, height: 44).contentShape(.rect)
        }.buttonStyle(PressableStyle()).accessibilityLabel(clearLabel)
      }
    }
    .padding(.leading, 14).padding(.trailing, text.isEmpty ? 14 : 2)
    .frame(minHeight: 46)
    .background(learn ? look.quranCard : tokens.surface, in: .capsule)
    .overlay(Capsule().strokeBorder(focused ? accent : (learn ? look.quranLine : tokens.panelLine), lineWidth: focused ? 1.5 : 1))
    .contentShape(.capsule).onTapGesture { focused = true }
  }
}


private struct ConfirmationPulse: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let confirmed: Bool
  func body(content: Content) -> some View {
    content.phaseAnimator([1.0, 1.11, 1.0], trigger: confirmed) { view, scale in
      view.scaleEffect(confirmed && !reduceMotion ? scale : 1)
    } animation: { scale in
      .easeOut(duration: scale > 1 ? 0.11 : 0.17)
    }
  }
}

extension View {
  func confirmationPulse(_ confirmed: Bool) -> some View {
    modifier(ConfirmationPulse(confirmed: confirmed))
  }
}
