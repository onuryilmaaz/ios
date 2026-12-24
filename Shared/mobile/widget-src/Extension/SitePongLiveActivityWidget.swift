import SwiftUI
import WidgetKit

@main
struct SitePongLiveActivityWidgetBundle: WidgetBundle {
  var body: some Widget {
    // Home screen widgets
    PrayerTimesWidget()
    StudioWidget()
    PrayerTrackerWidget()
    AmelWidget()
    InspirationWidget()
    DailyReadingWidget()

    // Kilit ekranı widget'ları (iOS 16+)
    SalahNextPrayerLockWidget()
    SalahTrackerLockWidget()

    // Ramazan
    RamadanFastWidget()
    RamadanTimetableWidget()
    RamadanLockWidget()

    // Gün çemberi
    DayRingWidget()

    // Zikirmatik (dokunarak sayar, iOS 17+)
    DhikrWidget()

    // Hedeflerim: kaza, ezber tekrarı, teheccüd
    GoalsWidget()

    // Standby (iOS 17+)
    StandbyPrayerWidget()

    // Live Activity
    SitePongLiveActivityWidgetLiveActivity()

    // Yerel Canlı Etkinlikler: vakit girdi (Kıldım / Ertele), zikirmatik, hatim
    SalahMomentLiveActivity()

    // Kontrol Merkezi ve Eylem düğmesi (iOS 18+): Kıldım, Zikirmatik
    if #available(iOS 18.0, *) {
      MarkPrayerControl()
      DhikrControl()
    }

    // Alarm ertele geri sayımı (AlarmKit, iOS 26+)
    if #available(iOS 26.0, *) {
      SalahAlarmLiveActivity()
    }
  }
}
