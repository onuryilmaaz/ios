import SwiftUI
import WidgetKit

struct InspirationEntry: TimelineEntry {
  let date: Date
  /// Ana ekran: uygulamanın o günkü içeriği (ayet ya da hadis), yoksa günün ayeti.
  let data: InspirationData?
  /// Kilit ekranı: yalnız ayet.
  let verse: InspirationData?
  let theme: SalahTheme

  static func make(at date: Date, app: InspirationData?, verses: [InspirationVerse], theme: SalahTheme, dayItems: InspirationDay? = nil)
    -> InspirationEntry
  {
    let day = dayKey(date)
    // Kilit ekranı saatlik ayet; ana ekran mantığı aşağıda değişmedi.
    let hourly = LockVerseDay.load(for: day)?.item(at: date)
    // Uygulama o gün için içerik yazdıysa 4 saatlik dilimin öğesi gösterilir (ana ve kilit ekranı aynı).
    if dayItems?.date == day, let slice = dayItems?.item(at: date) {
      return InspirationEntry(date: date, data: slice, verse: hourly ?? slice, theme: theme)
    }
    let verse = InspirationVerse.pick(for: day, in: verses)?.asInspiration
      ?? (app?.type == "ayet" ? app : nil)
    let todays = app?.date == day ? app : nil
    return InspirationEntry(date: date, data: todays ?? verse ?? app, verse: hourly ?? verse, theme: theme)
  }

  /// Widget galerisi: saklı ilk ayetin kısa hali; hiç yoksa genel başlık.
  static func gallerySample(theme: SalahTheme) -> InspirationEntry {
    let stored = InspirationVerse.loadAll().first
    var text = stored?.text ?? WL.t("insp.fallback")
    if text.count > 140 { text = String(text.prefix(140)) + "…" }
    let sample = InspirationData(text: text, source: stored?.source ?? "", type: "ayet", arabic: "", date: stored?.date ?? "")
    return InspirationEntry(date: Date(), data: sample, verse: sample, theme: theme)
  }
}

struct InspirationProvider: TimelineProvider {
  let theme: SalahTheme

  func placeholder(in _: Context) -> InspirationEntry { .gallerySample(theme: theme) }
  func getSnapshot(in context: Context, completion: @escaping (InspirationEntry) -> Void) {
    // Galeri önizlemesi süre sınırına takılırsa sistem boş iskelet gösterir: kısa metin, Arapça font yok.
    if context.isPreview { return completion(.gallerySample(theme: theme)) }
    completion(.make(at: Date(), app: InspirationData.loadRaw(), verses: InspirationVerse.loadAll(), theme: theme,
                     dayItems: InspirationDay.load(for: dayKey(Date()))))
  }
  func getTimeline(in _: Context, completion: @escaping (Timeline<InspirationEntry>) -> Void) {
    let app = InspirationData.loadRaw()
    let verses = InspirationVerse.loadAll()
    let cal = Calendar.current
    let now = Date()
    // Şimdi + önümüzdeki 7 gece yarısı: gün dönümünde uygulama açılmadan yeni ayete geçer.
    let dayItems = InspirationDay.load(for: dayKey(now))
    var entries = [InspirationEntry.make(at: now, app: app, verses: verses, theme: theme, dayItems: dayItems)]
    // Bugünün kalan 4 saatlik dilim başları: sıradaki içeriğe uygulama açılmadan geçer.
    if dayItems != nil {
      let start = cal.startOfDay(for: now)
      for hour in stride(from: InspirationDay.sliceHours, to: 24, by: InspirationDay.sliceHours) {
        guard let boundary = cal.date(byAdding: .hour, value: hour, to: start), boundary > now else { continue }
        entries.append(.make(at: boundary, app: app, verses: verses, theme: theme, dayItems: dayItems))
      }
    }
    // Kilit ekranı: önümüzdeki 24 saatin her saat başı.
    if let thisHour = cal.dateInterval(of: .hour, for: now)?.start {
      for h in 1...24 {
        guard let boundary = cal.date(byAdding: .hour, value: h, to: thisHour) else { continue }
        entries.append(.make(at: boundary, app: app, verses: verses, theme: theme, dayItems: dayItems))
      }
    }
    var midnight = cal.startOfDay(for: now)
    for _ in 0..<7 {
      guard let next = cal.date(byAdding: .day, value: 1, to: midnight) else { break }
      midnight = next
      entries.append(.make(at: midnight, app: app, verses: verses, theme: theme, dayItems: dayItems))
    }
    var seen = Set<Date>()
    entries = entries.sorted { $0.date < $1.date }.filter { seen.insert($0.date).inserted }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

// MARK: - Tip (ayet / hadis)

private struct InspirationStyle {
  let label: String
  let icon: String
  let tint: (SalahTheme) -> Color
}

private func styleForType(_ type: String) -> InspirationStyle {
  let lower = type.lowercased(with: Locale(identifier: "tr_TR"))
  if lower.contains("ayet") || lower.contains("verse") || lower.contains("quran") {
    return InspirationStyle(label: WL.t("insp.verse"), icon: "book.fill") { Color.gold($0) }
  }
  return InspirationStyle(label: WL.t("insp.hadith"), icon: "quote.opening") { Color.gold($0) }
}

private struct InspirationHeader: View {
  let style: InspirationStyle
  let theme: SalahTheme

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: style.icon)
        .font(.system(size: 11, weight: .semibold))
        .foregroundColor(style.tint(theme))
        .widgetAccentable()
      Eyebrow(text: style.label, color: theme.textSecondary)
      Spacer(minLength: 0)
    }
  }
}

private struct SourceLine: View {
  let source: String?
  let style: InspirationStyle
  let theme: SalahTheme
  var size: CGFloat = 11

  var body: some View {
    if let source, !source.isEmpty {
      HStack(spacing: 6) {
        Text(source)
          .font(.system(size: size, weight: .semibold))
          .foregroundColor(theme.textSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
    }
  }
}

/// Okuma metni: uygulamadaki "Günün ayeti" kartıyla aynı sistem yazısı.
private func quoteFont(_ style: Font.TextStyle) -> Font {
  .system(style)
}

// MARK: - Small

struct InspirationSmallView: View {
  let entry: InspirationEntry
  private var t: SalahTheme { entry.theme }
  private var style: InspirationStyle { styleForType(entry.data?.type ?? "") }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      InspirationHeader(style: style, theme: t)
      Text(entry.data?.text ?? WL.t("insp.loading"))
        .font(quoteFont(.subheadline))
        .foregroundColor(t.textPrimary)
        .lineSpacing(2)
        .lineLimit(6)
        .minimumScaleFactor(0.8)
        .layoutPriority(1)
      Spacer(minLength: 0)
      SourceLine(source: entry.data?.source, style: style, theme: t, size: 10)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Medium

struct InspirationMediumView: View {
  let entry: InspirationEntry
  private var t: SalahTheme { entry.theme }
  private var style: InspirationStyle { styleForType(entry.data?.type ?? "") }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      InspirationHeader(style: style, theme: t)
      Text(entry.data?.text ?? WL.t("insp.loading"))
        .font(quoteFont(.callout))
        .foregroundColor(t.textPrimary)
        .lineSpacing(3)
        .lineLimit(5)
        .minimumScaleFactor(0.8)
        .layoutPriority(1)
      Spacer(minLength: 0)
      SourceLine(source: entry.data?.source, style: style, theme: t)
    }
    .padding(16)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Large — Arapça orijinal + meal

struct InspirationLargeView: View {
  let entry: InspirationEntry
  private var t: SalahTheme { entry.theme }
  private var style: InspirationStyle { styleForType(entry.data?.type ?? "") }
  private var arabic: String {
    (entry.data?.arabic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      InspirationHeader(style: style, theme: t)
      Spacer(minLength: 0)

      if !arabic.isEmpty {
        Text(arabic)
          // Osmanlı imla işaretleri (ۡ ٗ) sistem fontunda harfleri koparıyor.
          .font(.custom("KFGQPCHAFSUthmanicScript-Regula", size: 24, relativeTo: .title2))
          .foregroundColor(t.textPrimary)
          .multilineTextAlignment(.trailing)
          .lineSpacing(6)
          .lineLimit(3)
          .minimumScaleFactor(0.7)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .environment(\.layoutDirection, .rightToLeft)
        Rectangle().fill(t.hairline).frame(height: 1)
      }

      Text(entry.data?.text ?? WL.t("insp.loading"))
        .font(quoteFont(.title3))
        .foregroundColor(t.textPrimary)
        .lineSpacing(5)
        .lineLimit(arabic.isEmpty ? 13 : 9)
        .minimumScaleFactor(0.8)
        .layoutPriority(1)

      Spacer(minLength: 0)
      SourceLine(source: entry.data?.source, style: style, theme: t, size: 12)
    }
    .padding(18)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - En büyük boy — ayet ve meal kesilmeden sığan en büyük puntoyla

struct InspirationTallView: View {
  let entry: InspirationEntry
  private var t: SalahTheme { entry.theme }
  private var style: InspirationStyle { styleForType(entry.data?.type ?? "") }
  private var arabic: String {
    (entry.data?.arabic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// (Arapça, meal) punto basamakları, büyükten küçüğe.
  private static let sizes: [(CGFloat, CGFloat)] = [(34, 22), (30, 20), (27, 18), (24, 17), (22, 15), (20, 14), (18, 13)]

  /// `last`: son çare; çok uzun metin sığana kadar küçülür.
  private func block(_ arabicSize: CGFloat, _ textSize: CGFloat, last: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if !arabic.isEmpty {
        Text(arabic)
          .font(.custom("KFGQPCHAFSUthmanicScript-Regula", size: arabicSize, relativeTo: .title2))
          // Yön aşağıda sağdan sola: leading = sağ kenar.
          .multilineTextAlignment(.leading)
          .lineSpacing(arabicSize * 0.25)
          .minimumScaleFactor(last ? 0.6 : 1)
          .frame(maxWidth: .infinity, alignment: .leading)
          .environment(\.layoutDirection, .rightToLeft)
        Rectangle().fill(t.hairline).frame(height: 1)
      }
      Text(entry.data?.text ?? WL.t("insp.loading"))
        .font(.system(size: textSize))
        .lineSpacing(textSize * 0.25)
        .minimumScaleFactor(last ? 0.6 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .foregroundColor(t.textPrimary)
    .fixedSize(horizontal: false, vertical: !last)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      InspirationHeader(style: style, theme: t)
      ViewThatFits(in: .vertical) {
        ForEach(Array(Self.sizes.enumerated()), id: \.offset) { _, s in block(s.0, s.1) }
        block(18, 13, last: true)
      }
      .frame(maxHeight: .infinity)
      SourceLine(source: entry.data?.source, style: style, theme: t, size: 14)
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Lock Screen (Accessory) Views — kilit ekranında yalnız ayet

@available(iOS 16.0, *)
struct InspirationAccessoryRectangularView: View {
  let entry: InspirationEntry
  private var meaning: String { entry.verse?.text ?? WL.t("insp.loading") }
  private var arabic: String { (entry.verse?.arabic ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
  private var ref: String? {
    // Sure adı + ayet no (ör. "Mü'minûn 118"); kaynak yoksa [s:a].
    if let s = entry.verse?.source, !s.isEmpty { return s }
    guard let r = entry.verse?.ref, !r.isEmpty else { return nil }
    return "[\(r)]"
  }

  /// (Arapça, meal) punto basamakları, büyükten küçüğe. Havuz (`lockVerses.json`) yalnız en küçük basamakta tam sığan ayetleri içerir.
  private static let sizes: [(CGFloat, CGFloat)] = [(22, 16), (20, 15), (18, 14), (16, 13), (15, 12), (14, 11), (13, 11), (12, 10)]

  /// Meal ve sonunda küçük sure adı tek metin: ayrı satır yer kaplamaz.
  private func meaningText(_ size: CGFloat) -> Text {
    let body = Text(meaning).font(.system(size: size, weight: .medium))
    guard let ref else { return body }
    return body + Text("  " + ref).font(.system(size: max(9, size - 1), weight: .semibold).monospacedDigit()).foregroundColor(.secondary)
  }

  /// `last`: son çare; meal kesilmez, sığana kadar küçülür.
  private func block(_ arabicSize: CGFloat, _ meaningSize: CGFloat, last: Bool = false) -> some View {
    VStack(spacing: 2) {
      if !arabic.isEmpty {
        Text(arabic)
          .font(.custom("KFGQPCHAFSUthmanicScript-Regula", size: arabicSize))
          .multilineTextAlignment(.trailing)
          .lineLimit(2)
          .minimumScaleFactor(last ? 0.8 : 1)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .environment(\.layoutDirection, .rightToLeft)
      }
      meaningText(meaningSize)
        .multilineTextAlignment(.leading)
        .minimumScaleFactor(last ? 0.7 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .fixedSize(horizontal: false, vertical: !last)
  }

  var body: some View {
    // Kilit ekranı slotu sabit boyutlu: Arapça + mealin tam sığan en büyük puntosu seçilir; meal kesilmez.
    ViewThatFits(in: .vertical) {
      ForEach(Array(Self.sizes.enumerated()), id: \.offset) { _, s in block(s.0, s.1) }
      block(Self.sizes[Self.sizes.count - 1].0, Self.sizes[Self.sizes.count - 1].1, last: true)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .widgetAccentable()
  }
}

@available(iOS 16.0, *)
struct InspirationAccessoryInlineView: View {
  let entry: InspirationEntry
  private var style: InspirationStyle { styleForType("ayet") }

  var body: some View {
    Label {
      Text(((entry.verse?.source).flatMap { $0.isEmpty ? nil : "\($0): " } ?? "") + (entry.verse?.text ?? WL.t("insp.fallback")))
        .lineLimit(1)
    } icon: {
      Image(systemName: style.icon)
    }
  }
}

@available(iOS 16.0, *)
struct InspirationAccessoryCircularView: View {
  let entry: InspirationEntry
  private var style: InspirationStyle { styleForType("ayet") }

  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      Image(systemName: style.icon)
        .font(.system(size: 18, weight: .bold))
    }
    .widgetAccentable()
  }
}

// MARK: - Entry View

struct InspirationWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  let entry: InspirationEntry

  /// Kilit ekranında dokununca o ayet Kur'an'da açılır (`salah://sure/<s>/<a>`); diğerleri ana sayfa.
  private var link: URL? {
    let lock: Bool
    if #available(iOS 16.0, *) { lock = [.accessoryRectangular, .accessoryInline].contains(family) } else { lock = false }
    if lock, let r = entry.verse?.ref {
      let parts = r.split(separator: ":")
      if parts.count == 2, let s = Int(parts[0]), let a = parts[1].split(separator: "-").first.flatMap({ Int($0) }) {
        return URL(string: "salah://sure/\(s)/\(a)")
      }
    }
    return URL(string: "salah://home")
  }

  var body: some View {
    content.widgetURL(link)
  }

  @ViewBuilder private var content: some View {
    switch family {
    case .systemSmall:
      InspirationSmallView(entry: entry)
    case .systemLarge:
      InspirationLargeView(entry: entry)
    case .accessoryRectangular:
      if #available(iOS 16.0, *) { InspirationAccessoryRectangularView(entry: entry) }
    case .accessoryInline:
      if #available(iOS 16.0, *) { InspirationAccessoryInlineView(entry: entry) }
    case .accessoryCircular:
      if #available(iOS 16.0, *) { InspirationAccessoryCircularView(entry: entry) }
    case _ where family.isTall:
      InspirationTallView(entry: entry)
    default:
      InspirationMediumView(entry: entry)
    }
  }
}

// MARK: - Widget Definitions

struct InspirationWidget: Widget {
  let kind = "SalahInspirationWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: InspirationProvider(theme: .dark)) { entry in
      SystemThemed { theme in
        InspirationWidgetEntryView(
          entry: InspirationEntry(date: entry.date, data: entry.data, verse: entry.verse, theme: theme))
          .galleryPlaceholderReadable()
      }
    }
    .contentMarginsDisabled()
    .configurationDisplayName(WL.t("insp.name"))
    .description(WL.t("insp.desc"))
    .supportedFamilies(inspirationSupportedFamilies())
  }
}

/// Home screen + (iOS 16'da) kilit ekranı accessory family'leri.
private func inspirationSupportedFamilies() -> [WidgetFamily] {
  var families = WidgetFamily.withTall([.systemSmall, .systemMedium, .systemLarge])
  if #available(iOS 16.0, *) {
    families.append(contentsOf: [.accessoryRectangular, .accessoryInline, .accessoryCircular])
  }
  return families
}
