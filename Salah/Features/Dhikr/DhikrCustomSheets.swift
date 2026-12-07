import SwiftUI

/// Kendi zikrini ekleme ve düzenleme: ad zorunlu (en çok 60 karakter), anlam ya da not isteğe bağlı.
struct DhikrCustomEditorSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  let editing: DhikrShared.CustomItem?
  @State private var name: String
  @State private var note: String
  @FocusState private var focused: Bool

  init(editing: DhikrShared.CustomItem?) {
    self.editing = editing
    _name = State(initialValue: editing?.name ?? "")
    _note = State(initialValue: editing?.note ?? "")
  }

  private var valid: Bool { DhikrShared.sanitizeCustom(name: name, note: note) != nil }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(t(editing == nil ? "dhikr.customNewTitle" : "dhikr.customEditTitle"))
          .font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        field(t("dhikr.customName"), hint: t("dhikr.customNameHint", ["max": DhikrShared.customNameMax])) {
          TextField("", text: $name)
            .focused($focused)
            .onChange(of: name) { _, next in
              if next.count > DhikrShared.customNameMax { name = String(next.prefix(DhikrShared.customNameMax)) }
            }
        }
        field(t("dhikr.customNote"), hint: nil) {
          TextField("", text: $note, axis: .vertical).lineLimit(1...3)
            .onChange(of: note) { _, next in
              if next.count > DhikrShared.customNoteMax { note = String(next.prefix(DhikrShared.customNoteMax)) }
            }
        }
        Button {
          Haptics.impact(.medium)
          let ok = editing.map { DhikrStore.shared.updateCustom(id: $0.id, name: name, note: note) }
            ?? (DhikrStore.shared.addCustom(name: name, note: note) != nil)
          if ok { dismiss() }
        } label: {
          Text(t("common.save")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(tokens.isDark ? Accent.s500 : Accent.s600, in: .capsule)
        }
        .buttonStyle(PressableStyle())
        .disabled(!valid).opacity(valid ? 1 : 0.4)
        if let editing {
          Button {
            Haptics.impact(.light)
            AppAlert.confirm(t("dhikr.customDeleteTitle"), t("dhikr.customDeleteMessage", ["name": editing.name]), confirmText: t("common.delete"), destructive: true) {
              DhikrStore.shared.deleteCustom(id: editing.id)
              dismiss()
            }
          } label: {
            Text(t("dhikr.customDelete")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.red)
              .frame(maxWidth: .infinity).padding(.vertical, 10)
          }
          .buttonStyle(PressableStyle())
        }
      }
      .padding(20)
    }
    .scrollIndicators(.hidden)
    .background(tokens.canvas)
    .onAppear { if editing == nil { focused = true } }
  }

  private func field<Content: View>(_ label: String, hint: String?, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.textSecondary)
      content()
        .font(.system(size: 16)).foregroundStyle(tokens.textPrimary).tint(tokens.accent)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(tokens.fill, in: .rect(cornerRadius: 14))
      if let hint { Text(hint).font(.system(size: 12)).foregroundStyle(tokens.inkSubtle) }
    }
  }
}

/// Özel hedef: 1 ile 100000 arası sayı.
struct DhikrTargetSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var text: String
  @State private var invalid = false
  @FocusState private var focused: Bool

  init(current: Int) {
    _text = State(initialValue: DhikrPlan.isCustomTarget(current) ? String(current) : "")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(t("dhikr.targetCustomTitle")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
      Text(t("dhikr.targetCustomHint", ["max": DhikrShared.targetMax])).font(.system(size: 14)).foregroundStyle(tokens.textSecondary)
      TextField("", text: $text, prompt: Text(verbatim: "250").foregroundStyle(tokens.inkSubtle))
        .font(.system(size: 24, weight: .semibold)).tabularNumbers()
        .foregroundStyle(tokens.textPrimary).tint(tokens.accent)
        .multilineTextAlignment(.center).keyboardType(.numberPad)
        .focused($focused)
        .frame(height: 58)
        .background(tokens.fill, in: .rect(cornerRadius: 14))
        .onChange(of: text) { _, next in
          invalid = false
          let digits = String(next.filter(\.isNumber).prefix(6))
          if digits != next { text = digits }
        }
        .accessibilityLabel(t("dhikr.targetCustomTitle"))
      if invalid {
        Text(t("dhikr.targetCustomInvalid", ["max": DhikrShared.targetMax])).font(.system(size: 13)).foregroundStyle(Color.red)
      }
      Button {
        guard let value = DhikrShared.parseTarget(text) else {
          Haptics.notify(.error)
          invalid = true
          return
        }
        Haptics.impact(.medium)
        DhikrStore.shared.setTarget(value)
        dismiss()
      } label: {
        Text(t("common.save")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
          .frame(maxWidth: .infinity).padding(.vertical, 13)
          .background(tokens.isDark ? Accent.s500 : Accent.s600, in: .capsule)
      }
      .buttonStyle(PressableStyle())
      Spacer(minLength: 0)
    }
    .padding(20)
    .background(tokens.canvas)
    .onAppear { focused = true }
  }
}
