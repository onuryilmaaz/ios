import SwiftUI

/// Yapay zekâ asistanı (Sor sekmesi). RN: screens/user/AssistantScreen.tsx
/// Sohbet yalnız bellekte tutulur (RN ile aynı); yanıt arayüz dilinde istenir.
@Observable
final class AssistantModel {
  struct Message: Identifiable, Equatable {
    enum Role: String { case user, model }
    let id = UUID()
    let role: Role
    let text: String
    var sources: [Source] = []
    var reportable = false
  }

  /// Sunucunun `sources` alanı (opsiyonel; eski sunucuda yok).
  struct Source: Decodable, Equatable, Hashable {
    let id: String?
    let title: String
    let publisher: String?
    let url: String?
  }

  private(set) var messages: [Message] = AssistantModel.debugMessages
  private(set) var loading = false
  private(set) var resets = 0
  /// 402 ile geri çevrilen mesaj (yazı alanına geri konur).
  var rejected: String?

  /// Yalnız Debug önizlemesi: `-SalahDebugAssistant chat` örnek sohbet gösterir.
  private static var debugMessages: [Message] {
    #if DEBUG
      guard UserDefaults.standard.string(forKey: "SalahDebugAssistant") == "chat" else { return [] }
      return [
        Message(role: .user, text: t("assistant.suggest.wudu")),
        Message(
          role: .model,
          text: "Abdest, namaz gibi ibadetler için gereken temizliktir. **Farzları dörttür:**\n1. **Yüzü yıkamak:** Alından çene altına kadar.\n2. **Kolları dirseklerle birlikte yıkamak.**\n3. **Başın dörtte birini mesh etmek.**\n4. **Ayakları topuklarla birlikte yıkamak.**\n- Başlarken \"Bismillah\" denir.\n- Sıraya dikkat edilir.\nAbdeste başlarken şu dua okunur:\nبِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيمِ",
          sources: [
            Source(id: "diyanet-namaz", title: "Namazın Kılınışı", publisher: "Diyanet", url: "https://diyanet.gov.tr"),
            Source(id: "tdv-abdest", title: "Abdest maddesi", publisher: "TDV İslam Ansiklopedisi", url: "https://islamansiklopedisi.org.tr"),
          ]),
      ]
    #else
      return []
    #endif
  }

  /// Debug örnek sohbetin ilk mesaj sayısı (yazı makinesi yalnız bundan sonrakilerde).
  static var initialCount: Int { debugMessages.count }

  func send(_ text: String) async {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !loading else { return }
    Haptics.impact(.light)
    messages.append(Message(role: .user, text: trimmed))
    loading = true
    defer { loading = false }

    struct Response: Decodable {
      struct Payload: Decodable {
        let reply: String?
        let sources: [Source]?
      }
      let data: Payload?
    }
    let history = Self.history(messages)
    do {
      let res = try await APIClient.shared.post(
        "/assistant/chat",
        body: ["messages": .array(history), "language": .string(Localizer.shared.serverLanguage)],
        as: Response.self)
      messages.append(Message(role: .model, text: res.data?.reply ?? t("assistant.fallbackReply"), sources: res.data?.sources ?? [], reportable: res.data?.reply != nil))
    } catch {
      // Plus gerekli: mesaj yazı alanına döner, paywall açılır.
      if (error as? APIError)?.status == 402 {
        if messages.last?.role == .user { messages.removeLast() }
        rejected = trimmed
        PlusFlow.shared.denied(.assistant)
        return
      }
      let unavailable = (error as? APIError)?.status == 503
      messages.append(Message(role: .model, text: t(unavailable ? "assistant.unavailable" : "assistant.error")))
    }
  }

  /// Sunucu sınırları: son 20 mesaj, metin en çok 2000 karakter (UTF-16; boş metin gönderilmez).
  static func history(_ messages: [Message]) -> [JSONValue] {
    messages.filter { !$0.text.isEmpty }.suffix(20).map { message in
      var text = message.text
      while text.utf16.count > 2000 { text.removeLast(max(1, (text.utf16.count - 2000) / 2)) }
      return .object(["role": .string(message.role.rawValue), "text": .string(text)])
    }
  }

  func clear() {
    messages = []
    resets += 1
  }
}

struct AssistantView: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  @State private var model = AssistantModel()
  @State private var input = ""
  @FocusState private var focused: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var topic = "wudu"
  @State private var revealing: UUID?
  @State private var revealCount = 0

  private static let topics: [(id: String, icon: String)] = [
    ("wudu", "water-outline"), ("ghusl", "body-outline"), ("tayammum", "hand-left-outline"),
    ("prayer", "moon-outline"), ("witr", "sparkles-outline"), ("friday", "calendar-outline"),
    ("qada", "time-outline"), ("sahw", "layers-outline"), ("women", "female-outline"),
  ]

  var body: some View {
    VStack(spacing: 0) {
      StandardHeader(title: t("assistant.title"), showBackButton: false) {
        HStack(spacing: 7) {
          if !model.messages.isEmpty {
            Button {
              Haptics.impact(.medium)
              AppAlert.confirm(
                t("assistant.clearTitle"), t("assistant.clearConfirm"),
                confirmText: t("assistant.clearConfirmButton"), cancelText: t("common.cancel"), destructive: true
              ) { model.clear() }
            } label: {
              Ionicon("create-outline", size: 18, color: tokens.learn.accent)
                .frame(width: 31.5, height: 31.5)
                .background(tokens.learn.chip, in: .circle)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(t("assistant.newChat"))
          }
          ProfileButton()
        }
      }

      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 14) {
            if model.messages.isEmpty {
              intro
            } else {
              ForEach(model.messages) { message in
                bubble(message).transition(.opacity.combined(with: .move(edge: .bottom)))
              }
            }
            if model.loading { typing.transition(.opacity) }
            Color.clear.frame(height: 1).id("bottom")
          }
          .padding(16)
          .padding(.bottom, 8)
          .animation(.easeOut(duration: 0.22), value: model.messages)
          .animation(.easeOut(duration: 0.2), value: model.loading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .simultaneousGesture(TapGesture().onEnded { if focused { focused = false } })
        .onChange(of: model.messages.count) {
          withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
          if let last = model.messages.last, last.role == .model, !reduceMotion, !last.text.isEmpty, model.messages.count > AssistantModel.initialCount {
            revealCount = 0
            revealing = last.id
          } else {
            revealing = nil
          }
        }
        .onChange(of: revealCount) { if revealCount % 6 == 0 { proxy.scrollTo("bottom", anchor: .bottom) } }
        .tourScroll(proxy, top: nil)
        .onChange(of: model.loading) { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
      }

      composer
    }
    .learnBackground()
    .toolbar(.hidden, for: .navigationBar)
    .task(id: revealing) {
      guard let id = revealing, let message = model.messages.first(where: { $0.id == id }) else { return }
      let total = Self.wordCount(message.text)
      while revealCount < total, revealing == id {
        try? await Task.sleep(for: .milliseconds(28))
        if Task.isCancelled { return }
        revealCount += 1
      }
      if revealing == id { revealing = nil }
    }
    // İlk cevap gelince bir kez: basılı tutup kopyalama.
    .task(id: model.messages.count) {
      guard AuthStore.shared.isAuthenticated, !TourStore.shared.isDone(Tour.assistantChat.id),
        !model.loading, model.messages.contains(where: { $0.role == .model })
      else { return }
      focused = false
      await TourStore.shared.startIfNeeded(.assistantChat) { !model.loading && TourStore.shared.anchors["assistant.copy"] != nil }
    }
    // Sekmeye girişliyken ilk girişte bir kez (boş sohbet ekranında).
    .task(id: TourStore.shared.replayNonce) {
      guard AuthStore.shared.isAuthenticated else { return }
      await TourStore.shared.startIfNeeded(.assistant) {
        model.messages.isEmpty && !focused && TourStore.shared.anchors["assistant.intro"] != nil
      }
    }
  }

  // MARK: - Boş durum

  private var intro: some View {
    let look = tokens.learn
    let questions = (1...3).map { "assistant.q.\(topic)\($0)" }
    let topicIcon = Self.topics.first { $0.id == topic }?.icon ?? "help-circle-outline"
    return VStack(spacing: 16) {
      VStack(spacing: 0) {
        AssistantHeroEmblem(spinIn: model.resets > 0)
          .id(model.resets)
        Text(t("assistant.introTitle"))
          .font(.system(size: 26, weight: .bold))
          .foregroundStyle(look.ink)
          .multilineTextAlignment(.center)
          .padding(.top, 10)
        Text(t("assistant.introText"))
          .font(.system(size: 15))
          .lineSpacing(3)
          .foregroundStyle(look.muted)
          .multilineTextAlignment(.center)
          .padding(.top, 5)
        LearnRumiLine().padding(.vertical, 12)
        Text(t("assistant.introSource"))
          .font(.system(size: 13, weight: .medium))
          .lineSpacing(2)
          .foregroundStyle(look.accent)
          .multilineTextAlignment(.center)
      }
      .padding(.horizontal, 8)
      .frame(maxWidth: .infinity)
      .tourAnchor("assistant.intro")

      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(Self.topics, id: \.id) { item in
            let selected = topic == item.id
            Button {
              Haptics.impact(.light)
              withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { topic = item.id }
            } label: {
              HStack(spacing: 6) {
                Ionicon(item.icon, size: 15, color: selected ? look.tabSelectedInk : look.accent)
                Text(t("assistant.topic.\(item.id)"))
                  .font(.system(size: 14, weight: .semibold))
                  .foregroundStyle(selected ? look.tabSelectedInk : look.tabInk)
                  .lineLimit(1)
              }
              .padding(.horizontal, 18)
              .frame(height: 38)
              .background(selected ? look.tabSelected : look.tab, in: LearnCartouche())
              .overlay(LearnCartouche().stroke(look.gold.opacity(selected ? 0 : 0.45), lineWidth: 1))
            }
            .buttonStyle(AssistantScaleStyle())
          }
        }
        .padding(.horizontal, 16)
      }
      .scrollIndicators(.hidden)
      .padding(.horizontal, -16)

      VStack(spacing: 9) {
        ForEach(Array(questions.enumerated()), id: \.element) { index, key in
          AssistantStagger(index: index) {
            Button {
              Haptics.impact(.light)
              Task { await model.send(t(key)) }
            } label: {
              HStack(spacing: 12) {
                Ionicon(topicIcon, size: 18, color: look.accent)
                  .frame(width: 34, height: 34)
                  .background(look.accentSoft, in: .circle)
                Text(t(key))
                  .font(.system(size: 14.5, weight: .medium))
                  .lineSpacing(2)
                  .foregroundStyle(look.ink)
                  .multilineTextAlignment(.leading)
                  .fixedSize(horizontal: false, vertical: true)
                  .frame(maxWidth: .infinity, alignment: .leading)
                Ionicon(dirIcon("arrow-forward"), size: 18, color: look.accent)
              }
              .padding(13)
              .contentShape(.rect)
              .background(look.quranCard, in: .rect(cornerRadius: 21))
              .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
            }
            .buttonStyle(AssistantScaleStyle())
          }
        }
      }
      .id(topic)
      .tourAnchor("assistant.suggestions")
    }
    .padding(.top, 6)
  }

  // MARK: - Mesajlar

  @ViewBuilder
  private func bubble(_ m: AssistantModel.Message) -> some View {
    let look = tokens.learn
    if m.role == .user {
      HStack {
        Spacer(minLength: 48)
        Text(m.text)
          .font(.system(size: 15))
          .lineSpacing(5)
          .foregroundStyle(.white)
          .padding(.horizontal, 14)
          .padding(.vertical, 10.5)
          .background((tokens.isDark ? Accent.s700 : Accent.s800), in: UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 21, bottomTrailingRadius: 7, topTrailingRadius: 21))
          .onLongPressGesture { copy(m.text) }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    } else {
      let shape = UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 7, bottomTrailingRadius: 21, topTrailingRadius: 21)
      HStack(alignment: .top, spacing: 8) {
        AssistantEmblem(size: 30, spinning: revealing == m.id).padding(.top, 2)
        VStack(alignment: .leading, spacing: 8) {
          MarkdownText(text: shownText(m), size: 15, color: look.ink, lineSpacing: 5)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(look.quranCard, in: shape)
            .overlay(shape.stroke(look.quranLine, lineWidth: 1))
            .onLongPressGesture { copy(m.text) }
            .onTapGesture { if revealing == m.id { revealing = nil } }
            .tourAnchor(m.id == model.messages.last(where: { $0.role == .model })?.id ? "assistant.copy" : nil)
          if revealing != m.id {
            if !m.sources.isEmpty { sourceChips(m.sources) }
            actions(m)
          }
        }
        Spacer(minLength: 20)
      }
    }
  }

  private func sourceChips(_ sources: [AssistantModel.Source]) -> some View {
    let look = tokens.learn
    return VStack(alignment: .leading, spacing: 6) {
      Text(t("assistant.sourcesLabel"))
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(look.muted)
      ForEach(sources, id: \.self) { source in
        let label = [source.publisher, source.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
        let url = source.url.flatMap { URL(string: $0) }
        Button {
          guard let url else { return }
          Haptics.impact(.light)
          openURL(url)
        } label: {
          HStack(spacing: 6) {
            LearnStar().fill(look.gold).frame(width: 9, height: 9)
            Text(label)
              .font(.system(size: 12.5, weight: .medium))
              .foregroundStyle(look.accent)
              .lineLimit(1)
            if url != nil { Ionicon("open-outline", size: 12, color: look.gold) }
          }
          .padding(.horizontal, 11)
          .padding(.vertical, 6.5)
          .background(look.chip, in: .capsule)
          .overlay(Capsule().stroke(look.gold.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(url == nil)
      }
    }
  }

  private func actions(_ m: AssistantModel.Message) -> some View {
    let look = tokens.learn
    return FlowLayout(spacing: 6) {
      Button {
        copy(m.text)
      } label: {
        actionLabel("copy-outline", t("assistant.copy"))
      }
      .buttonStyle(PressableStyle())
      ShareLink(item: Markdown.strip(m.text)) {
        actionLabel("share-outline", t("assistant.share"))
      }
      .simultaneousGesture(TapGesture().onEnded { Haptics.impact(.light) })
      if m.reportable { AiReportButton(reply: m.text) }
    }
    .foregroundStyle(look.muted)
  }

  private func actionLabel(_ icon: String, _ title: String) -> some View {
    HStack(spacing: 5) {
      Ionicon(icon, size: 14, color: tokens.learn.muted)
      Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(tokens.learn.muted)
    }
    .padding(.horizontal, 8)
    .frame(height: 28)
    .contentShape(.rect)
  }

  private var typing: some View {
    let look = tokens.learn
    return HStack(alignment: .center, spacing: 8) {
      AssistantEmblem(size: 30, spinning: true)
      TypingDots()
        .padding(.horizontal, 17.5)
        .padding(.vertical, 14)
        .background(look.quranCard, in: UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 5.25, bottomTrailingRadius: 21, topTrailingRadius: 21))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 21, bottomLeadingRadius: 5.25, bottomTrailingRadius: 21, topTrailingRadius: 21).stroke(look.quranLine, lineWidth: 1))
      Spacer()
    }
  }

  // MARK: - Giriş alanı

  private var composer: some View {
    let look = tokens.learn
    let canSend = !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.loading
    return VStack(spacing: 5) {
      HStack(alignment: .bottom, spacing: 7) {
        TextField("", text: $input, prompt: Text(t("assistant.placeholder")).foregroundStyle(tokens.inkPlaceholder), axis: .vertical)
          .font(.system(size: 15))
          .foregroundStyle(look.ink)
          .tint(look.accent)
          .lineLimit(1...5)
          .focused($focused)
          .disabled(model.loading)
          .padding(.horizontal, 14)
          .padding(.vertical, 10.5)
        if focused {
          Button {
            Haptics.impact(.light)
            focused = false
          } label: {
            Ionicon("chevron-down", size: 20, color: look.muted)
              .frame(width: 38.5, height: 38.5)
              .background(look.chip, in: .circle)
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("assistant.hideKeyboard"))
          .transition(.opacity)
        }
        Button {
          Haptics.impact(.medium)
          let text = input
          input = ""
          Task {
            await model.send(text)
            if let rejected = model.rejected {
              model.rejected = nil
              if input.isEmpty { input = rejected }
            }
          }
        } label: {
          ZStack {
            Ionicon("arrow-up", size: 22, color: canSend ? look.onAccent : tokens.inkPlaceholder)
            if canSend {
              LearnStar().fill(look.goldLight).frame(width: 8, height: 8).offset(x: 12, y: -12)
            }
          }
          .frame(width: 38.5, height: 38.5)
          .background(canSend ? look.accent : tokens.lineStrong, in: .circle)
          .scaleEffect(canSend ? 1 : 0.92)
          .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: canSend)
        }
        .buttonStyle(PressableStyle(pressedOpacity: 0.85))
        .disabled(!canSend)
        .accessibilityLabel(t("assistant.send"))
      }
      .padding(5.25)
      .background(look.quranCard, in: .rect(cornerRadius: 21))
      .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
      .tourAnchor("assistant.composer")

      Text(t("assistant.disclaimer"))
        .font(.system(size: 11))
        .foregroundStyle(look.muted)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 12)
    }
    .padding(.horizontal, 10.5)
    .padding(.top, 7)
    .padding(.bottom, 8)
  }

  private func shownText(_ m: AssistantModel.Message) -> String {
    guard revealing == m.id else { return m.text }
    var words = 0
    var inWord = false
    var cut = m.text.endIndex
    for index in m.text.indices {
      let isSpace = m.text[index].isWhitespace
      if !isSpace && !inWord {
        words += 1
        if words > revealCount { cut = index; break }
      }
      inWord = !isSpace
    }
    var out = String(m.text[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
    if out.components(separatedBy: "**").count % 2 == 0 { out += "**" }
    return out
  }

  private static func wordCount(_ text: String) -> Int {
    var words = 0
    var inWord = false
    for ch in text {
      if !ch.isWhitespace && !inWord { words += 1 }
      inWord = !ch.isWhitespace
    }
    return words
  }

  private func copy(_ text: String) {
    UIPasteboard.general.string = Markdown.strip(text)
    Haptics.notify(.success)
    Toast.success(t("assistant.copied"), t("assistant.copiedMessage"))
  }
}

/// "Yazıyor" göstergesi: sırayla parlayan üç küçük 8 köşeli yıldız.
private struct TypingDots: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let time = context.date.timeIntervalSinceReferenceDate
      HStack(spacing: 6) {
        ForEach(0..<3, id: \.self) { i in
          let v = reduceMotion ? 0.6 : (sin((time - Double(i) * 0.25) * .pi / 0.6) + 1) / 2
          LearnStar()
            .fill(i == 1 ? tokens.learn.gold : tokens.learn.accent)
            .frame(width: 10, height: 10)
            .opacity(0.25 + v * 0.75)
        }
      }
    }
    .accessibilityLabel(t("common.loading"))
  }
}

/// Basınca hafif ölçeklenen düğme stili (hareketi azalt açıksa ölçek yok).
private struct AssistantScaleStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
  }
}

/// Soru kartları için kademeli belirme.
private struct AssistantStagger<Content: View>: View {
  let index: Int
  @ViewBuilder var content: Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var shown = false

  var body: some View {
    content
      .opacity(shown || reduceMotion ? 1 : 0)
      .offset(y: shown || reduceMotion ? 0 : 10)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.3).delay(Double(index) * 0.07)) { shown = true }
      }
  }
}

/// Karşılama amblemi: altın çizgiyle kendini çizen mihrap kemeri ve şemse, çok yavaş dönen ince dış halka.
private struct AssistantHeroEmblem: View {
  var spinIn = false
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var progress: CGFloat = 0
  @State private var spin: Double = 0

  var body: some View {
    let look = tokens.learn
    let size: CGFloat = 104
    ZStack {
      TimelineView(.animation(paused: reduceMotion)) { context in
        let angle = reduceMotion ? 0 : (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)) / 60 * 360
        Circle()
          .stroke(look.gold.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
          .rotationEffect(.degrees(angle))
      }
      LearnMihrab(rise: 14)
        .trim(from: 0, to: progress)
        .stroke(look.gold, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        .frame(width: size * 0.62, height: size * 0.74)
      ZStack {
        LearnRosette(points: 8)
          .trim(from: 0, to: progress)
          .stroke(look.accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        LearnStar()
          .trim(from: 0, to: progress)
          .stroke(look.gold, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
          .padding(10)
        LearnStar(rotation: 0).fill(look.gold).frame(width: 7, height: 7).opacity(progress)
      }
      .frame(width: size * 0.4, height: size * 0.4)
      .offset(y: size * 0.06)
      .rotationEffect(.degrees(spin))
    }
    .frame(width: size, height: size)
    .onAppear {
      if reduceMotion {
        progress = 1
        return
      }
      if spinIn { spin = -180 }
      withAnimation(.easeInOut(duration: 1.2)) { progress = 1 }
      if spinIn { withAnimation(.easeOut(duration: 0.7)) { spin = 0 } }
    }
    .accessibilityHidden(true)
  }
}

/// Asistan amblemi: zümrüt 8 köşeli yıldız, içinde altın ince yıldız. `spinning` iken yavaşça döner.
private struct AssistantEmblem: View {
  let size: CGFloat
  var spinning = false
  @Environment(\.tokens) private var tokens
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let look = tokens.learn
    TimelineView(.animation(paused: reduceMotion || !spinning)) { context in
      let angle = (reduceMotion || !spinning) ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6 * 360
      ZStack {
        LearnStar().fill(look.hero)
        LearnStar().stroke(look.goldLight.opacity(0.85), lineWidth: max(1, size / 40)).padding(size * 0.1)
        LearnStar(rotation: 0).fill(look.goldLight).frame(width: size * 0.3, height: size * 0.3)
      }
      .rotationEffect(.degrees(angle))
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}
