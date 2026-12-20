import OSLog
import SwiftUI
import UIKit

/// Yalnız Mushaf'ta yatay okumaya izin verilir; kapatılınca dikeye dönülür.
enum ReadingOrientation {
  static var mask: UIInterfaceOrientationMask = .portrait
  static func set(_ value: UIInterfaceOrientationMask) {
    mask = value
    for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
      scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
      scene.requestGeometryUpdate(.iOS(interfaceOrientations: ReadableLayout.orientations(for: scene.windows.first)))
    }
  }
}

struct MushafReaderView: View {
  @Environment(\.tokens) private var appTokens
  /// Mushaf telefon koyu moddayken de açık kağıt görünümünde kalır.
  private var tokens: Tokens { Tokens(isDark: false) }
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  let initialPage: Int
  /// Baştan açılış sayfası: sonradan atanırsa sayfalayıcı bunu 1'den o sayfaya çevirme sanıyordu.
  @State private var page: Int

  init(initialPage: Int) {
    self.initialPage = initialPage
    _page = State(initialValue: min(604, max(1, initialPage)))
  }
  @State private var chrome = true
  @State private var picker = false
  @State private var themes = false
  @State private var surahs: [Surah] = []
  @State private var detail: Verse?
  @State private var word: MushafWordSelection?
  @State private var initialized = false
  /// Duo açık ve yatayken iki sayfa yan yana (kitap düzeni): sağda tek, solda çift sayfa.
  @State private var book = false
  /// Son bilinen ekran: Duo'nun iç ekranı mı, kitap düzeni mi (katlanma/açılma bundan anlaşılır).
  @State private var screen: MushafScreen?
  /// Katlanma/açılma animasyonu sürerken sayfalayıcının yerine çizilir.
  @State private var fold: BookFold.Fold? = DebugLaunch.quran == "fold" ? .init(opening: true, right: 1, frozenAngle: 40) : nil

  /// Sayfalar yatayda tam ekran genişliğine yerleşir (yan boşluk sayfada `side` ile verilir);
  /// GeometryReader'ın genişliği güvenli alan çıkarılmış hali olduğundan onu kullanınca
  /// yatayda sayfa dar hesaplanıp sola kayıyordu. Yükseklik kabın kendisiyle aynı kalır.
  private func fullSize(_ g: GeometryProxy) -> CGSize {
    CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing, height: g.size.height)
  }

  /// Üst çubuğun güvenli alan altındaki yüksekliği (6 + 35 düğme + 10,5 alt boşluk, sayfa kendi 8 pt'sini ekler).
  private static let chromeHeight: CGFloat = 44
  private var currentSurah: Surah? { surahs.last { ($0.page_number ?? 1) <= page } }
  /// Kitap düzeninde açık iki sayfa (sağdaki önce).
  private var spread: [Int] { book ? [((page + 1) / 2) * 2 - 1, ((page + 1) / 2) * 2] : [page] }
  private func logView() { MushafReadLog.shared.view(spread) }
  /// Çevrilecek yaprakların hattı önden yüklenir; kağıt kalkarken arka yüz hazır olur.
  private func preloadFonts(around value: Int) {
    let script = QuranReadingStore.shared.mushafScript
    guard script != .text, !DebugLaunch.isIsolated else { return }
    let dark = palette.isDark
    for n in [value - 2, value - 1, value + 1, value + 2, value + 3] where (1...604).contains(n) {
      Task { _ = try? await MushafFonts.font(script, page: n, dark: dark) }
    }
  }
  private var palette: MushafPalette { .init(theme: QuranReadingStore.shared.mushafTheme) }
  /// Sayfanın çevresi (üst çubuk, ipucu, menüler): Sepya seçiliyse eski sepya görünümü, değilse Tezhip (açık/koyu uygulama temasıyla).
  private var sepia: Bool { QuranReadingStore.shared.mushafTheme == .sepia }
  private var ct: Tokens { sepia ? Tokens(isDark: false) : appTokens }
  private var surround: Tokens? { sepia ? nil : appTokens }
  /// Çevre zemini: Tezhip'te desenli zemin, Sepya'da düz.
  private var chromeBackground: some View {
    Group { if sepia { ct.canvas.ignoresSafeArea() } else { Color.clear.learnBackground().environment(\.tokens, ct) } }
  }
  private var sheetScheme: ColorScheme { sepia || !appTokens.isDark ? .light : .dark }

  var body: some View {
    reader.environment(\.tokens, tokens).environment(\.colorScheme, .light)
  }

  private var reader: some View {
    GeometryReader { geometry in
      ZStack(alignment: .top) {
        palette.canvas.ignoresSafeArea()
        let side = book ? max(geometry.safeAreaInsets.leading, geometry.safeAreaInsets.trailing) : 0
        Group {
          // Kağıt kıvrılması; cilt yeri (tek sayfa: sağ kenar, kitap: orta) değişince yeniden kurulur.
          MushafCurlPager(page: $page, book: book) { number in pageView(number, geometry: geometry) }
        }
          .id(book)
          .padding(.horizontal, side)
          .ignoresSafeArea()
          .opacity(fold == nil ? 1 : 0)
        if let fold {
          BookFold(fold: fold, size: fullSize(geometry), page: { number, size in
            mushafPage(number, size: size, insets: EdgeInsets(top: geometry.safeAreaInsets.top + Self.chromeHeight, leading: 0, bottom: geometry.safeAreaInsets.bottom, trailing: 0), spine: true)
          }, done: { self.fold = nil })
          .ignoresSafeArea()
        }
        if chrome {
          HStack(spacing: 7) {
            CircleIconButton(icon: "close", size: 35, iconSize: 20, accessibilityLabel: t("common.close")) { Haptics.impact(.light); dismiss() }
            VStack(spacing: 2) {
              Text(currentSurah.map { surahName($0, withSuffix: true) } ?? t("mushaf.title"))
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(ct.textPrimary).lineLimit(1)
              Text(book ? t("mushaf.spread", ["first": spread[0], "second": spread[1], "total": 604]) : t("mushaf.page", ["page": page, "total": 604])).font(.system(size: 12)).monospacedDigit().foregroundStyle(ct.textSecondary)
            }.frame(maxWidth: .infinity)
            if let mark = QuranReadingStore.shared.mushafMark, !spread.contains(mark.page) {
              CircleIconButton(icon: "bookmark", size: 35, iconSize: 17, color: ct.gold, accessibilityLabel: t("mushaf.goToMark", ["page": mark.page])) {
                Haptics.impact(.light); page = mark.page
              }
            }
            if !MushafListening.shared.active {
              CircleIconButton(icon: "headset-outline", size: 35, iconSize: 18, accessibilityLabel: t("mushaf.listen")) {
                Haptics.impact(.medium)
                Task { await MushafListening.shared.start(page: page, surahs: surahs) }
              }
              .tourAnchor("mushaf.listen")
            }
            CircleIconButton(icon: "contrast-outline", size: 35, iconSize: 18, accessibilityLabel: t("mushaf.theme")) { Haptics.impact(.light); themes = true }
              .tourAnchor("mushaf.theme")
            CircleIconButton(icon: "list", size: 35, iconSize: 19, accessibilityLabel: t("mushaf.chooseSurah")) { Haptics.impact(.light); picker = true }
              .tourAnchor("mushaf.surahs")
          }.padding(.horizontal, 14).padding(.top, geometry.safeAreaInsets.top + 6).padding(.bottom, 10.5)
            .environment(\.tokens, ct)
            .background { chromeBackground }.overlay(alignment: .bottom) { Rectangle().fill(ct.line).frame(height: 1) }.ignoresSafeArea(edges: .top)
        }
        if MushafListening.shared.active {
          listeningBar.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, max(geometry.safeAreaInsets.bottom, 14) + 8)
        } else if chrome {
          HStack(spacing: 5.25) {
            Ionicon("information-circle-outline", size: 13, color: sepia ? .white : ct.accent)
            Text(t(QuranReadingStore.shared.mushafWords && MushafService.showsMeanings ? "mushaf.hintWords" : "mushaf.hint")).font(.system(size: 12, weight: .medium)).foregroundStyle(sepia ? .white : ct.ink)
              .multilineTextAlignment(.center).minimumScaleFactor(0.85)
          }.padding(.horizontal, 14).padding(.vertical, 7).background(sepia ? Forest.s900.opacity(0.85) : ct.surface, in: .capsule)
            .overlay { if !sepia { Capsule().stroke(ct.line, lineWidth: 1) } }
            .padding(.horizontal, 21)
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 44).allowsHitTesting(false)
        }
      }
      // Tur bu tam ekran pencerenin içinde çizilir (RootView'un katmanı bunun altında kalır).
      .overlay { if TourStore.shared.tour?.inline == true { TourOverlay() } }
      .statusBarHidden(!chrome)
      .statusBar(palette.isDark ? .light : .dark)
    }
    .onGeometryChange(for: MushafScreen.self) { proxy in
      let full = CGSize(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing, height: proxy.size.height)
      return MushafScreen(book: ReadableLayout.isSplit(full), inner: min(full.width, full.height) >= ReadableLayout.rotatableMinSide)
    } action: { value in
      // Duo açıldı (kapak → iç ekran, yatay): kitap açılır. Katlandı (kitaptan kapak ekranına): kitap kapanır.
      // Katlanınca sistem pencereyi yeni ekranda yeniden kurabilir; önceki ekran bu görünümün dışında tutulur.
      let previous = screen ?? MushafFoldTracker.recent
      #if DEBUG
        MushafFoldTracker.log.notice("ekran: inner=\(value.inner) book=\(value.book) önceki: inner=\(previous?.inner.description ?? "-") book=\(previous?.book.description ?? "-") yeni görünüm=\(screen == nil)")
      #endif
      if let previous, previous.inner != value.inner {
        let right = page % 2 == 1 ? page : page - 1
        if value.inner, value.book { fold = .init(opening: true, right: right) }
        else if !value.inner, previous.book { fold = .init(opening: false, right: right) }
      }
      screen = value
      MushafFoldTracker.last = value
      MushafFoldTracker.at = Date()
      book = value.book
      logView()
    }
    .quranKeepsScreenOn()
    .onAppear {
      guard !initialized else { return }
      initialized = true
      QuranReadingStore.shared.setPage(page)
      MushafService.prefetch(page)
      logView()
      preloadFonts(around: page)
      MushafListening.shared.onPage = { next in withAnimation { page = next } }
      ReadingOrientation.set(.allButUpsideDown)
    }
    .onDisappear {
      ReadingOrientation.set(.portrait)
      StatusBarStyle.apply()
      MushafListening.shared.stop()
      MushafListening.shared.onPage = nil
      Task {
        let pages = await MushafReadLog.shared.flush()
        if pages > 0 { Toast.success(t("mushaf.readLogged", ["count": pages])) }
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { logView() } else { MushafReadLog.shared.pause() }
    }
    .task {
      surahs = await QuranService.surahs()
      MushafService.dropLegacyCache()
      MushafService.prefetch(page)
      if DebugLaunch.quran == nil {
        try? await Task.sleep(for: .milliseconds(2500))
        // Tur sürerken ya da henüz görülmediyse (sayfa yazı tipi yavaş inebilir) üst çubuk açık kalır;
        // tur başlamazsa ya da biterse aşağıdaki görev kapatır.
        let tours = TourStore.shared
        let tourPending = !tours.isDone("mushaf") || !tours.isDone("mushafNew")
        if !Task.isCancelled, tours.tour == nil, !tourPending { withAnimation { chrome = false } }
      }
    }
    // İlk açılışta bir kez: sayfa hareketleri ve sure seçimi.
    .task(id: TourStore.shared.replayNonce) {
      let tour: Tour = TourStore.shared.isDone("mushaf") ? .mushafNew : .mushaf
      let pending = !TourStore.shared.isDone(tour.id)
      await TourStore.shared.startIfNeeded(tour) {
        chrome && detail == nil && word == nil && !picker && !themes && TourStore.shared.anchors["mushaf.page"] != nil
      }
      // Tur başlamadıysa (görülmüş ya da hiç hazır olmadı) çubuk her zamanki gibi kapanır.
      if pending, DebugLaunch.quran == nil, TourStore.shared.tour == nil, chrome { withAnimation { chrome = false } }
    }
    .onChange(of: TourStore.shared.tour == nil) { _, ended in
      if ended, chrome { withAnimation { chrome = false } }
    }
    .onChange(of: page) { old, value in
      Haptics.impact(.light)
      QuranReadingStore.shared.setPage(value)
      MushafService.prefetch(value)
      if book { MushafService.prefetch(value + 2) }
      preloadFonts(around: value)
      // Kitap düzeninde aynı açılımın içindeki geçiş (dinlerken sağdan sola) okuma süresini sıfırlamaz.
      if !book || (old + 1) / 2 != (value + 1) / 2 { logView() }
      // Dinlerken elle sayfa değişirse okuma o sayfadan sürer.
      let listening = MushafListening.shared
      if listening.active, listening.page != value { Task { await listening.start(page: value, surahs: surahs) } }
    }
    .sheet(isPresented: $themes) { themePicker.environment(\.tokens, ct).environment(\.colorScheme, sheetScheme).presentationDetents([.height(560)]).presentationDragIndicator(.visible) }
    .sheet(item: $word) { selected in
      MushafWordCard(selection: selected, script: QuranReadingStore.shared.mushafScript) {
        word = nil
        // Bir pencere kapanırken diğeri açılamaz; kapanış bitince ayet açılır.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { openVerse(selected.word.verse, text: "") }
      }
      .environment(\.tokens, ct).environment(\.colorScheme, sheetScheme).presentationDetents([.height(330)]).presentationDragIndicator(.visible)
      .onDisappear { MushafWordAudio.shared.stop() }
    }
    .sheet(isPresented: $picker) { surahPicker.environment(\.tokens, ct).environment(\.colorScheme, sheetScheme) }
    .sheet(item: $detail) { verse in
      VerseDetailView(surahID: verse.surah_id, name: surahs.first(where: { $0.id == verse.surah_id }).map { surahName($0) } ?? "", verse: verse).environment(\.tokens, ct).environment(\.colorScheme, sheetScheme)
    }
  }

  /// Sayfalayıcının yaprağı: kitap düzeninde yarım ekran, üst çubuk kadar aşağıdan başlar.
  private func pageView(_ number: Int, geometry: GeometryProxy) -> AnyView {
    let full = fullSize(geometry)
    // Üst çubuk (açılışta birkaç saniye görünür) sayfanın üstünü örtmesin: sayfa çubuğun altından başlar.
    var insets = geometry.safeAreaInsets
    insets.top += Self.chromeHeight
    guard book else { return mushafPage(number, size: full, insets: insets, spine: false) }
    let side = max(geometry.safeAreaInsets.leading, geometry.safeAreaInsets.trailing)
    insets.leading = 0
    insets.trailing = 0
    return mushafPage(number, size: CGSize(width: (full.width - 2 * side) / 2, height: full.height), insets: insets, spine: true)
  }

  /// UIKit içinde barınan sayfa: ortam değerleri elle verilir.
  private func mushafPage(_ number: Int, size: CGSize, insets: EdgeInsets, spine: Bool) -> AnyView {
    AnyView(
      MushafPageView(page: number, isCurrent: number == page, size: size, insets: insets, surahs: surahs,
        palette: palette, surround: surround, selectedVerse: detail.map { "\($0.surah_id):\($0.verse_number)" } ?? MushafListening.shared.currentVerse,
        onTap: { withAnimation(.easeInOut(duration: 0.18)) { chrome.toggle() } }, onVerse: { key, text in openVerse(key, text: text) },
        onWord: { selected in Haptics.impact(.light); word = selected })
        .environment(\.layoutDirection, Localizer.shared.layoutDirection)
        // Kitap düzeni: ciltte gölge, dış kenarda okunan/kalan sayfa destesi.
        .overlay { if spine { BookPageEdges(page: number, palette: palette, insets: insets) } }
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.tokens, tokens)
        .environment(\.locale, Localizer.shared.locale)
    )
  }

  private var themePicker: some View {
    VStack(alignment: .leading, spacing: 17.5) {
      Text(t("mushaf.theme")).font(.system(size: 17, weight: .semibold)).foregroundStyle(ct.textPrimary)
      HStack(spacing: 7) {
        ForEach(MushafTheme.allCases, id: \.self) { theme in
          let selected = QuranReadingStore.shared.mushafTheme == theme
          Button { Haptics.impact(.light); QuranReadingStore.shared.setTheme(theme) } label: {
            VStack(spacing: 7) {
              Group {
                Text("بِسۡمِ").font(.custom(QuranFont.name, size: 18)).foregroundStyle(MushafPalette(theme: theme).ink)
              }.frame(maxWidth: .infinity).frame(height: 49)
                .background(MushafPalette(theme: theme).canvas, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? ct.accent : ct.line, lineWidth: 2))
              Text(t("mushaf.themes.\(theme.rawValue)")).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundStyle(selected ? ct.textPrimary : ct.textSecondary)
            }
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Text(t("mushaf.scriptTitle")).font(.system(size: 17, weight: .semibold)).foregroundStyle(ct.textPrimary)
      HStack(spacing: 7) {
        ForEach(MushafScript.allCases, id: \.self) { script in
          let selected = QuranReadingStore.shared.mushafScript == script
          Button { Haptics.impact(.light); QuranReadingStore.shared.setScript(script) } label: {
            Text(t(script.labelKey)).font(.system(size: 13, weight: selected ? .semibold : .regular))
              .foregroundStyle(selected ? ct.textPrimary : ct.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity).frame(height: 38.5)
              .background(ct.surface, in: .capsule)
              .overlay(Capsule().stroke(selected ? ct.accent : ct.line, lineWidth: selected ? 2 : 1))
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      Text(t("quranSettings.ornament")).font(.system(size: 17, weight: .semibold)).foregroundStyle(ct.textPrimary)
      HStack(spacing: 7) {
        ForEach(MushafOrnament.allCases, id: \.self) { ornament in
          let selected = QuranReadingStore.shared.mushafOrnament == ornament
          Button { Haptics.impact(.light); QuranReadingStore.shared.setOrnament(ornament) } label: {
            Text(t(ornament.labelKey)).font(.system(size: 13, weight: selected ? .semibold : .regular))
              .foregroundStyle(selected ? ct.textPrimary : ct.textSecondary).lineLimit(1).minimumScaleFactor(0.8)
              .frame(maxWidth: .infinity).frame(height: 38.5)
              .background(ct.surface, in: .capsule)
              .overlay(Capsule().stroke(selected ? ct.accent : ct.line, lineWidth: selected ? 2 : 1))
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      if QuranReadingStore.shared.mushafScript != .text {
        Text(t("mushaf.scriptNote")).font(.system(size: 12)).foregroundStyle(ct.textSecondary).fixedSize(horizontal: false, vertical: true)
      }
      if MushafService.showsMeanings {
        Toggle(isOn: Binding(get: { QuranReadingStore.shared.mushafWords }, set: { QuranReadingStore.shared.setMushafWords($0) })) {
          VStack(alignment: .leading, spacing: 2) {
            Text(t("mushaf.wordsToggle")).font(.system(size: 15)).foregroundStyle(ct.textPrimary)
            Text(t("mushaf.wordsHint")).font(.system(size: 12)).foregroundStyle(ct.textSecondary)
          }
        }.toggleStyle(AppToggleStyle(tint: ct.accent, spread: true))
      }
      if AuthStore.shared.isAuthenticated {
        Toggle(isOn: Binding(get: { QuranReadingStore.shared.mushafAutoLog }, set: { QuranReadingStore.shared.setMushafAutoLog($0) })) {
          VStack(alignment: .leading, spacing: 2) {
            Text(t("mushaf.autoLog")).font(.system(size: 15)).foregroundStyle(ct.textPrimary)
            Text(t("mushaf.autoLogHint")).font(.system(size: 12)).foregroundStyle(ct.textSecondary)
          }
        }.toggleStyle(AppToggleStyle(tint: ct.accent, spread: true))
      }
      Spacer(minLength: 0)
    }.padding(17.5).background { chromeBackground }
  }

  /// Dinleme çubuğu: duraklat/sürdür, okunan ayet, kapat.
  private var listeningBar: some View {
    let listening = MushafListening.shared
    let barInk: Color = sepia ? .white : ct.learn.heroInk
    let verse = listening.currentVerse?.split(separator: ":").map(String.init)
    return HStack(spacing: 10.5) {
      Button { listening.toggle() } label: {
        Ionicon(listening.isPlaying ? "pause" : "play", size: 18, color: barInk).frame(width: 38.5, height: 38.5).background(barInk.opacity(0.15), in: .circle)
      }.buttonStyle(PressableStyle()).accessibilityLabel(t(listening.isPlaying ? "mushaf.pause" : "mushaf.resume"))
      VStack(alignment: .leading, spacing: 1.75) {
        Text(t("mushaf.listening")).font(.system(size: 12)).foregroundStyle(barInk.opacity(0.75))
        Text(verse.map { t("mushaf.wordVerse", ["surah": $0.first ?? "", "verse": $0.last ?? ""]) } ?? " ")
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(barInk).monospacedDigit()
      }
      Spacer(minLength: 0)
      Button { Haptics.impact(.light); listening.stop() } label: {
        Ionicon("close", size: 18, color: barInk).frame(width: 38.5, height: 38.5).background(barInk.opacity(0.15), in: .circle)
      }.buttonStyle(PressableStyle()).accessibilityLabel(t("mushaf.stopListening"))
    }
    .padding(.horizontal, 10.5).padding(.vertical, 8.75)
    .background(sepia ? Forest.s900.opacity(0.92) : ct.learn.quranHero, in: .capsule)
    .padding(.horizontal, 16)
  }

  private var surahPicker: some View {
    VStack(spacing: 0) {
      HStack {
        Text(t("mushaf.chooseSurah")).font(.system(size: 20, weight: .bold)).foregroundStyle(ct.textPrimary)
        Spacer()
        Button { Haptics.impact(.light); picker = false } label: { Text(t("common.close")).foregroundStyle(ct.accent) }
      }.padding(17.5)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(surahs) { surah in
            Button {
              Haptics.impact(.light); page = min(604, max(1, surah.page_number ?? 1)); picker = false
            } label: {
              HStack {
                Text("\(surah.id)").frame(width: 31.5, alignment: .leading).foregroundStyle(ct.inkSubtle)
                Text(surahName(surah)).foregroundStyle(currentSurah?.id == surah.id ? ct.accent : ct.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
                Text(t("mushaf.pageShort", ["page": surah.page_number ?? 1])).font(.system(size: 13)).foregroundStyle(ct.textSecondary)
              }.font(.system(size: 14)).padding(.vertical, 12.25).contentShape(.rect)
            }.buttonStyle(PressableStyle())
            RowDivider(leading: 36)
          }
        }.padding(.horizontal, 16).padding(.bottom, 24)
      }.scrollIndicators(.hidden)
    }.background { chromeBackground }
  }

  private func openVerse(_ key: String, text: String) {
    let parts = key.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2 else { return }
    Haptics.impact(.light)
    // Önce sayfadaki metin, sheet içinde tam ayet alınır (önceki sayfadan devam edebilir).
    detail = Verse(id: parts[0] * 1000 + parts[1], surah_id: parts[0], verse_number: parts[1], verse_simplified: text,
      page_number: page, juz_number: nil, transcription: nil, translation: .init(id: nil, text: "", author: nil))
  }
}

/// Mushaf'ın son bilinen ekranı: katlanınca pencere yeniden kurulsa da açılma/kapanma anlaşılır.
private enum MushafFoldTracker {
  static var last: MushafScreen?
  static var at = Date.distantPast
  /// Yeni açılan okuyucu için, ancak son birkaç saniyede görülmüşse (katlanma geçişi).
  static var recent: MushafScreen? { Date().timeIntervalSince(at) < 4 ? last : nil }
  #if DEBUG
    static let log = Logger(subsystem: "com.onur6541.salah", category: "mushaf-fold")
  #endif
}

/// Sayfaların ölçülmüş satır genişlikleri (yazı tipi ve sayfa başına bir kez).
private enum MushafPageMetrics {
  static var widest: [String: CGFloat] = [:]

  static func measure(_ data: MushafPage, font: CGFont) -> CGFloat {
    let ct = CTFontCreateWithGraphicsFont(font, 100, nil, nil)
    return data.lines.compactMap { line in line.words.map { MushafFonts.width($0.map { $0.code ?? "" }.joined(), font: ct) } }.max() ?? 0
  }
}

nonisolated private struct MushafScreen: Equatable {
  let book: Bool
  let inner: Bool
}

private struct MushafPageView: View {
  let page: Int
  /// Ekrandaki sayfa: tur yalnız onun bir satırını işaretler.
  var isCurrent = false
  let size: CGSize
  let insets: EdgeInsets
  let surahs: [Surah]
  let palette: MushafPalette
  /// Tezhip çevre (Sepya dışında): sayfa dışındaki şerit ve boşluk bu zeminde, basılı kâğıt yalnız metin alanında.
  var surround: Tokens?
  let selectedVerse: String?
  let onTap: () -> Void
  let onVerse: (String, String) -> Void
  let onWord: (MushafWordSelection) -> Void
  @State private var loadedData: MushafPage?
  /// Medine hattı seçiliyse sayfanın yazı tipi ve en geniş satırı sığdıran boyut (100 punto başına genişlik oranı).
  @State private var loadedFont: CGFont?
  @State private var loadedWidest: CGFloat = 0
  /// Önbellekte hazır sayfa ve hat önce kullanılır: kağıt çevrilirken yaprağın arkası boş/yükleniyor görünmez.
  private var data: MushafPage? { loadedData ?? MushafService.cachedPage(page) }
  private var pageFont: CGFont? { script == .text ? nil : loadedFont ?? MushafFonts.cached(script, page: page, dark: palette.isDark) }
  private var metricsKey: String { "\(script.rawValue)/\(page)/\(palette.isDark)" }
  /// En geniş satırın 100 punto başına genişliği; bir kez ölçülür.
  private var widest: CGFloat {
    if loadedWidest > 0 { return loadedWidest }
    if let known = MushafPageMetrics.widest[metricsKey] { return known }
    guard let pageFont, let data else { return 0 }
    let value = MushafPageMetrics.measure(data, font: pageFont)
    MushafPageMetrics.widest[metricsKey] = value
    return value
  }
  @State private var failed = false
  @State private var attempt = 0
  @Environment(\.tokens) private var tokens
  private var script: MushafScript { QuranReadingStore.shared.mushafScript }

  /// Basılı sayfa düzeni: dış boşluk, kenar işareti sütunu, tezhip bandı ve banttan metne boşluk.
  private static let margin: CGFloat = 12
  private var stripInk: Color { surround?.inkMuted ?? palette.muted }
  /// Basılı kâğıt: Tezhip çevrede yalnız metin ve kenar işareti alanının arkasında.
  private var paper: some View {
    RoundedRectangle(cornerRadius: 8).fill(palette.canvas).overlay { Color.clear.paperTexture(palette).clipShape(.rect(cornerRadius: 8)) }
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(surround?.line ?? .clear, lineWidth: 1))
  }
  private var ornament: MushafOrnament { QuranReadingStore.shared.mushafOrnament }
  private var band: CGFloat { ornament.frameBand }
  private var gap: CGFloat { ornament.frameGap }
  private var outer: CGFloat { 8 + max(insets.leading, insets.trailing) }
  /// Metin bloğunun genişliği.
  private var textWidth: CGFloat { max(1, size.width - 2 * (outer + Self.margin + band + gap)) }

  var body: some View {
    let landscape = size.width > size.height
    let contentW = textWidth
    let available = max(240, size.height - insets.top - insets.bottom - 72 - 2 * (band + gap))
    let font = landscape ? contentW / 18.6 : min(contentW / 18.6, available / 30)
    let lineH = landscape ? font * 2 : available / 15
    let bodyHeight = max(size.height, insets.top + insets.bottom + 72 + 2 * (band + gap) + lineH * 15)
    ZoomingQuranPage(width: size.width, height: bodyHeight, background: UIColor(surround?.canvas ?? palette.canvas)) {
      VStack(spacing: 0) {
        HStack {
          Text(data.map { t("mushaf.juz", ["juz": $0.juz]) } ?? " ")
          Spacer()
          Text(data.flatMap { d in surahs.first { $0.id == d.surahId } }.map { surahName($0, withSuffix: true) } ?? " ")
        }.font(.system(size: 12)).foregroundStyle(stripInk).frame(height: 28)
          .padding(.horizontal, Self.margin)
        HStack(spacing: 0) {
          marginColumn(lineH: lineH, side: .left)
          textBlock(font: font, lineH: lineH)
            .padding(band + gap)
            .background(MushafFrame(palette: palette, band: band, ornament: ornament))
          marginColumn(lineH: lineH, side: .right)
        }
        .environment(\.layoutDirection, .leftToRight)
        .background { if surround != nil { paper.padding(-6) } }
        Text("\(page)").font(.system(size: 12)).monospacedDigit().foregroundStyle(stripInk).frame(height: 28)
      }
      .padding(.horizontal, outer).padding(.top, insets.top + 8).padding(.bottom, insets.bottom + 8)
      .frame(width: size.width, height: bodyHeight)
      .background { if let surround { Color.clear.learnBackground().environment(\.tokens, surround) } else { Color.clear.paperTexture(palette).background(palette.canvas) } }
      .contentShape(.rect).onTapGesture { onTap() }
      .environment(\.tokens, tokens)
    }
    .task(id: "\(attempt)|\(script.rawValue)|\(MushafService.language)|\(palette.isDark)") {
      failed = false
      do {
        let result = try await MushafService.page(page)
        if Task.isCancelled { return }
        loadedData = result
      } catch {
        if !Task.isCancelled { failed = true }
        return
      }
      // Hat yazı tipi gelmezse (çevrimdışı, indirilmemiş) sayfa bilgisayar yazısıyla kalır.
      guard script != .text, let font = try? await MushafFonts.font(script, page: page, dark: palette.isDark), !Task.isCancelled, let data else {
        if !Task.isCancelled { loadedFont = nil }
        return
      }
      loadedWidest = MushafPageMetrics.measure(data, font: font)
      MushafPageMetrics.widest[metricsKey] = loadedWidest
      loadedFont = font
    }
    .accessibilityLabel(t("mushaf.pageA11y", ["page": page]))
  }

  /// Çerçevenin içindeki 15 satır (yüklenemedi / yükleniyor halleri dahil).
  @ViewBuilder private func textBlock(font: Double, lineH: Double) -> some View {
    Group {
      if let data {
        VStack(spacing: 0) {
          if data.centered { Spacer(minLength: 0) }
          ForEach(Array(data.lines.enumerated()), id: \.offset) { index, line in
            lineView(line, index: index, pageData: data, font: font).frame(height: lineH)
          }
          if data.centered { Spacer(minLength: 0) }
        }
      } else if failed {
        VStack(spacing: 14) {
          Ionicon("cloud-offline-outline", size: 32, color: palette.muted)
          Text(t("mushaf.loadFailed")).font(.system(size: 15)).foregroundStyle(palette.muted).multilineTextAlignment(.center)
          AppButton(title: t("common.retry"), variant: .secondary) { attempt += 1 }.frame(width: 160)
        }
      } else {
        VStack { ForEach(0..<15) { _ in Capsule().fill(palette.muted.opacity(0.15)).frame(height: 12).frame(maxHeight: .infinity) } }
      }
    }
    .frame(width: textWidth, height: lineH * 15)
    .environment(\.layoutDirection, Localizer.shared.layoutDirection)
  }

  private enum Side { case left, right }

  /// Dış kenardaki işaret sütunu (tek sayfa sağda olduğundan dış kenarı sağ, çift sayfanın sol).
  private func marginColumn(lineH: Double, side: Side) -> some View {
    let outerSide: Side = page % 2 == 1 ? .right : .left
    let marks = side == outerSide ? data.map(MushafMarks.marks(for:)) ?? [:] : [:]
    return VStack(spacing: 0) {
      ForEach(0..<15, id: \.self) { index in
        Group {
          if let kind = marks[index] { MushafMarginMark(kind: kind, palette: palette, rightSide: side == .right) } else { Color.clear }
        }
        .frame(height: lineH)
      }
    }
    .frame(width: Self.margin)
    .padding(.vertical, band + gap)
  }

  private func lineView(_ line: MushafLine, index: Int, pageData: MushafPage, font: Double) -> some View {
    let mark = QuranReadingStore.shared.mushafMark
    let marked = mark?.page == page && mark?.line == index
    return ZStack(alignment: .trailing) {
      Group {
        if line.kind == "header" {
          SurahCartouche(name: surahs.first(where: { $0.id == line.surahId })?.name_arabic ?? " ", font: font, palette: palette)
        } else if line.kind == "basmala" {
          Text(QuranFont.text(QuranScripture.basmala)).font(.custom(QuranFont.name, size: font)).foregroundStyle(palette.ink)
        } else {
          HStack(spacing: pageData.centered ? font * (pageFont != nil ? 0.15 : 0.3) : 0) {
            ForEach(Array((line.words ?? []).enumerated()), id: \.offset) { index, word in
              wordText(word, font: font, pageData: pageData)
                .fixedSize()
                // Okunan/seçili ayet zeminle de işaretlenir (tecvidli yazıda harf rengi değişmez).
                .background(word.verse == selectedVerse ? palette.accent.opacity(0.2) : .clear, in: .rect(cornerRadius: 5))
                .onTapGesture {
                  if word.isEnd {
                    onVerse(word.verse, verseText(word.verse, pageData: pageData))
                  } else if QuranReadingStore.shared.mushafWords, MushafService.showsMeanings, word.meaning != nil {
                    onWord(.init(word: word, page: page))
                  } else { onTap() }
                }
                .accessibilityLabel(word.isEnd ? t("mushaf.verseA11y", ["verse": word.verse.split(separator: ":").last.map(String.init) ?? ""]) : word.text)
              if !pageData.centered && index < (line.words?.count ?? 0) - 1 { Spacer(minLength: 0) }
            }
          }.environment(\.layoutDirection, .rightToLeft).frame(maxWidth: .infinity, alignment: .center)
        }
      }.frame(maxWidth: .infinity)
      if marked { Ionicon("bookmark", size: 14, color: palette.gold).offset(x: 14) }
    }
    .background(marked ? palette.mark : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
    .onLongPressGesture(minimumDuration: 0.35) {
      QuranReadingStore.shared.toggleMark(page: page, line: index)
      if marked { Haptics.impact(.light); Toast.info(t("mushaf.markRemoved")) }
      else { Haptics.notify(.success); Toast.success(t("mushaf.marked"), t("mushaf.markedDetail", ["page": page, "line": index + 1])) }
    }
    .accessibilityLabel(t(marked ? "mushaf.lineMarkedA11y" : "mushaf.lineA11y", ["line": index + 1]))
    .accessibilityHint(t("mushaf.markHint"))
    .tourAnchor(isCurrent && index == pageData.lines.count / 2 ? "mushaf.page" : nil)
  }

  /// Kelime: Medine hattı yüklüyse sayfa yazı tipindeki kodu, değilse bilgisayar yazısı.
  @ViewBuilder private func wordText(_ word: MushafWord, font: Double, pageData: MushafPage) -> some View {
    let color = word.isEnd && pageFont == nil ? palette.gold : word.verse == selectedVerse ? palette.accent : palette.ink
    if let pageFont, let code = word.code, widest > 0 {
      // En geniş satır sayfa genişliğine sığar; satır yüksekliğini de aşmaz.
      let fit = textWidth * 0.98 / widest * 100
      // Ortalanmış ilk iki sayfada kelimeler arasında boşluk var: hat biraz küçülür.
      let qcfSize = min(fit, font * 2.05) * (pageData.centered ? 0.86 : 1)
      Text(code).font(Font(CTFontCreateWithGraphicsFont(pageFont, qcfSize, nil, nil))).foregroundStyle(color)
    } else {
      Text(QuranFont.text(word.text)).font(.custom(QuranFont.name, size: font)).foregroundStyle(color)
    }
  }

  private func verseText(_ key: String, pageData: MushafPage) -> String {
    var parts: [String] = []
    for line in pageData.lines {
      for word in line.words ?? [] where word.verse == key && !word.isEnd { parts.append(word.text) }
    }
    return parts.joined(separator: " ")
  }
}

/// UIKit'in gerçek zoom davranışı; sayfa yakınlaştırıldığında yatay/dikey kaydırılır.
private struct ZoomingQuranPage<Content: View>: UIViewRepresentable {
  var width: CGFloat
  var height: CGFloat
  var background: UIColor
  @ViewBuilder var content: Content
  func makeCoordinator() -> QuranZoomCoordinator { QuranZoomCoordinator(content: AnyView(content)) }
  func makeUIView(context: Context) -> UIScrollView {
    let scroll = PageScrollView()
    scroll.delegate = context.coordinator
    scroll.minimumZoomScale = 1
    scroll.maximumZoomScale = 1.8
    scroll.showsHorizontalScrollIndicator = false
    scroll.showsVerticalScrollIndicator = false
    scroll.contentInsetAdjustmentBehavior = .never
    scroll.addSubview(context.coordinator.host.view)
    return scroll
  }
  func updateUIView(_ scroll: UIScrollView, context: Context) {
    context.coordinator.host.rootView = AnyView(content)
    let changed = context.coordinator.lastSize != CGSize(width: width, height: height)
    if changed {
      scroll.setZoomScale(1, animated: false)
      context.coordinator.host.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
      context.coordinator.lastSize = CGSize(width: width, height: height)
    }
    context.coordinator.host.view.backgroundColor = background
    scroll.contentSize = CGSize(width: width * scroll.zoomScale, height: height * scroll.zoomScale)
    scroll.backgroundColor = background
  }
}

/// Sayfa kaydırıcısı yatay hareketi kağıt çevirmeye bırakır: yakınlaşmamışken yalnız dikey kaydırmada başlar.
private final class PageScrollView: UIScrollView {
  override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
    guard gesture === panGestureRecognizer, zoomScale <= minimumZoomScale + 0.01 else { return super.gestureRecognizerShouldBegin(gesture) }
    let velocity = panGestureRecognizer.velocity(in: self)
    return abs(velocity.y) > abs(velocity.x) && super.gestureRecognizerShouldBegin(gesture)
  }
}

private final class QuranZoomCoordinator: NSObject, UIScrollViewDelegate {
  let host: UIHostingController<AnyView>
  var lastSize = CGSize.zero
  init(content: AnyView) {
    host = UIHostingController(rootView: content)
    // Güvenli alan boşluğu sayfada elle veriliyor (`side`, `insets`). Barındırıcı bunu
    // bir kez daha uygularsa yatayda içerik çentik payı kadar yana kayıyordu.
    host.safeAreaRegions = []
  }
  func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }
}
