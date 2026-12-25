import SwiftUI

/// Bir günün beş vakti: kılındı işaretleme ve geri alma. Geçmiş Namazlar ekranı ve İbadet Defteri gün sayfası
/// birlikte kullanır; vakti girmemiş namaz kilitlidir.
struct DayPrayerList: View {
  @Environment(\.tokens) private var tokens
  let day: Date
  @Binding var done: Set<String>
  /// Bir vakit işaretlenince ya da geri alınınca.
  var onChange: () -> Void = {}
  @State private var loading = false
  @State private var updating: String?
  /// Yükleme sürerken işaretleme yapılırsa eski sunucu yanıtı yazılmaz.
  @State private var revision = 0
  @State private var now = Date()
  /// Bugünün önbellekteki vakitleri (vakti girmemiş namazı kilitlemek için).
  @State private var todayTimes: PrayerTimes?

  private static let prayers: [(id: String, label: String)] = [
    ("fajr", "Sabah"), ("dhuhr", "Öğle"), ("asr", "İkindi"), ("maghrib", "Akşam"), ("isha", "Yatsı"),
  ]

  var body: some View {
    list
      // Oturum açılışta sonradan yüklenebilir; o zaman da yeniden okunur.
      .task(id: "\(dateString)|\(AuthStore.shared.isAuthenticated)") { await load() }
      // Ekran açıkken vakit girerse kilit kendiliğinden kalkar.
      .task {
        while !Task.isCancelled {
          now = Date()
          let today = PrayerZone.calendar.startOfDay(for: now)
          todayTimes = PrayerTimesService.cachedDays(districtId: Locations.selectedDistrictId)
            .first { $0.localDay == today }?.times
          try? await Task.sleep(for: .seconds(30))
        }
      }
  }

  private var selected: Date { Calendar.current.startOfDay(for: day) }

  private var dateString: String { localDateString(selected) }

  /// Seçilen günün ("yyyy-MM-dd") yerin saat dilimindeki karşılığı: kilit kuralı orada gün karşılaştırır.
  private var placeDay: Date { NotificationPlan.parseDay(dateString, calendar: PrayerZone.calendar) ?? selected }

  private func isLocked(_ id: String) -> Bool {
    !done.contains(id) && PrayerSlotGate.notYet(id, day: placeDay, now: now, times: todayTimes)
  }

  private var list: some View {
    VStack(spacing: 0) {
      ForEach(Array(Self.prayers.enumerated()), id: \.element.id) { i, p in
        if i > 0 { Rectangle().fill(tokens.fill).frame(height: 1) }
        if loading {
          HStack(spacing: 10.5) {
            RoundedRectangle(cornerRadius: 14).fill(tokens.fill).frame(width: 35, height: 35)
            RoundedRectangle(cornerRadius: 4).fill(tokens.fill).frame(width: 110, height: 14)
            Spacer()
            Circle().fill(tokens.fill).frame(width: 28, height: 28)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 12.25)
        } else {
          row(p.id, p.label)
        }
      }
    }
    .appPanel(tokens)
    .accessibilityLabel(loading ? t("common.loading") : "")
  }

  private func row(_ id: String, _ label: String) -> some View {
    let isDone = done.contains(id)
    let locked = isLocked(id)
    return Button { Task { await toggle(id) } } label: {
      HStack(spacing: 10.5) {
        Ionicon(prayerIcon(id), size: 18, color: tokens.accent)
          .frame(width: 35, height: 35)
          .background(tokens.accentSoft, in: .circle)
        VStack(alignment: .leading, spacing: 1.75) {
          Text(prayerLabel(label))
            .font(.system(size: 12.25, weight: .semibold))
            .foregroundStyle(tokens.textPrimary)
          if isDone {
            Text(t("history.prayed"))
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(tokens.accent)
          } else if locked {
            Text(t("history.notYet"))
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(tokens.textSecondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if updating == id {
          AppSpinner(color: tokens.accent).frame(width: 28, height: 28)
        } else if locked {
          Ionicon("lock-closed-outline", size: 16, color: tokens.textSecondary)
            .frame(width: 28, height: 28)
        } else if isDone {
          Ionicon("checkmark", size: 18, color: .white)
            .frame(width: 28, height: 28)
            .background(tokens.accentMid, in: .circle)
        } else {
          Circle()
            .strokeBorder(tokens.pick(Forest.s600, Forest.s300, styled: tokens.line), lineWidth: 2)
            .frame(width: 28, height: 28)
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 12.25)
      .contentShape(.rect)
      .opacity(locked ? 0.5 : 1)
    }
    .buttonStyle(PressableStyle(pressedOpacity: 0.7))
    .disabled(updating == id || locked)
    .accessibilityAddTraits(isDone ? .isSelected : [])
  }

  private func load() async {
    guard AuthStore.shared.isAuthenticated else { done = Set(GuestJournal.shared.prayers(dateString).today_prayers); return }
    struct Response: Decodable {
      struct Log: Decodable { let prayer_time: String }
      let data: [Log]?
    }
    let date = dateString
    guard let owner = AuthStore.shared.user?.id else { return }
    let before = OfflineQueue.shared.pendingItems()
    let started = revision
    func show() {
      // İstek sırasında gönderilen kayıtlar yanıtta olmayabilir: öncekiler de uygulanır.
      let pending = before + OfflineQueue.shared.pendingItems().filter { !before.contains($0) }
      done = Set(DayMerge.prayers(DayCache.shared.day(date, owner: owner)?.prayers ?? [], day: date, pending: pending))
    }
    show()
    loading = DayCache.shared.day(date, owner: owner)?.prayers == nil
    defer { loading = false }
    do {
      let res = try await APIClient.shared.get("/prayer/by-date/\(date)", as: Response.self)
      guard date == dateString, started == revision, AuthStore.shared.user?.id == owner else { return }
      DayCache.shared.setPrayers((res.data ?? []).map(\.prayer_time), day: date, owner: owner)
      show()
    } catch {
      if !error.isNetworkError && !(error is CancellationError) { Toast.error(t("common.error"), t("history.loadFailed")) }
    }
  }

  private func toggle(_ id: String) async {
    guard updating == nil, !isLocked(id) else { return }
    Haptics.impact(.medium)
    updating = id
    defer { updating = nil }
    let wasDone = done.contains(id)
    if !AuthStore.shared.isAuthenticated {
      GuestJournal.shared.mark(id,day:dateString,done:!wasDone)
      done = Set(GuestJournal.shared.prayers(dateString).today_prayers)
      onChange()
      return
    }
    guard let owner = AuthStore.shared.user?.id else { return }
    let date = dateString
    let isToday = date == islamicDateString()
    var body: [String: JSONValue] = ["prayer_time": .string(id), "date": .string(date)]
    if !wasDone { body["is_kaza"] = .bool(false) }
    let request = JSONValue.object(body)
    let method = wasDone ? "DELETE" : "POST"
    func mark(_ value: Bool) {
      if date == dateString { if value { done.insert(id) } else { done.remove(id) } }
      if isToday { GamificationStore.shared.applyLocal(id, done: value) }
    }
    revision += 1
    mark(!wasDone)
    do {
      let outcome = try await OfflineQueue.shared.submit(method: method.lowercased(), url: "/prayer/track", body: request) {
        try await APIClient.shared.send(method, "/prayer/track", body: request)
      }
      guard AuthStore.shared.user?.id == owner else { return }
      if date == dateString { DayCache.shared.setPrayers(Array(done), day: date, owner: owner) }
      // Seri ve bugünün işaretleri sunucuda yeniden hesaplandı.
      if case .sent = outcome { Task { await GamificationStore.shared.fetchStats(force: true) } }
      onChange()
    } catch is CancellationError {
      return
    } catch {
      guard AuthStore.shared.user?.id == owner else { return }
      mark(wasDone)
      if isToday { Task { await GamificationStore.shared.fetchStats(force: true) } }
      Toast.error(t("common.error"), (error as? APIError)?.serverMessage ?? t("history.actionFailed"))
    }
  }
}
