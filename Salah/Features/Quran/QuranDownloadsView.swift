import SwiftUI

/// Sure ekranındaki ses indirme düğmesi: indir, ilerleme (dokununca durur), indirildi (dokununca silme onayı).
struct QuranDownloadButton: View {
  @Environment(\.tokens) private var tokens
  let surah: Int
  let surahName: String
  let reciter: String

  var body: some View {
    let downloads = QuranDownloads.shared
    let status = downloads.status(surah: surah, reciter: reciter)
    Button {
      switch status {
      case .none:
        Haptics.impact(.medium)
        downloads.download(surah: surah, reciter: reciter)
      case .downloading:
        Haptics.impact(.light)
        downloads.cancel(surah: surah, reciter: reciter)
      case .done:
        Haptics.impact(.light)
        AppAlert.confirm(
          t("quranOffline.deleteTitle"),
          t("quranOffline.deleteMessage", ["surah": surahName, "reciter": QuranReciters.name(reciter)]),
          confirmText: t("quranOffline.delete"), destructive: true
        ) { downloads.delete(surah: surah, reciter: reciter) }
      }
    } label: {
      HStack(spacing: 5.25) {
        switch status {
        case .none:
          Ionicon("cloud-download-outline", size: 14, color: tokens.inkMuted)
          Text(t("quranOffline.download")).foregroundStyle(tokens.textSecondary)
        case .downloading(let p):
          ProgressRing(value: p).frame(width: 13, height: 13)
          Text(t("quranOffline.downloading", ["percent": Int(p * 100)])).foregroundStyle(tokens.accent).tabularNumbers()
        case .done:
          Ionicon("checkmark-circle", size: 14, color: tokens.accent)
          Text(t("quranOffline.downloaded")).foregroundStyle(tokens.accent)
        }
      }
      .font(.system(size: 12, weight: .bold))
      .padding(.horizontal, 8.75).padding(.vertical, 3.5)
      .background(status == .none ? tokens.fill : tokens.accentSoft, in: .capsule)
      .overlay(Capsule().stroke(status == .none ? tokens.line : tokens.accent, lineWidth: 1))
    }
    .buttonStyle(PressableStyle())
    .confirmationPulse(status == .done)
    .accessibilityLabel(status == .none ? t("quranOffline.downloadA11y") : status == .done ? t("quranOffline.deleteTitle") : t("quranOffline.cancel"))
  }
}

private struct ProgressRing: View {
  @Environment(\.tokens) private var tokens
  let value: Double
  var body: some View {
    ZStack {
      Circle().stroke(tokens.line, lineWidth: 2)
      Circle().trim(from: 0, to: max(0.02, value)).stroke(tokens.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
    }
  }
}

/// Kur'an sekmesindeki "İndirilenler": metinlerin tamamını indirme, inen sesler ve silme.
struct QuranDownloadsView: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  @Environment(\.dismiss) private var dismiss
  @State private var surahs: [Surah] = []
  @State private var training = false
  @State private var picker = false
  @State private var revision = 0
  @State private var sizes: [String: OfflineSize] = [:]
  private let packs = DiyanetPackStore.shared
  private let model = ReciteModelStore.shared
  private var quran: Bool { AppControlStore.shared.isOn("quran") }
  private var learn: Bool { AppControlStore.shared.isOn("learn") }
  private var language: String { Localizer.shared.language.rawValue }

  private var scanID: String {
    let ready = learn ? DiyanetPackID.allCases.filter { packs.isReady($0) }.map { $0.rawValue } : []
    return [language, String(revision), String(quran), String(learn), String(learn && model.isReady),
            String(QuranDownloads.shared.textProgress == nil)].joined(separator: "/") + ready.joined()
  }

  private var learningBytes: Int64 {
    DiyanetPackID.allCases.reduce(sizes["model"]?.bytes ?? 0) { $0 + (sizes[$1.rawValue]?.bytes ?? 0) }
  }

  private func category(_ key: String, _ bytes: Int64) -> String {
    t(key) + " · " + bytes.formatted(.byteCount(style: .file).locale(Localizer.shared.locale))
  }

  private func refreshSizes() async {
    var result: [String: OfflineSize] = [:]
    if quran {
      for author in QuranService.authors {
        let keys = OfflineSize.keys(language, author.id)
        var usage = OfflineSize()
        for (index, key) in keys.enumerated() {
          if Task.isCancelled { return }
          usage.include(LocalStore.string(key))
          if index.isMultiple(of: 12) { await Task.yield() }
        }
        result[author.id] = usage
      }
    }
    if learn {
      for id in DiyanetPackID.allCases where packs.isReady(id) {
        result[id.rawValue] = OfflineSize(count: 1, bytes: await packs.installedBytes(id))
      }
      if model.isReady {
        let bytes = (try? model.storedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        result["model"] = OfflineSize(count: 1, bytes: Int64(bytes))
      }
    }
    if !Task.isCancelled { sizes = result }
  }

  var body: some View {
    let downloads = QuranDownloads.shared
    VStack(spacing: 0) {
      HStack {
        Text(t("quranOffline.title")).font(.system(size: 17, weight: .semibold)).foregroundStyle(look.ink)
        Spacer()
        Button { Haptics.impact(.light); dismiss() } label: {
          Ionicon("close", size: 20, color: look.muted).frame(width: 35, height: 35).background(look.quranCard, in: .circle)
            .overlay(Circle().stroke(look.quranLine, lineWidth: 1))
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("common.close"))
      }.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          summary(downloads)
          if quran && learn {
            HStack {
              let bytes = sizes.values.reduce(Int64(0)) { $0 + $1.bytes } - learningBytes + downloads.audioBytes + downloads.mushafBytes
              Chip(title: category("tabs.quran", bytes), selected: !training) { training = false }
              Chip(title: category("tabs.learn", learningBytes), selected: training) { training = true }
            }
          }
          if learn && (training || !quran) { learnCard }
          else if quran {
            textCard(downloads)
            mushafCard(downloads)
            audioCard(downloads)
          }
        }.padding(16).padding(.bottom, 24)
      }.scrollIndicators(.hidden)
    }
    .learnBackground()
    .task(id: scanID) { await refreshSizes() }
    .task(id: quran) {
      guard quran else { return }
      downloads.refreshSize()
      downloads.refreshMushaf()
      surahs = await QuranService.surahs()
    }
    .sheet(isPresented: $picker) {
      let reciter = QuranAudioPlayer.shared.reciter
      let allowed = Set((1...114).filter { downloads.status(surah: $0, reciter: reciter) == .none })
      SurahPickerSheet(title: t("downloadsHub.add"), learn: true, allowed: allowed) { id in
        downloads.download(surah: id, reciter: reciter)
      }
    }
  }

  private func textCard(_ downloads: QuranDownloads) -> some View {
    VStack(alignment: .leading, spacing: 10.5) {
      Text(t("quranOffline.textTitle")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
      Text(t("quranOffline.textHint")).font(.system(size: 13)).foregroundStyle(look.muted)
      ForEach(QuranService.authors) { author in
        let extra = language == "tr" && author.id != "diyanet" ? author.id : nil
        let size = sizes[author.id] ?? OfflineSize()
        let lang = language
        OfflinePackageRow(title: author.name, subtitle: t("quranOffline.textCount", ["count": size.count]),
                          bytes: size.bytes, ready: size.count == 114, hasData: size.count > 0,
                          progress: downloads.downloadingEdition == extra ? downloads.textProgress : nil,
                          blocked: downloads.textProgress != nil,
                          start: { downloads.downloadAllText(extra: extra) }, cancel: { downloads.cancelText() },
                          remove: {
                            guard downloads.textProgress == nil else { return }
                            for key in OfflineSize.keys(lang, author.id) { LocalStore.remove(key) }
                            revision += 1
                          })
      }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.quranCard, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
  }

  private func mushafCard(_ downloads: QuranDownloads) -> some View {
    let script = QuranReadingStore.shared.mushafScript
    return VStack(alignment: .leading, spacing: 10.5) {
      HStack {
        Text(t("quranOffline.mushafTitle")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
        Spacer()
        if downloads.mushafBytes > 0 {
          Text(t("quranOffline.size", ["size": downloads.mushafBytes.formatted(.byteCount(style: .file).locale(Localizer.shared.locale))]))
            .font(.system(size: 13)).foregroundStyle(look.muted).tabularNumbers()
        }
      }
      Text(t(script == .text ? "quranOffline.mushafHintText" : "quranOffline.mushafHintScript", ["script": t(script.labelKey)]))
        .font(.system(size: 13)).foregroundStyle(look.muted).fixedSize(horizontal: false, vertical: true)
      if let p = downloads.mushafProgress {
        ProgressBarLine(value: p)
        HStack {
          Text(t("quranOffline.downloading", ["percent": Int(p * 100)])).font(.system(size: 13, weight: .medium)).foregroundStyle(look.accent).tabularNumbers()
          Spacer()
          Button { Haptics.impact(.light); downloads.cancelMushaf() } label: {
            Text(t("quranOffline.cancel")).font(.system(size: 13, weight: .semibold)).foregroundStyle(look.muted)
          }.buttonStyle(PressableStyle())
        }
      } else {
        Text(t("quranOffline.mushafCount", ["count": downloads.mushafReady])).font(.system(size: 13, weight: .medium)).foregroundStyle(look.muted).tabularNumbers()
        HStack(spacing: 10.5) {
          if downloads.mushafReady < 604 {
            AppButton(title: t("quranOffline.mushafDownload"), variant: .secondary) {
              Haptics.impact(.medium)
              downloads.downloadMushaf()
            }
          }
          if downloads.mushafBytes > 0 {
            AppButton(title: t("quranOffline.delete"), variant: .danger) {
              Haptics.impact(.light)
              AppAlert.confirm(t("quranOffline.mushafTitle"), t("quranOffline.mushafDeleteMessage"), confirmText: t("quranOffline.delete"), destructive: true) {
                downloads.deleteMushaf()
              }
            }
          }
        }
      }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.quranCard, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
  }

  private func audioCard(_ downloads: QuranDownloads) -> some View {
    VStack(alignment: .leading, spacing: 10.5) {
      HStack {
        Text(t("quranOffline.audioTitle")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
        Spacer()
        if downloads.audioBytes > 0 {
          Text(t("quranOffline.size", ["size": downloads.audioBytes.formatted(.byteCount(style: .file).locale(Localizer.shared.locale))]))
            .font(.system(size: 13)).foregroundStyle(look.muted).tabularNumbers()
        }
      }
      Text(t("quranOffline.audioHint")).font(.system(size: 13)).foregroundStyle(look.muted)
      let reciter = QuranAudioPlayer.shared.reciter
      AppButton(title: t("downloadsHub.add") + " · " + QuranReciters.name(reciter), variant: .secondary) { picker = true }
      ForEach(downloads.progress.keys.sorted(), id: \.self) { key in
        let parts = key.components(separatedBy: "/")
        if parts.count == 2, let id = Int(parts[1]) {
          let name = surahs.first { $0.id == id }.map { surahName($0) } ?? String(id)
          OfflinePackageRow(title: name, subtitle: QuranReciters.name(parts[0]), bytes: 0,
                            progress: downloads.progress[key], cancel: { downloads.cancel(surah: id, reciter: parts[0]) })
        }
      }
      let items = downloads.items
      if items.isEmpty && downloads.progress.isEmpty {
        Text(t("quranOffline.audioEmpty")).font(.system(size: 13, weight: .medium)).foregroundStyle(look.muted).padding(.vertical, 7)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(items.enumerated()), id: \.offset) { i, item in
            if i > 0 { Rectangle().fill(look.quranLine).frame(height: 1) }
            let name = surahs.first { $0.id == item.surah }.map { surahName($0) } ?? "\(item.surah)"
            HStack(spacing: 10.5) {
              Text("\(item.surah)").font(.system(size: 13)).monospacedDigit().foregroundStyle(look.muted).frame(width: 28, alignment: .leading)
              VStack(alignment: .leading, spacing: 1.75) {
                Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(look.ink)
                Text(QuranReciters.name(item.reciter)).font(.system(size: 12)).foregroundStyle(look.muted)
              }.frame(maxWidth: .infinity, alignment: .leading)
              Button {
                Haptics.impact(.light)
                AppAlert.confirm(
                  t("quranOffline.deleteTitle"),
                  t("quranOffline.deleteMessage", ["surah": name, "reciter": QuranReciters.name(item.reciter)]),
                  confirmText: t("quranOffline.delete"), destructive: true
                ) { downloads.delete(surah: item.surah, reciter: item.reciter) }
              } label: {
                Ionicon("trash-outline", size: 18, color: tokens.danger).frame(width: 35, height: 35)
              }.buttonStyle(PressableStyle()).accessibilityLabel(t("quranOffline.deleteTitle"))
            }.padding(.vertical, 8.75)
          }
        }
      }
      if (!items.isEmpty || downloads.audioBytes > 0) && downloads.progress.isEmpty {
        AppButton(title: t("quranOffline.deleteAll"), variant: .danger) {
          Haptics.impact(.light)
          AppAlert.confirm(t("quranOffline.deleteAll"), t("quranOffline.deleteAllMessage"), confirmText: t("quranOffline.delete"), destructive: true) {
            downloads.deleteAll()
          }
        }.padding(.top, 7)
      }
    }
    .padding(17.5).frame(maxWidth: .infinity, alignment: .leading)
    .background(look.quranCard, in: .rect(cornerRadius: 21))
    .overlay(RoundedRectangle(cornerRadius: 21).stroke(look.quranLine, lineWidth: 1))
  }
}

private struct ProgressBarLine: View {
  @Environment(\.tokens) private var tokens
  private var look: LearnLook { tokens.learn }
  let value: Double
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(look.fill)
        Capsule().fill(look.accent).frame(width: g.size.width * min(1, max(0, value)))
      }
    }.frame(height: 5.25)
  }
}

struct OfflineSize {
  var count = 0
  var bytes: Int64 = 0

  mutating func include(_ text: String?) {
    guard let text, !text.isEmpty, text != "[]" else { return }
    count += 1
    bytes += Int64(text.utf8.count)
  }

  static func keys(_ language: String, _ author: String) -> [String] {
    (1...114).map { id in
      if language == "tr" && author != "diyanet" { return QuranService.extraKey(id, author) }
      return QuranEndpoints.surahCacheKey(id, lang: language)
    }
  }
}

private extension QuranDownloadsView {
  func summary(_ downloads: QuranDownloads) -> some View {
    let total = sizes.values.reduce(Int64(0)) { $0 + $1.bytes } + (quran ? downloads.audioBytes + downloads.mushafBytes : 0)
    return HStack(spacing: 14) {
      Ionicon("cloud-offline-outline", size: 26, color: look.accent)
      VStack(alignment: .leading, spacing: 2) {
        Text(t("downloadsHub.stored")).font(.system(size: 13)).foregroundStyle(look.muted)
        Text(total.formatted(.byteCount(style: .file).locale(Localizer.shared.locale)))
          .font(.system(size: 25, weight: .bold)).foregroundStyle(look.ink)
      }
      Spacer()
    }.padding(17.5).appPanel(tokens)
  }

  var learnCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(t("tabs.learn")).font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
      Text(t("downloadsHub.offline")).font(.system(size: 13)).foregroundStyle(look.muted)
      ForEach(DiyanetPackID.allCases, id: \.self) { id in
        if let info = packs.packs[id] { packRow(id, info: info) }
      }
      modelRow
    }.padding(17.5).appPanel(tokens)
  }

  func packRow(_ id: DiyanetPackID, info: DiyanetPackInfo) -> some View {
    let state = packs.state(id)
    let key = switch id {
    case .okuma: "learn.sec.elifba.title"
    case .tecvid: "learn.sec.tajweed.title"
    case .prayer: "downloadsHub.prayer"
    }
    var row = OfflinePackageRow(title: t(key), subtitle: t("downloadsHub.missing"), bytes: info.size,
                                start: { packs.download(pack: id) }, cancel: { packs.cancel(pack: id) },
                                remove: { packs.delete(pack: id) })
    switch state {
    case .ready: row.installed(sizes[id.rawValue]?.bytes ?? 0)
    case .downloading(let p): row.progress = p
    case .verifying, .extracting: row.preparing()
    case .failed: row.failed = true
    case .missing: break
    }
    return row
  }

  var modelRow: some View {
    var row = OfflinePackageRow(title: t("learn.sec.recite.title"), subtitle: t("downloadsHub.missing"), bytes: ReciteModel.current.sizeBytes,
                                start: { model.download() }, cancel: { model.cancel() }, remove: { model.delete() })
    switch model.state {
    case .ready: row.installed(sizes["model"]?.bytes ?? 0)
    case .downloading(let p): row.progress = p
    case .verifying: row.preparing()
    case .failed: row.failed = true
    case .missing: break
    }
    return row
  }
}

private struct OfflinePackageRow: View {
  @Environment(\.tokens) private var tokens
  var title: String
  var subtitle: String
  var bytes: Int64
  var ready = false
  var hasData = false
  var progress: Double?
  var blocked = false
  var failed = false
  var start: () -> Void = {}
  var cancel: () -> Void = {}
  var remove: () -> Void = {}

  mutating func installed(_ size: Int64) {
    bytes = size
    ready = true
    hasData = true
    subtitle = t("downloadsHub.ready")
  }

  mutating func preparing() {
    blocked = true
    subtitle = t("downloadsHub.preparing")
  }

  var body: some View {
    let size = bytes > 0 ? " · " + bytes.formatted(.byteCount(style: .file).locale(Localizer.shared.locale)) : ""
    VStack(spacing: 6) {
      Rectangle().fill(tokens.line).frame(height: 1)
      HStack(spacing: 6) {
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(tokens.textPrimary)
          Text((failed ? t("quranOffline.failedTitle") : subtitle) + size)
            .font(.system(size: 12)).foregroundStyle(failed ? tokens.danger : ready ? tokens.accent : tokens.textSecondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
        if let progress {
          Text(t("quranOffline.downloading", ["percent": Int(progress * 100)])).font(.system(size: 13)).foregroundStyle(tokens.accent)
          CircleIconButton(icon: "close", accessibilityLabel: t("quranOffline.cancel"), action: cancel)
        } else if !blocked {
          if !ready {
            CircleIconButton(icon: failed ? "refresh-outline" : "cloud-download-outline", color: tokens.accent,
                             accessibilityLabel: t(failed ? "common.retry" : "quranOffline.download") + " · " + title) { if !DebugLaunch.isIsolated { start() } }
          }
          if hasData {
            CircleIconButton(icon: "trash-outline", color: tokens.danger, accessibilityLabel: t("common.delete") + " · " + title) {
              AppAlert.confirm(title, t("downloadsHub.remove"), confirmText: t("common.delete"), destructive: true) { if !DebugLaunch.isIsolated { remove() } }
            }
          }
        }
      }.padding(.vertical, 5)
      if let progress { ProgressBarLine(value: progress) }
    }
  }
}
