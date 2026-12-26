import SwiftUI

/// Haftalık / aylık özet. RN: components/insights/RecapCard.tsx
struct RecapCard: View {
  @Environment(\.tokens) private var tokens
  @State private var period: InsightsStore.Period = .week
  @State private var sharing: InsightsStore.Recap?

  private static let prayers = ["fajr", "dhuhr", "asr", "maghrib", "isha"]

  var body: some View {
    // Üyelik biterse 30 günlük seçim haftalığa düşer.
    if let recap = InsightsStore.shared.recap(PlusFeature.insights.locked ? .week : period) {
      let pct = Int((Double(recap.prayers) / Double(max(1, recap.possiblePrayers)) * 100).rounded())
      let activities = ActivityType.allCases.filter { recap.activities[$0.rawValue] != nil }

      Card {
        HStack {
          segmented
          Spacer()
          Button {
            Haptics.impact(.light)
            sharing = recap
          } label: {
            Ionicon("share-outline", size: 16, color: tokens.inkMuted)
              .frame(width: 31.5, height: 31.5)
              .background(tokens.fill, in: .circle)
              .contentShape(.rect.inset(by: -8))
          }
          .buttonStyle(PressableStyle())
          .accessibilityLabel(t("insights.recap.share"))
        }

        Text(Self.range(recap))
          .font(.system(size: 13))
          .foregroundStyle(tokens.textSecondary)
          .padding(.top, 14)

        HStack(alignment: .firstTextBaseline) {
          (Text("\(recap.prayers)").font(.system(size: 34, weight: .semibold)).foregroundStyle(tokens.textPrimary)
            + Text(verbatim: " / \(recap.possiblePrayers)").font(.system(size: 17)).foregroundStyle(tokens.textSecondary))
            .tabularNumbers()
          Spacer()
          Text(verbatim: (Double(pct) / 100).formatted(.percent.locale(Localizer.shared.locale)))
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tokens.pick(Accent.s300, Accent.s700, styled: tokens.accent))
            .tabularNumbers()
        }
        .padding(.top, 3.5)

        ProgressBar(fraction: Double(pct) / 100, height: 7, fill: tokens.accent)
          .padding(.top, 7)

        HStack {
          ForEach(Array(Self.prayers.enumerated()), id: \.element) { i, p in
            if i > 0 { Spacer(minLength: 0) }
            let n = recap.byPrayerTime[p] ?? 0
            VStack(spacing: 3.5) {
              Capsule()
                .fill(tokens.fill)
                .frame(width: 8.75, height: 49)
                .overlay(alignment: .bottom) {
                  Capsule().fill(Gold.s400).frame(height: 49 * min(1, Double(n) / Double(max(1, recap.days))))
                }
                .clipShape(.capsule)
              Text(prayerLabel(p))
                .font(.system(size: 12))
                .foregroundStyle(tokens.textSecondary)
              Text("\(n)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tokens.pick(Forest.s200, Forest.s700, styled: tokens.ink))
                .tabularNumbers()
            }
          }
        }
        .padding(.top, 14)

        HStack(spacing: 7) {
          stat(recap.perfectDays, t("insights.recap.perfectDays"))
          stat(recap.kaza, t("insights.recap.kaza"))
          stat(recap.quranPages, t("insights.recap.quranPages"))
        }
        .padding(.top, 14)

        if !activities.isEmpty {
          FlowLayout(spacing: 7) {
            ForEach(activities) { a in
              HStack(spacing: 5.25) {
                Ionicon(a.activitySymbol, size: 13, color: tokens.accent)
                Text("\(a.label) · \(recap.activities[a.rawValue] ?? 0)")
                  .font(.system(size: 13))
                  .foregroundStyle(tokens.pick(Accent.s200, Accent.s700, styled: tokens.accent))
              }
              .padding(.horizontal, 10.5)
              .padding(.vertical, 5.25)
              .background(tokens.accentSoft, in: .capsule)
            }
          }
          .padding(.top, 14)
        }
      }
      .fullScreenCover(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
        if let sharing { RecapShareSheet(recap: sharing, range: Self.range(sharing)).environment(\.tokens, tokens) }
      }
    }
  }

  private var segmented: some View {
    HStack(spacing: 0) {
      ForEach([InsightsStore.Period.week, .month], id: \.self) { p in
        let locked = p == .month && PlusFeature.insights.locked
        let selected = period == p && !locked
        Button {
          Haptics.impact(.light)
          PlusFlow.shared.require(p == .month ? .insights : nil, when: p == .month) {
            period = p
            if p == .month && InsightsStore.shared.recap(.month) == nil { Task { await InsightsStore.shared.fetchAll() } }
          }
        } label: {
          HStack(spacing: 4) {
            Text(t("personalGoal.period", ["days": p == .week ? 7 : 30]))
            if locked { Ionicon("sparkles", size: 11, color: tokens.gold) }
          }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(selected ? tokens.onAccent : tokens.textSecondary)
            .padding(.horizontal, 12.25)
            .padding(.vertical, 5.25)
            .background(selected ? tokens.accent : .clear, in: .capsule)
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .padding(3.5)
    .background(tokens.fill, in: .capsule)
  }

  private func stat(_ value: Int, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 1.75) {
      Text("\(value)")
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(tokens.textPrimary)
        .tabularNumbers()
      Text(label)
        .font(.system(size: 12))
        .foregroundStyle(tokens.textSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(10.5)
    .background(tokens.pick(Forest.s800, Forest.s50, styled: tokens.fill), in: .rect(cornerRadius: 14))
  }

  /// "28 Eylül - 4 Ekim"
  private static func range(_ r: InsightsStore.Recap) -> String {
    let style = Date.FormatStyle.dateTime.day().month(.wide).locale(Localizer.shared.locale)
    let from = Heatmap.parse(r.from)?.formatted(style) ?? r.from
    let to = Heatmap.parse(r.to)?.formatted(style) ?? r.to
    return "\(from) - \(to)"
  }
}

/// Son 12 ayın namaz ısı haritası. RN: components/insights/HeatmapCard.tsx
struct HeatmapCard: View {
  @Environment(\.tokens) private var tokens
  /// Geçmiş bir güne dokunulunca (YYYY-AA-GG).
  var onSelect: ((String) -> Void)?
  @State private var visible = false
  @State private var scrolled = false

  // Güne dokunulabilsin diye hücreler parmak boyutuna yakın.
  private let cell: CGFloat = 20
  private let gap: CGFloat = 4

  var body: some View {
    if let history = InsightsStore.shared.history {
      let columns = Heatmap.build(history)
      let summary = Heatmap.summarize(history)
      let weekdays = Localizer.shared.list("common.weekdaysShort")

      Card {
        Text(t("insights.heatmap.title"))
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(tokens.textPrimary)
        Text(summaryText(summary))
          .font(.system(size: 13))
          .foregroundStyle(tokens.textSecondary)
          .tabularNumbers()
          .padding(.top, 1.75)
        if onSelect != nil {
          Text(t("insights.heatmap.tapHint"))
            .font(.system(size: 13))
            .foregroundStyle(tokens.textSecondary)
            .padding(.top, 1.75)
        }

        HStack(alignment: .top, spacing: 5.25) {
          // Gün etiketleri: yalnız Pzt, Çar, Cum, Paz görünür.
          VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { i, d in
              Text(d)
                .font(.system(size: 11))
                .foregroundStyle(tokens.inkFaint)
                .frame(height: cell)
                .opacity(i % 2 == 0 ? 1 : 0)
            }
          }
          .padding(.top, 18)

          ScrollViewReader { proxy in
            ScrollView(.horizontal) {
              VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                  ForEach(Array(columns.enumerated()), id: \.offset) { i, col in
                    if let month = col.monthStart {
                      Text(Self.monthName(month))
                        .font(.system(size: 10))
                        .foregroundStyle(tokens.inkFaint)
                        .fixedSize()
                        .offset(x: CGFloat(i) * (cell + gap))
                    }
                  }
                }
                .frame(width: CGFloat(columns.count) * (cell + gap), height: 18, alignment: .topLeading)

                HStack(spacing: gap) {
                  ForEach(Array(columns.enumerated()), id: \.offset) { i, col in
                    VStack(spacing: gap) {
                      ForEach(col.cells, id: \.date) { c in
                        RoundedRectangle(cornerRadius: 5).fill(color(c)).frame(width: cell, height: cell)
                          .overlay {
                            // İbadet Defteri'ne nafile namaz girilen gün: ortada altın nokta.
                            if c.nafile > 0 && !c.future { Circle().fill(nafileColor).frame(width: 6, height: 6) }
                          }
                          // Dokunma alanı hücre aralığını da kapsar.
                          .padding(gap / 2)
                          .contentShape(.rect)
                          .onTapGesture { if !c.future { onSelect?(c.date) } }
                          .padding(-gap / 2)
                      }
                    }
                    // Ay etiketleri de aynı sıra numaralarını kullanıyor: kaydırma hedefi ayrı kimlikle.
                    .id("week\(i)")
                  }
                }
              }
              // Son sütundaki ay etiketi ("Kas") kesilmesin.
              .padding(.trailing, 14)
            }
            .scrollIndicators(.hidden)
            // Ekran dışındaki kaydırma uygulanmıyor: kart görünür olunca, geçmişten bugünün ayına yumuşakça kayar.
            .onGeometryChange(for: Bool.self) { [limit = UIScreen.main.bounds.height - 40] geo in
              // Ekran yüksekliği kapanış dışında okunur: dönüşüm ana aktör dışında çalışır.
              let f = geo.frame(in: .global)
              return f.maxY > 0 && f.minY < limit
            } action: { visible = $0 }
            .task(id: visible ? history.to : "") {
              guard visible, !scrolled else { return }
              try? await Task.sleep(for: .milliseconds(250))
              scrolled = true
              withAnimation(.smooth(duration: 1.1)) { proxy.scrollTo("week\(columns.count - 1)", anchor: .trailing) }
            }
          }
        }
        .padding(.top, 14)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
          t("insights.heatmap.a11y", ["prayers": summary.prayers, "perfect": summary.perfectDays])
            + (summary.nafileRakaat > 0 ? ". " + t("insights.heatmap.nafileA11y", ["rakaat": summary.nafileRakaat]) : ""))

        HStack {
          HStack(spacing: 5.25) {
            RoundedRectangle(cornerRadius: 3).fill(ozelColor).frame(width: 8.75, height: 8.75)
            Text(t("insights.heatmap.ozelGun")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
            Circle().fill(nafileColor).frame(width: 5.25, height: 5.25).padding(.leading, 5.25)
            Text(t("insights.heatmap.nafile")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary)
          }
          Spacer()
          HStack(spacing: 3.5) {
            Text(t("insights.heatmap.less")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).padding(.trailing, 3.5)
            ForEach(0..<4, id: \.self) { level in
              RoundedRectangle(cornerRadius: 3).fill(levelColor(level)).frame(width: 8.75, height: 8.75)
            }
            Text(t("insights.heatmap.more")).font(.system(size: 12)).foregroundStyle(tokens.textSecondary).padding(.leading, 3.5)
          }
        }
        .padding(.top, 14)
      }
    }
  }

  private var nafileColor: Color { tokens.isDark ? Gold.s300 : Gold.s500 }

  /// "Son 12 ay · 889 vakit · 177 tam gün · 120 rekat nafile"
  private func summaryText(_ s: (prayers: Int, perfectDays: Int, nafileRakaat: Int)) -> String {
    let locale = Localizer.shared.locale
    let base = t("insights.heatmap.summary", ["prayers": s.prayers.formatted(.number.locale(locale)), "perfect": s.perfectDays])
    guard s.nafileRakaat > 0 else { return base }
    return base + " · " + t("insights.heatmap.nafileSummary", ["rakaat": s.nafileRakaat.formatted(.number.locale(locale))])
  }

  private var ozelColor: Color { tokens.isDark ? Gold.s700.opacity(0.3) : Gold.s100 }

  private func levelColor(_ level: Int) -> Color {
    switch level {
    case 1: tokens.pick(Accent.s700, Accent.s200, styled: tokens.accent)
    case 2: tokens.pick(Accent.s500, Accent.s400, styled: tokens.accent)
    case 3: tokens.pick(Accent.s300, Accent.s600, styled: tokens.accent)
    default: tokens.fill
    }
  }

  private func color(_ c: Heatmap.Cell) -> Color {
    if c.future { return .clear }
    if c.count == 0 && c.ozelGun { return ozelColor }
    return levelColor(Heatmap.level(c.count))
  }

  private static func monthName(_ month: Int) -> String {
    let d = PrayerZone.deviceCalendar.date(from: DateComponents(year: 2026, month: month + 1, day: 1)) ?? Date()
    return d.formatted(.dateTime.month(.abbreviated).locale(Localizer.shared.locale))
  }
}

/// Mevcut hatmin ilerlemesi: 30 cüz. RN: components/insights/HatimCard.tsx
struct HatimCard: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.openURL) private var openURL
  private static let juz = 30

  var body: some View {
    if let q = InsightsStore.shared.quran, q.pagesPerHatim > 0 {
      let perJuz = Double(q.pagesPerHatim) / Double(Self.juz)
      let pct = Int((Double(q.currentPages) / Double(q.pagesPerHatim) * 100).rounded())

      Card {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 1.75) {
            Text(t("insights.hatim.title", ["n": q.completedHatims + 1]))
              .font(.system(size: 17, weight: .semibold))
              .foregroundStyle(tokens.textPrimary)
            Text(t("insights.hatim.progress", ["pages": q.currentPages, "total": q.pagesPerHatim]))
              .font(.system(size: 13))
              .foregroundStyle(tokens.textSecondary)
              .tabularNumbers()
          }
          Spacer()
          Text(verbatim: (Double(pct) / 100).formatted(.percent.locale(Localizer.shared.locale)))
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(tokens.isDark ? Gold.s300 : Gold.s700)
            .tabularNumbers()
        }

        if q.currentPages > 0 { HatimForecast(remaining: q.pagesPerHatim - q.currentPages) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
          ForEach(0..<Self.juz, id: \.self) { i in
            let fill = min(1, max(0, (Double(q.currentPages) - Double(i) * perJuz) / perJuz))
            RoundedRectangle(cornerRadius: 7)
              .fill(tokens.fill)
              .frame(height: 24.5)
              .overlay(alignment: .bottom) {
                Rectangle().fill(tokens.isDark ? Gold.s500 : Gold.s300).frame(height: 24.5 * fill)
              }
              .overlay(alignment: .top) {
                Text("\(i + 1)")
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundStyle(fill >= 0.5 ? (tokens.isDark ? Forest.s950 : Gold.s700) : Forest.s400)
                  .padding(.top, 5.25)
              }
              .clipShape(.rect(cornerRadius: 7))
          }
        }
        .padding(.top, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("insights.hatim.a11y", ["pct": pct, "done": q.completedHatims]))

        HStack(spacing: 7) {
          Ionicon("book-outline", size: 15, color: tokens.inkMuted)
          Text(
            q.completedHatims > 0
              ? t("insights.hatim.completed", ["count": q.completedHatims, "pages": q.totalPages.formatted(.number.locale(Localizer.shared.locale))])
              : t("insights.hatim.hint")
          )
          .font(.system(size: 13))
          .foregroundStyle(tokens.textSecondary)
        }
        .padding(.top, 14)

        if RamadanMode.shared.isOn() {
          let showsPlan = AppControlStore.shared.isOn("hatim_plan")
          if showsPlan {
            AppButton(title: t(HatimPlanStore.shared.plan == nil ? "insights.hatim.planCreate" : "insights.hatim.planOpen"), variant: .outline) {
              Haptics.impact(.light)
              if let url = URL(string: "salah://hatim") { openURL(url) }
            }
            .padding(.top, 14)
          }
          if AppControlStore.shared.isOn("hatim_groups") {
            AppButton(title: t("ramadan.more.groups"), variant: .outline) {
              Haptics.impact(.light)
              if let url = URL(string: "salah://grup") { openURL(url) }
            }
            .padding(.top, showsPlan ? 8 : 14)
          }
        }
      }
    }
  }
}

/// Isı haritası ve hatim kartının kilitli hâli: kartın tamamı dokunulur.
/// Aylık verinin yerine geçen küçük satır (30 günlük hedef, aylık karşılaştırma).
struct PlusUnlockRow: View {
  @Environment(\.tokens) private var tokens

  var body: some View {
    Button {
      Haptics.impact(.light)
      PlusFlow.shared.require(.insights) { Task { await InsightsStore.shared.fetchAll() } }
    } label: {
      HStack(spacing: 8) {
        Ionicon("sparkles", size: 15, color: tokens.gold)
        Text(t("plusStore.unlock")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.accent)
        Spacer(minLength: 0)
        Ionicon(dirIcon("chevron-forward"), size: 16, color: tokens.textSecondary)
      }.frame(minHeight: 44).contentShape(.rect)
    }.buttonStyle(PressableStyle())
  }
}

struct PlusInsightsCard: View {
  @Environment(\.tokens) private var tokens

  var body: some View {
    Button {
      Haptics.impact(.light)
      PlusFlow.shared.require(.insights) { Task { await InsightsStore.shared.fetchAll() } }
    } label: {
      Card {
        HStack(spacing: 7) {
          Ionicon("sparkles", size: 17, color: tokens.gold)
          Text(t("plus.featureInsights")).font(.system(size: 17, weight: .semibold)).foregroundStyle(tokens.textPrimary)
        }
        Text(t("plus.featureInsightsBody")).font(.system(size: 13)).foregroundStyle(tokens.textSecondary)
          .multilineTextAlignment(.leading).padding(.top, 4)
        Text(t("plusStore.unlock")).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.onAccent)
          .frame(maxWidth: .infinity, minHeight: 44).background(tokens.accent, in: .capsule).padding(.top, 14)
      }
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.85))
  }
}

/// Yuvarlak uçlu ilerleme çubuğu.
struct ProgressBar: View {
  @Environment(\.tokens) private var tokens
  let fraction: Double
  var height: CGFloat = 8
  let fill: Color

  var body: some View {
    GeometryReader { geo in
      Capsule().fill(tokens.fill)
        .overlay(alignment: .leading) {
          Capsule().fill(fill).frame(width: geo.size.width * min(1, max(0, fraction)))
        }
    }
    .frame(height: height)
    .clipShape(.capsule)
  }
}



struct HatimForecast: View {
  @Environment(\.tokens) private var tokens
  let remaining: Int

  var body: some View {
    if let month = InsightsStore.shared.recap(.month), month.to == localDateString(),
       let days = WorshipGoal.daysLeft(remaining: remaining, monthly: month.quranPages),
       let base = Heatmap.parse(month.to),
       let end = Calendar.current.date(byAdding: .day, value: days, to: base) {
      let date = end.formatted(.dateTime.day().month(.abbreviated).year().locale(Localizer.shared.locale))
      Text(t("personalGoal.forecast", ["date": date]))
        .font(.system(size: 13)).foregroundStyle(tokens.textSecondary).padding(.top, 6)
    }
  }
}
