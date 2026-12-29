import SwiftUI

// Sistem kontrollerinin yerine geçen uygulama bileşenleri: anahtar, yükleniyor göstergesi, ilerleme çubuğu,
// kaydırıcı, tarih/saat seçici, seçenek sayfası ve çok satırlı metin alanı. Renkler `Tokens`'tan gelir.

// MARK: - Toggle

/// Hap biçimli anahtar (51x31). Açık: vurgu rengi, kapalı: `fill` + `line` kenarlığı. Orta dokunuşlu titreşim.
/// `spread`: etiket solda, anahtar sağ uçta (etiketli `Toggle`lar için).
struct AppToggleStyle: ToggleStyle {
  var tint: Color? = nil
  var spread = false

  func makeBody(configuration: Configuration) -> some View {
    AppToggleBody(configuration: configuration, tint: tint, spread: spread)
  }
}

private struct AppToggleBody: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.isEnabled) private var enabled
  let configuration: ToggleStyleConfiguration
  let tint: Color?
  let spread: Bool

  var body: some View {
    let on = configuration.isOn
    HStack(spacing: 10) {
      configuration.label
      if spread { Spacer(minLength: 0) }
      ZStack(alignment: on ? .trailing : .leading) {
        Capsule()
          .fill(on ? (tint ?? tokens.accent) : tokens.fill)
          .overlay(Capsule().stroke(on ? Color.clear : tokens.line, lineWidth: 1))
        Circle()
          .fill(on || !tokens.isDark ? Color.white : tokens.inkMuted)
          .padding(3)
          .frame(width: 31, height: 31)
      }
      .frame(width: 51, height: 31)
      .animation(.spring(response: 0.3, dampingFraction: 0.8), value: on)
    }
    .contentShape(.rect)
    .opacity(enabled ? 1 : 0.5)
    .onTapGesture {
      guard enabled else { return }
      Haptics.impact(.medium)
      configuration.isOn.toggle()
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isToggle)
    .accessibilityValue(on ? "1" : "0")
    .accessibilityAction { if enabled { configuration.isOn.toggle() } }
  }
}

// MARK: - Spinner ve ilerleme

/// Belirsiz süreli yükleniyor göstergesi: dönen 0,75'lik yay, yuvarlak uç.
struct AppSpinner: View {
  @Environment(\.tokens) private var tokens
  var size: CGFloat = 20
  var color: Color? = nil
  @State private var spin = false

  var body: some View {
    Circle()
      .trim(from: 0, to: 0.75)
      .stroke(color ?? tokens.accent, style: StrokeStyle(lineWidth: max(2, size / 9), lineCap: .round))
      .frame(width: size, height: size)
      .rotationEffect(.degrees(spin ? 360 : 0))
      .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: spin)
      .onAppear { spin = true }
      .accessibilityLabel(t("common.loading"))
  }
}

/// Belirli ilerleme çubuğu: yuvarlak iz, 6 pt.
struct AppProgressBar: View {
  @Environment(\.tokens) private var tokens
  var value: Double
  var total: Double = 1
  var color: Color? = nil
  var height: CGFloat = 6

  var body: some View {
    let fraction = total > 0 ? min(1, max(0, value / total)) : 0
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(tokens.fill)
        Capsule().fill(color ?? tokens.accent).frame(width: geo.size.width * fraction)
      }
    }
    .frame(height: height)
    .accessibilityElement()
    .accessibilityValue("\(Int((fraction * 100).rounded()))%")
  }
}

// MARK: - Kaydırıcı

/// Özel iz ve başparmaklı kaydırıcı. `step` verilirse değer adımlara oturur, her adımda hafif titreşim.
struct AppSlider: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.layoutDirection) private var direction
  @Binding var value: Double
  var range: ClosedRange<Double>
  var step: Double? = nil
  var color: Color? = nil

  private let thumb: CGFloat = 24

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let span = max(width - thumb, 1)
      let fraction = fraction(of: value)
      let sign: CGFloat = direction == .rightToLeft ? -1 : 1
      ZStack(alignment: .leading) {
        Capsule().fill(tokens.fill).frame(height: 6)
        Capsule().fill(color ?? tokens.accent).frame(width: fraction * span + thumb / 2, height: 6)
        Circle()
          .fill(tokens.surface)
          .overlay(Circle().stroke(tokens.line, lineWidth: 1))
          .frame(width: thumb, height: thumb)
          .offset(x: sign * fraction * span)
      }
      .frame(maxHeight: .infinity)
      .overlay(
        HorizontalTouchArea { location in
          let x = direction == .rightToLeft ? width - location : location
          let f = min(1, max(0, (x - thumb / 2) / span))
          var next = range.lowerBound + f * (range.upperBound - range.lowerBound)
          if let step, step > 0 {
            next = range.lowerBound + ((next - range.lowerBound) / step).rounded() * step
            next = min(range.upperBound, max(range.lowerBound, next))
          }
          if abs(next - value) > 0.000_001 {
            if step != nil { Haptics.impact(.light) }
            value = next
          }
        }
      )
    }
    .frame(height: 28)
    .accessibilityElement()
    .accessibilityValue("\(Int((fraction(of: value) * 100).rounded()))%")
    .accessibilityAdjustableAction { dir in
      let delta = step ?? (range.upperBound - range.lowerBound) / 20
      let next = dir == .increment ? value + delta : value - delta
      value = min(range.upperBound, max(range.lowerBound, next))
    }
  }

  private func fraction(of v: Double) -> CGFloat {
    let span = range.upperBound - range.lowerBound
    guard span > 0 else { return 0 }
    return CGFloat(min(1, max(0, (v - range.lowerBound) / span)))
  }
}

/// Kaydırıcının dokunma alanı: dokunma ve yatay sürükleme. Dikey hareket sayfaya kalır, değer değişmez
/// (SwiftUI `DragGesture` yön ayırmaz ve sayfa kaydırmasını yutar).
private struct HorizontalTouchArea: UIViewRepresentable {
  /// Parmağın soldan uzaklığı (pt).
  var onTouch: (CGFloat) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onTouch: onTouch) }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.semanticContentAttribute = .forceLeftToRight
    let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
    pan.maximumNumberOfTouches = 1
    pan.delegate = context.coordinator
    view.addGestureRecognizer(pan)
    view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
    return view
  }

  func updateUIView(_ view: UIView, context: Context) { context.coordinator.onTouch = onTouch }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    var onTouch: (CGFloat) -> Void
    init(onTouch: @escaping (CGFloat) -> Void) { self.onTouch = onTouch }

    @objc func pan(_ gesture: UIPanGestureRecognizer) {
      guard gesture.state == .began || gesture.state == .changed else { return }
      onTouch(gesture.location(in: gesture.view).x)
    }
    @objc func tap(_ gesture: UITapGestureRecognizer) { onTouch(gesture.location(in: gesture.view).x) }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
      guard let pan = gesture as? UIPanGestureRecognizer else { return true }
      let move = pan.translation(in: pan.view)
      return abs(move.x) > abs(move.y)
    }
    /// Sayfa kaydırması ve geri kaydırma, bu hareketin yatay olmadığı anlaşılınca başlar.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
      gesture is UIPanGestureRecognizer && other is UIPanGestureRecognizer
    }
  }
}

// MARK: - Tarih ve saat

private enum AppCalendarKit {
  static var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Localizer.shared.locale
    return cal
  }

  static func formatter(_ template: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Localizer.shared.locale
    f.calendar = calendar
    f.setLocalizedDateFormatFromTemplate(template)
    return f
  }

  static func number(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = Localizer.shared.locale
    f.usesGroupingSeparator = false
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
  }
}

private struct PickerField: View {
  @Environment(\.tokens) private var tokens
  let text: String
  let icon: String
  let action: () -> Void

  var body: some View {
    Button {
      Haptics.impact(.light)
      action()
    } label: {
      HStack(spacing: 7) {
        Text(text).font(.system(size: 15, weight: .medium)).foregroundStyle(tokens.textPrimary).tabularNumbers()
        Ionicon(icon, size: 16, color: tokens.accent)
      }
      .padding(.horizontal, 14)
      .frame(height: 35)
      .background(tokens.fill, in: .capsule)
      .overlay(Capsule().stroke(tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
  }
}

/// Tarih alanı: dokununca ay takvimi olan bir sayfa açar.
struct AppDatePicker: View {
  @Binding var selection: Date
  var minDate: Date? = nil
  var maxDate: Date? = nil
  @State private var open = false

  var body: some View {
    PickerField(text: AppCalendarKit.formatter("dMMMMy").string(from: selection), icon: "calendar-outline") { open = true }
      .sheet(isPresented: $open) {
        AppCalendarSheet(selection: $selection, minDate: minDate, maxDate: maxDate)
          .presentationDetents([.medium, .large])
      }
  }
}

private struct AppCalendarSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @Binding var selection: Date
  let minDate: Date?
  let maxDate: Date?
  @State private var draft: Date
  @State private var month: Date
  @State private var pickingYear = false

  init(selection: Binding<Date>, minDate: Date?, maxDate: Date?) {
    _selection = selection
    self.minDate = minDate
    self.maxDate = maxDate
    _draft = State(initialValue: selection.wrappedValue)
    let cal = AppCalendarKit.calendar
    _month = State(initialValue: cal.date(from: cal.dateComponents([.year, .month], from: selection.wrappedValue)) ?? selection.wrappedValue)
  }

  private var cal: Calendar { AppCalendarKit.calendar }

  var body: some View {
    VStack(spacing: 0) {
      header.padding(.top, 22).padding(.horizontal, 16)
      ScrollView {
        Group {
          if pickingYear { yearGrid } else { monthGrid }
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
      }.scrollIndicators(.hidden)
      HStack(spacing: 10) {
        AppButton(title: t("common.cancel"), variant: .secondary) { dismiss() }
        AppButton(title: t("common.ok")) {
          Haptics.impact(.medium)
          selection = merged(draft)
          dismiss()
        }
      }.padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 6)
    }
    .background(tokens.canvas.ignoresSafeArea())
    .presentationBackground(tokens.canvas)
  }

  // MARK: Üst bölüm

  private var header: some View {
    HStack(spacing: 8) {
      navButton(dirIcon("chevron-back"), enabled: canMove(-1) && !pickingYear, label: label(for: -1)) { move(-1) }
      Button {
        Haptics.impact(.light)
        withAnimation(.easeInOut(duration: 0.2)) { pickingYear.toggle() }
      } label: {
        HStack(spacing: 6) {
          Text(AppCalendarKit.formatter("LLLLy").string(from: month)).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tokens.textPrimary).lineLimit(1)
          Ionicon(pickingYear ? "chevron-up" : "chevron-down", size: 13, color: tokens.inkMuted)
        }.frame(maxWidth: .infinity).frame(height: 38).contentShape(.rect)
      }.buttonStyle(PressableStyle())
      navButton(dirIcon("chevron-forward"), enabled: canMove(1) && !pickingYear, label: label(for: 1)) { move(1) }
    }
  }

  private func navButton(_ icon: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
    Button {
      Haptics.impact(.light)
      action()
    } label: {
      Ionicon(icon, size: 18, color: tokens.inkMuted).frame(width: 38, height: 38).background(tokens.fill, in: .circle)
    }
    .buttonStyle(PressableStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.4)
    .accessibilityLabel(label)
  }

  private func label(for delta: Int) -> String {
    guard let d = cal.date(byAdding: .month, value: delta, to: month) else { return "" }
    return AppCalendarKit.formatter("LLLLy").string(from: d)
  }

  private func canMove(_ delta: Int) -> Bool {
    guard let d = cal.date(byAdding: .month, value: delta, to: month) else { return false }
    if delta < 0, let minDate, let end = cal.date(byAdding: DateComponents(month: 1, day: -1), to: d), end < cal.startOfDay(for: minDate) { return false }
    if delta > 0, let maxDate, d > maxDate { return false }
    return true
  }

  private func move(_ delta: Int) {
    if let d = cal.date(byAdding: .month, value: delta, to: month) { month = d }
  }

  // MARK: Ay ızgarası

  private var monthGrid: some View {
    let symbols = cal.veryShortStandaloneWeekdaySymbols
    let first = cal.firstWeekday - 1
    let ordered = Array(symbols[first...] + symbols[..<first])
    let days = daysOfMonth()
    return VStack(spacing: 6) {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
        ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
          Text(s).font(.system(size: 13, weight: .medium)).foregroundStyle(tokens.inkMuted).frame(height: 30)
        }
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
        ForEach(Array(days.enumerated()), id: \.offset) { _, day in
          if let day { dayCell(day) } else { Color.clear.frame(height: 42) }
        }
      }
    }
  }

  private func daysOfMonth() -> [Date?] {
    guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
    let weekday = cal.component(.weekday, from: month)
    let lead = (weekday - cal.firstWeekday + 7) % 7
    var out: [Date?] = Array(repeating: nil, count: lead)
    for d in range { out.append(cal.date(byAdding: .day, value: d - 1, to: month)) }
    return out
  }

  private func isEnabled(_ day: Date) -> Bool {
    if let minDate, day < cal.startOfDay(for: minDate) { return false }
    if let maxDate, day > maxDate { return false }
    return true
  }

  private func dayCell(_ day: Date) -> some View {
    let selected = cal.isDate(day, inSameDayAs: draft)
    let today = cal.isDateInToday(day)
    let enabled = isEnabled(day)
    return Button {
      Haptics.impact(.light)
      draft = day
    } label: {
      Text(AppCalendarKit.number(cal.component(.day, from: day)))
        .font(.system(size: 16, weight: selected ? .semibold : .regular))
        .foregroundStyle(selected ? tokens.onAccent : tokens.textPrimary)
        .tabularNumbers()
        .frame(width: 40, height: 40)
        .background(selected ? tokens.accent : .clear, in: .circle)
        .overlay(Circle().stroke(today && !selected ? tokens.accent : .clear, lineWidth: 1.5))
        .frame(maxWidth: .infinity).frame(height: 42)
    }
    .buttonStyle(PressableStyle())
    .disabled(!enabled)
    .opacity(enabled ? 1 : 0.3)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  // MARK: Yıl ızgarası

  private var yearGrid: some View {
    let current = cal.component(.year, from: Date())
    let lo = minDate.map { cal.component(.year, from: $0) } ?? current - 100
    let hi = maxDate.map { cal.component(.year, from: $0) } ?? current + 20
    let years = Array(stride(from: max(lo, hi - 200), through: hi, by: 1).reversed())
    let shown = cal.component(.year, from: month)
    return ScrollViewReader { proxy in
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
        ForEach(years, id: \.self) { year in
          Button {
            Haptics.impact(.light)
            var comps = cal.dateComponents([.month], from: month)
            comps.year = year
            comps.day = 1
            if var d = cal.date(from: comps) {
              if let maxDate, d > maxDate { d = cal.date(from: cal.dateComponents([.year, .month], from: maxDate)) ?? d }
              if let minDate, let m = cal.date(from: cal.dateComponents([.year, .month], from: minDate)), d < m { d = m }
              month = d
            }
            withAnimation(.easeInOut(duration: 0.2)) { pickingYear = false }
          } label: {
            Text(AppCalendarKit.number(year)).font(.system(size: 15, weight: year == shown ? .semibold : .regular))
              .foregroundStyle(year == shown ? tokens.onAccent : tokens.textPrimary).tabularNumbers()
              .frame(maxWidth: .infinity).frame(height: 40)
              .background(year == shown ? tokens.accent : tokens.fill, in: .capsule)
          }.buttonStyle(PressableStyle()).id(year)
        }
      }
      .onAppear { proxy.scrollTo(shown, anchor: .center) }
    }
  }

  /// Seçilen günü, başlangıçtaki saat bileşenleriyle birleştirir.
  private func merged(_ day: Date) -> Date {
    let time = cal.dateComponents([.hour, .minute, .second], from: selection)
    var comps = cal.dateComponents([.year, .month, .day], from: day)
    comps.hour = time.hour
    comps.minute = time.minute
    comps.second = time.second
    return cal.date(from: comps) ?? day
  }
}

/// Saat alanı: dokununca saat ve dakika için `TimeStepper`lı bir sayfa açar.
struct AppTimePicker: View {
  @Binding var selection: Date
  @State private var open = false

  var body: some View {
    PickerField(text: clockText(selection, zone: AppCalendarKit.calendar.timeZone), icon: "time-outline") { open = true }
      .sheet(isPresented: $open) {
        AppTimeSheet(selection: $selection)
          .presentationDetents([.height(380)])
      }
  }
}

private struct AppTimeSheet: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @Binding var selection: Date
  @State private var hour: Int
  @State private var minute: Int

  init(selection: Binding<Date>) {
    _selection = selection
    let c = AppCalendarKit.calendar.dateComponents([.hour, .minute], from: selection.wrappedValue)
    _hour = State(initialValue: c.hour ?? 0)
    _minute = State(initialValue: c.minute ?? 0)
  }

  var body: some View {
    VStack(spacing: 18) {
      Spacer(minLength: 0)
      HStack(spacing: 14) {
        TimeStepper(value: $hour, max: 24, step: 1, isHour: true, up: t("alarm.custom.hourUp"), down: t("alarm.custom.hourDown"))
        Text(verbatim: ":").font(.system(size: 48, weight: .bold)).foregroundStyle(tokens.inkMuted)
        TimeStepper(value: $minute, max: 60, step: 5, up: t("alarm.custom.minuteUp"), down: t("alarm.custom.minuteDown"))
      }.environment(\.layoutDirection, .leftToRight)
      Spacer(minLength: 0)
      HStack(spacing: 10) {
        AppButton(title: t("common.cancel"), variant: .secondary) { dismiss() }
        AppButton(title: t("common.ok")) {
          Haptics.impact(.medium)
          let cal = AppCalendarKit.calendar
          selection = cal.date(bySettingHour: hour, minute: minute, second: 0, of: selection) ?? selection
          dismiss()
        }
      }.padding(.horizontal, 16).padding(.bottom, 16)
    }
    .padding(.top, 20)
    .background(tokens.canvas.ignoresSafeArea())
    .presentationBackground(tokens.canvas)
  }
}

// MARK: - Seçenek sayfası

struct AppOption<ID: Hashable>: Identifiable {
  let id: ID
  var title: String
  var icon: String? = nil
  var destructive = false
}

/// `Menu`/`Picker`/`contextMenu` yerine: başlık, satırlar (simge + metin + seçili işareti).
struct AppOptionSheet<ID: Hashable>: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  var title: String? = nil
  let options: [AppOption<ID>]
  var selected: ID? = nil
  let onSelect: (ID) -> Void

  var body: some View {
    VStack(spacing: 0) {
      if let title {
        Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          .frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
      } else {
        Color.clear.frame(height: 14)
      }
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 6) {
            ForEach(options) { option in row(option).id(option.id) }
          }.padding(.horizontal, 16).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
      }
    }
    .background(tokens.canvas.ignoresSafeArea())
    .presentationBackground(tokens.canvas)
  }

  private func row(_ option: AppOption<ID>) -> some View {
    let isSelected = option.id == selected
    let color = option.destructive ? tokens.danger : tokens.textPrimary
    return Button {
      Haptics.impact(.light)
      onSelect(option.id)
      dismiss()
    } label: {
      HStack(spacing: 12) {
        if let icon = option.icon {
          Ionicon(icon, size: 18, color: option.destructive ? tokens.danger : tokens.inkMuted)
            .frame(width: 36, height: 36).background(tokens.fill, in: .circle)
        }
        Text(option.title).font(.system(size: 15, weight: isSelected ? .semibold : .medium)).foregroundStyle(color)
          .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
        if isSelected { Ionicon("checkmark-circle", size: 22, color: tokens.accent) }
      }
      .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 52)
      .background(isSelected ? tokens.accentSoft : tokens.surface, in: .rect(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isSelected ? tokens.accent : tokens.line, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

extension View {
  func appOptionSheet<ID: Hashable>(
    isPresented: Binding<Bool>, title: String? = nil, options: [AppOption<ID>], selected: ID? = nil,
    onSelect: @escaping (ID) -> Void
  ) -> some View {
    sheet(isPresented: isPresented) {
      AppOptionSheet(title: title, options: options, selected: selected, onSelect: onSelect)
        .presentationDetents(options.count > 6 ? [.medium, .large] : [.height(CGFloat(options.count) * 58 + 90)])
    }
  }
}

// MARK: - Metin alanı

/// Çok satırlı metin alanı (`TextEditor` yerine): yuvarlak 14, `fieldFill`, `line` kenarlığı.
struct AppTextArea: View {
  @Environment(\.tokens) private var tokens
  @Binding var text: String
  var placeholder = ""
  var minHeight: CGFloat = 96
  var maxLength: Int? = nil
  var autofocus = false
  @FocusState private var focused: Bool

  var body: some View {
    TextEditor(text: $text)
      .focused($focused)
      .onAppear { if autofocus { focused = true } }
      .font(.system(size: 15))
      .foregroundStyle(tokens.textPrimary)
      .tint(tokens.accent)
      .scrollContentBackground(.hidden)
      .padding(.horizontal, 10).padding(.vertical, 8)
      .frame(minHeight: minHeight)
      .background(tokens.fieldFill, in: .rect(cornerRadius: 14))
      .overlay(alignment: .topLeading) {
        if text.isEmpty {
          Text(placeholder).font(.system(size: 15)).foregroundStyle(tokens.inkPlaceholder)
            .padding(.horizontal, 15).padding(.vertical, 16).allowsHitTesting(false)
        }
      }
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
      .onChange(of: text) { _, value in
        if let maxLength, value.count > maxLength { text = String(value.prefix(maxLength)) }
      }
  }
}

// MARK: - Klavye "Bitti" çubuğu

private struct AppKeyboardDoneBar: ViewModifier {
  @Environment(\.tokens) private var tokens
  let title: String
  @State private var visible = false

  func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if visible {
          HStack {
            Spacer()
            Button {
              Haptics.impact(.light)
              UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            } label: {
              Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(tokens.accent)
                .padding(.horizontal, 16).frame(height: 35).background(tokens.fill, in: .capsule)
            }.buttonStyle(PressableStyle())
          }
          .padding(.horizontal, 16).padding(.vertical, 6)
          .background(tokens.canvas)
          .overlay(alignment: .top) { Rectangle().fill(tokens.line).frame(height: 1) }
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in visible = true }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in visible = false }
  }
}

extension View {
  /// Klavyenin üstünde "Bitti" düğmesi (sayı klavyelerinde dönüş tuşu yok).
  func appKeyboardDone(_ title: String) -> some View { modifier(AppKeyboardDoneBar(title: title)) }
}


/// One seek on release. The thumb previews the pending position without restarting playback.
struct PlaybackStrip: View {
  @Environment(\.tokens) private var tokens
  let fraction: Double
  let speed: Float
  let label: (Double) -> String
  let seek: (Double) -> Void
  let changeSpeed: (Float) -> Void
  @GestureState private var pending: Double?
  @State private var expanded = false
  private let rates: [Float] = [0.75, 1, 1.25, 1.5, 2]
  private func title(_ rate: Float) -> String { formatNumber(Double(rate)) + "×" }

  var body: some View {
    let shown = pending ?? min(1, max(0, fraction))
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Text(label(shown)).font(.system(size: 12, weight: .medium)).monospacedDigit()
          .foregroundStyle(tokens.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
        GeometryReader { geo in
          let span = max(1, geo.size.width - 20)
          ZStack(alignment: .leading) {
            Capsule().fill(tokens.fill).frame(height: 6)
            Capsule().fill(tokens.accent).frame(width: 10 + span * shown, height: 6)
            Circle().fill(tokens.surface).frame(width: 20, height: 20)
              .overlay(Circle().strokeBorder(tokens.accent, lineWidth: 2.5))
              .overlay(Circle().fill(tokens.gold).frame(width: 7, height: 7))
              .offset(x: shown * span)
          }.frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
              .updating($pending) { drag, preview, _ in preview = min(1, max(0, (drag.location.x - 10) / span)) }
              .onEnded { drag in seek(min(1, max(0, (drag.location.x - 10) / span))) })
        }.frame(height: 44).accessibilityElement().accessibilityValue(label(shown))
          .accessibilityAdjustableAction { seek(min(1, max(0, shown + ($0 == .increment ? 0.05 : -0.05)))) }
        Button { expanded.toggle() } label: {
          HStack(spacing: 3) {
            Text(title(speed)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            Ionicon(expanded ? "chevron-up" : "chevron-down", size: 12, color: tokens.accent)
          }.foregroundStyle(tokens.accent).padding(.horizontal, 9).frame(height: 30)
            .background(tokens.accentSoft, in: .capsule).frame(height: 44).contentShape(.rect)
        }.buttonStyle(PressableStyle())
      }
      if expanded {
        HStack(spacing: 3) {
          ForEach(rates, id: \.self) { rate in
            Button { changeSpeed(rate); expanded = false } label: {
              Text(title(rate)).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(rate == speed ? tokens.onAccent : tokens.textPrimary)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(rate == speed ? tokens.accent : .clear, in: .capsule)
            }.buttonStyle(PressableStyle()).accessibilityAddTraits(rate == speed ? .isSelected : [])
          }
        }.padding(4).background(tokens.fill, in: .capsule).padding(.bottom, 6)
      }
    }.environment(\.layoutDirection, .leftToRight)
  }
}
