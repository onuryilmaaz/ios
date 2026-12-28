import SwiftUI

/// RN: navigation/HomeNavigator.tsx `HomeHeader` (56 pt, koyu zümrüt zemin).
struct HomeHeader: View {
  @Environment(\.tokens) private var tokens
  var color: Color?
  var onQibla: () -> Void = {}
  var onOrg: (String) -> Void = { _ in }
  var onProfile: () -> Void = {}

  /// SALAH yazısının yarım genişliği (26,25 pt Bungee + aralık, yaklaşık) ve yazıyla banner arasındaki en az boşluk.
  private static let titleHalf: CGFloat = 64
  private static let gap: CGFloat = 6

  @State private var finding = false
  var body: some View {
    GeometryReader { proxy in
      content(width: proxy.size.width)
    }
    .padding(.horizontal, 16)
    .frame(height: 56)
    .readableColumn()
    .background(color ?? tokens.hero)
    .sheet(isPresented: $finding) { SalahFinder().presentationDragIndicator(.visible) }
  }

  /// Birleşik kapsülün sabit payı: iç boşluk 3 + 3, logo ile avatar arası 6, avatar 30.
  private static let capsuleExtra: CGFloat = 42

  /// Banner plakasının en çok genişliği: ortadaki SALAH yazısına ve birleşik kapsülün avatar payına çarpmayacak kadar, en çok 96.
  static func bannerMaxWidth(headerWidth: CGFloat, cap: CGFloat = 96) -> CGFloat {
    let free = headerWidth / 2 - titleHalf - gap - capsuleExtra
    return max(48, min(cap, free))
  }

  private func content(width: CGFloat) -> some View {
    ZStack {
      HStack {
        Button(action: onQibla) {
          Ionicon("compass-outline", size: 21, color: .white.opacity(0.9))
            .frame(width: 35, height: 35)
            .background(.white.opacity(0.1), in: .circle)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(t("common.qibla"))
        .tourAnchor("home.qibla")
        Button { finding = true } label: {
          Ionicon("search-outline", size: 21, color: .white.opacity(0.9))
            .frame(width: 35, height: 35).background(.white.opacity(0.1), in: .circle)
            .frame(width: 44, height: 44).contentShape(.rect)
        }.accessibilityLabel(t("toolsHub.search"))

        Spacer()

        if hasOrgLogo {
          // Dernek logosu ve profil tek kapsülde; iki ayrı dokunma alanı.
          HStack(spacing: 6) {
            orgLogo(headerWidth: width)
            profileButton(size: 30, framed: false)
          }
          .padding(3)
          .background(.white.opacity(0.1), in: .capsule)
          .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 1))
          .tourAnchor("home.orgLogo")
        } else {
          profileButton(size: 35, framed: true)
        }
      }

      // Logo değişmez: Bungee, amber-500, hafif altın parıltı.
      Text(verbatim: "SALAH")
        // text-3xl tracking-widest: NativeWind rem 14 → 26,25 pt, 0,1 em.
        .font(.custom("Bungee-Regular", fixedSize: 26.25))
        .tracking(2.625)
        .foregroundStyle(Amber.s500)
        .shadow(color: Color(red: 246 / 255, green: 195 / 255, blue: 88 / 255, opacity: 0.4), radius: 4)
        .environment(\.layoutDirection, .leftToRight)
    }
    .frame(height: 56)
  }

  private var hasOrgLogo: Bool {
    guard OrganizationStore.shared.logoVisible, let membership = OrganizationStore.shared.active else { return false }
    return OrgFormat.headerVisual(membership.org, look: OrgFormat.look(membership.org, dark: tokens.isDark)) != nil
  }

  private func profileButton(size: CGFloat, framed: Bool) -> some View {
    Button(action: onProfile) {
      ProfileAvatar()
        .frame(width: size, height: size)
        .background(framed ? .white.opacity(0.1) : .clear, in: .circle)
        .clipShape(.circle)
        .overlay { if framed { Circle().stroke(.white.opacity(0.25), lineWidth: 1) } }
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(t("common.profile"))
    .tourAnchor("home.profile")
  }

  /// Aktif dernek üyeliğinde banner (varsa) ya da küçük yuvarlak logo; üyelik yoksa, bekliyorsa ya da modül kapalıysa hiçbir şey çizilmez.
  @ViewBuilder
  private func orgLogo(headerWidth: CGFloat) -> some View {
    if OrganizationStore.shared.logoVisible, let membership = OrganizationStore.shared.active {
      Button {
        Haptics.impact(.light)
        onOrg(membership.id)
      } label: {
        let look = OrgFormat.look(membership.org, dark: tokens.isDark)
        let height = min(look.size.headerHeight, 30)
        let width = Self.bannerMaxWidth(headerWidth: headerWidth, cap: look.size.headerMaxWidth)
        switch OrgFormat.headerVisual(membership.org, look: look) {
        case .banner:
          OrgBanner(url: OrgBannerShared.bannerURL(membership.org), height: height, maxWidth: width, tone: OrgFormat.plate(.banner, look: look))
        case .wideLogo:
          OrgBanner(url: membership.org.logoUrl.flatMap { URL(string: $0) }, height: height, maxWidth: width, tone: OrgFormat.plate(.wideLogo, look: look))
        case .logo:
          OrgLogo(org: membership.org, size: height, onDark: true, tone: OrgFormat.plate(.logo, look: look))
        case nil:
          EmptyView()
        }
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(t("orgs.open", ["name": membership.org.name]))
    }
  }
}

private struct ProfileAvatar: View {
  var body: some View { UserAvatar(iconColor: .white.opacity(0.9)) }
}

enum Directory {
  static let routes: [(String, HomeRoute, String)] = [
    ("qibla.title", .qibla, "compass-outline"),
    ("dua.title", .dua, "heart-outline"),
    ("esma.title", .esma, "star-outline"),
    ("calendar.title", .calendar, "calendar-outline"),
    ("settings.alarms.label", .alarms, "alarm-outline"),
    ("settings.pages.prayer", .settingsPrayerNotifications, "notifications-outline"),
    ("settings.pages.reminders", .settingsReminders, "time-outline"),
    ("settings.location.section", .location, "location-outline"),
    ("settings.groups.appearance", .settingsAppearance, "color-palette-outline"),
    ("settings.title", .settings, "settings-outline"),
    ("topics.title", .topics, "book-outline"),
    ("stories.title", .stories, "library-outline"),
    ("hutbe.title", .hutbe, "reader-outline"),
    ("ezkar.title", .ezkar(nil), "moon-outline"),
    ("dhikr.title", .dhikr, "repeat-outline"),
    ("kaza.title", .kaza, "time-outline"),
    ("zakat.title", .zakat, "calculator-outline"),
    ("activities.fasting.label", .fasting, ActivityType.fasting.activitySymbol),
    ("profile.title", .profile, "person-outline"),
  ]
  static var storage: String { "salah.recent." + (AuthStore.shared.user?.id ?? "guest") }
  private static var preview: [String: [String]] = [:]
  static var recent: [String] {
    if DebugLaunch.isIsolated { return preview[storage] ?? [] }
    return LocalStore.decode([String].self, storage) ?? []
  }
  static func updated(_ keys: [String], with key: String) -> [String] {
    var result = [key]
    for item in keys where !result.contains(item) && result.count < 6 { result.append(item) }
    return result
  }
  static func record(_ route: HomeRoute) {
    if case .ezkar = route { record("ezkar.title"); return }
    if let key = routes.first(where: { $0.1 == route })?.0 { record(key) }
  }
  static func record(_ key: String) {
    let next = updated(recent, with: key)
    if DebugLaunch.isIsolated { preview[storage] = next }
    else { LocalStore.encode(next, for: storage) }
  }
  static func clear() {
    if DebugLaunch.isIsolated { preview[storage] = nil }
    else { LocalStore.remove(storage) }
  }
  static let tabs: [(String, RootView.Tab, String)] = [
    ("quran", .quran, "book-outline"), ("learn", .learn, "school-outline"),
    ("tracker", .tracker, "stats-chart-outline"), ("assistant", .assistant, "sparkles-outline")
  ]
}

struct SalahFinder: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var search = ""
  @State private var recent = Directory.recent
  @State private var chapters = QuranService.surahsCached()
  @State private var report = false
  @State private var library = false
  private struct Entry: Identifiable {
    let id, icon, label: String
    let open: () -> Void
  }

  private func entries(_ q: String) -> [Entry] {
    var result: [Entry] = []
    if AppControlStore.shared.isOn("quran") {
      let rows = q.isEmpty ? chapters.filter { recent.contains("surah." + String($0.id)) } : QuranSearch.surahs(chapters, query: search)
      for chapter in rows {
        result.append(Entry(id: "surah." + String(chapter.id), icon: "book-outline", label: surahName(chapter, withSuffix: true)) {
          dismiss()
          NotificationCenter.default.post(name: Notification.Name("salah.find.tab"), object: RootView.Tab.quran)
          QuranNavigation.shared.path = [.surah(chapter.id, nil)]
        })
      }
    }
    for tab in Directory.tabs where AppControlStore.shared.isOn(tab.0) && matches("tabs." + tab.0, q) {
      let key = "tabs." + tab.0
      result.append(Entry(id: key, icon: tab.2, label: t(key)) {
        dismiss()
        NotificationCenter.default.post(name: Notification.Name("salah.find.tab"), object: tab.1)
      })
    }
    if AuthStore.shared.user?.roles?.contains("admin") == true && AppControlStore.shared.isOn("learn") &&
        (matches("toolsHub.library", q) || ShelfItem.all.contains { !$0.guide && $0.matches(q) }) {
      result.append(Entry(id: "toolsHub.library", icon: "library-outline", label: t("toolsHub.library")) {
        Directory.record("toolsHub.library")
        recent = Directory.recent
        library = true
      })
    }
    for (key, route, icon) in Directory.routes where matches(key, q) {
      guard route != .profile || AuthStore.shared.isAuthenticated,
            route.module.map({ AppControlStore.shared.isOn($0) }) ?? true,
            route != .alarms || AlarmStore.shared.supported else { continue }
      result.append(Entry(id: key, icon: icon, label: t(key)) {
        dismiss()
        HomeNavigation.shared.path.append(route)
      })
    }
    return result
  }

  var body: some View {
    let q = QuranSearch.normalize(search)
    let results = entries(q)
    let visible: [Entry] = q.isEmpty ? recent.compactMap { key in results.first { $0.id == key } } : []
    VStack(spacing: 12) {
      HStack {
        Text(t("toolsHub.search")).font(.headline).foregroundStyle(tokens.textPrimary)
        Spacer()
        CircleIconButton(icon: "close", accessibilityLabel: t("common.close")) { dismiss() }
      }
      AppSearchField(text: $search, placeholder: t("toolsHub.search"), clearLabel: t("quran.clearSearch"))
      ScrollView {
        LazyVStack(spacing: 8) {
          if !visible.isEmpty {
            HStack {
              Text(t("toolsHub.recent")).font(.subheadline).foregroundStyle(tokens.textSecondary)
              Spacer()
              CircleIconButton(icon: "trash-outline", accessibilityLabel: t("common.delete")) {
                Directory.clear()
                recent = []
              }
            }
            ForEach(visible) { entry in
              LibraryAction(icon: entry.icon, label: entry.label, action: entry.open)
            }
            Text(t("homeSections.discover.label")).font(.subheadline).foregroundStyle(tokens.textSecondary)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 6)
          }
          ForEach(results) { entry in
            if !q.isEmpty || !recent.contains(entry.id) {
              LibraryAction(icon: entry.icon, label: entry.label, action: entry.open)
            }
          }
          if matches("toolsHub.report", q) { LibraryAction(icon: "flag-outline", label: t("toolsHub.report")) { report = true } }
        }
      }.id(q).scrollDismissesKeyboard(.interactively)
    }.padding(16).learnBackground()
      .onChange(of: Directory.storage) { _, _ in recent = Directory.recent }
      .sheet(isPresented: $report) { ProblemReport(screen: t("tabs.home")) }
      .sheet(isPresented: $library) { ResourceShelf(initial: matches("toolsHub.library", q) ? "" : search) }
  }

  private func matches(_ key: String, _ q: String) -> Bool { q.isEmpty || QuranSearch.normalize(t(key)).contains(q) }
}

private struct ShelfItem: Equatable {
  let group, title, body, source, url: String
  var guide: Bool { ["Hazırlık", "Dualar", "Diğer namazlar"].contains(group) }
  /// Kayıtlar Türkçe tutulur (grup karşılaştırmaları ham veriyle); ekran ve arama seçili dili kullanır.
  func matches(_ q: String) -> Bool {
    q.isEmpty || QuranSearch.normalize([group, title, body, source].map(AcademyText.text).joined(separator: " ")).contains(q)
  }
  static let all = [
    ShelfItem(group: "Hadisler", title: "Niyet", body: "Ameller niyetlere göredir.", source: "Sahih · Müslim 1907 · HadeethEnc", url: "https://hadeethenc.com/tr/browse/hadith/4560"),
    ShelfItem(group: "Hadisler", title: "İyilik", body: "Güzel bir söz söylemek sadakadır.", source: "Sahih · Buhârî ve Müslim · HadeethEnc", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Hadisler", title: "Yardımlaşma", body: "Birinin yükünü taşıtına yerleştirmesine yardım etmek de sadaka sayılır.", source: "Anlam özeti · Sahih · Buhârî ve Müslim · HadeethEnc", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Hadisler", title: "Çevre", body: "Yoldan insanlara zarar verebilecek bir şeyi kaldırmak sadakadır.", source: "Anlam özeti · Sahih · Buhârî ve Müslim · HadeethEnc", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Okumalar", title: "Müminin Miracı Namaz", body: "Abdestten başlayarak namaza hazırlanmayı ve namazın anlamını oku.", source: "Diyanet · Kitap · PDF", url: "https://yayin.diyanet.gov.tr/File/Download?id=3102&path=3102_1.pdf"),
    ShelfItem(group: "Okumalar", title: "Namaz", body: "Namazın tarihçesi, şartları ve kılınışı hakkında ayrıntılı bir madde.", source: "TDV İslâm Ansiklopedisi", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Okumalar", title: "Hz. Muhammed", body: "Mekke ve Medine yıllarını olayların tarihî bağlamıyla incele.", source: "TDV İslâm Ansiklopedisi", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Günlük sünnetler", title: "Güzel söz", body: "Bugün birine içten bir teşekkür et.", source: "HadeethEnc · Uygulama önerisi", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Günlük sünnetler", title: "Niyetini hatırla", body: "Bir işe başlarken onu hangi niyetle yaptığını düşün.", source: "HadeethEnc · Uygulama önerisi", url: "https://hadeethenc.com/tr/browse/hadith/4560"),
    ShelfItem(group: "Günlük sünnetler", title: "Yardım et", body: "Eşyalarını taşımakta zorlanan birine yardım teklif et.", source: "HadeethEnc · Uygulama önerisi", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Günlük sünnetler", title: "Yolu gözet", body: "Güvenliyse yol üzerinde insanları engelleyen bir nesneyi kaldır.", source: "HadeethEnc · Uygulama önerisi", url: "https://hadeethenc.com/tr/browse/hadith/66527"),
    ShelfItem(group: "Siyer", title: "610 · İlk vahiy", body: "Hira’da Hz. Muhammed’e ilk vahiy geldi. Mekke’de peygamberlik dönemi başladı.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Siyer", title: "620 · Yesriblilerle görüşme", body: "Hac mevsiminde Yesrib’den gelen bir grupla yapılan görüşme Medine dönemine zemin hazırladı.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Siyer", title: "622 · Hicret", body: "Hz. Peygamber Mekke’den Medine’ye hicret etti.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Siyer", title: "628 · Hudeybiye", body: "Müslümanlarla Mekkeli müşrikler arasında Hudeybiye Antlaşması yapıldı.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Siyer", title: "630 · Mekke’nin fethi", body: "Hz. Peygamber ve beraberindeki Müslümanlar Mekke’ye girdi.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Siyer", title: "632 · Vedâ haccı", body: "Hz. Peygamber Vedâ haccını yaptı ve aynı yıl Medine’de vefat etti.", source: "TDV · Muhammed", url: "https://islamansiklopedisi.org.tr/muhammed"),
    ShelfItem(group: "Sözlük", title: "Kıyam", body: "Namazın ayakta durulan bölümü.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Sözlük", title: "Kıraat", body: "Namazda Kur’an okumak.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Sözlük", title: "Rükû", body: "Namazda öne eğilerek yapılan hareket.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Sözlük", title: "Kavme", body: "Rükûdan sonra doğrularak ayakta durmak.", source: "TDV · Ta‘dîl-i Erkân", url: "https://islamansiklopedisi.org.tr/tadil-i-erkan"),
    ShelfItem(group: "Sözlük", title: "Celse", body: "İki secde arasındaki kısa oturuş.", source: "TDV · Ta‘dîl-i Erkân", url: "https://islamansiklopedisi.org.tr/tadil-i-erkan"),
    ShelfItem(group: "Sözlük", title: "Ka‘de", body: "Namazda teşehhüt için oturma.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Sözlük", title: "Rekât", body: "Kıyam, rükû ve secdeler gibi bölümlerden oluşan namaz birimi.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Hazırlık", title: "Namaza başlamadan", body: "Vaktin girdiğini kontrol et. Gerekiyorsa gusül veya abdest al. Bedeninin, giysinin ve namaz kılacağın yerin temizliğini kontrol et. Örtünme şartına dikkat et, kıbleye dön ve kılacağın namaza niyet et.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Hazırlık", title: "Sesli ve gizli okuma", body: "Öğle ve ikindi namazında Fâtiha ve sûre gizli okunur. Sabah namazında, akşam ve yatsının ilk iki rekâtında tek başına kılan erkek sesli okuyabilir. Kadın, yabancı erkeklerin duyacağı yerde sesini yükseltmez. Gizli okurken de dilini oynat ve kelimeleri tam söyle. Ayrıntılar mezhebe göre değişir.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Hazırlık", title: "Cemaatle namaz", body: "Safta yerini al ve imama uymaya niyet et. İmamın başlama tekbirinden sonra tekbir al. Rükû ve secdeye imamdan önce gitme. Kıraat ayrıntıları mezhebe göre değişir.", source: "TDV · Namaz", url: "https://islamansiklopedisi.org.tr/namaz"),
    ShelfItem(group: "Hazırlık", title: "Sık yapılan hatalar", body: "Rükûdan kalkınca hemen secdeye gitme. Önce tam doğrul. İki secde arasında oturmadan ikinci secdeye geçme. Her harekette bedeninin sakinleşmesine zaman tanı.", source: "TDV · Ta‘dîl-i Erkân", url: "https://islamansiklopedisi.org.tr/tadil-i-erkan"),
    ShelfItem(group: "Dualar", title: "Ayakta", body: "Hanefî örneğinde başlangıç tekbirinden sonra Sübhâneke okunur. Kıraate geçerken ilk rekâtta eûzü ve besmele çekilir.", source: "Diyanet · Namaz", url: "https://yayin.diyanet.gov.tr/File/Download?id=3102&path=3102_1.pdf"),
    ShelfItem(group: "Dualar", title: "Rükû ve secde", body: "Rükûda Sübhâne rabbiye’l-azîm, secdede Sübhâne rabbiye’l-a‘lâ tesbihlerini çalış.", source: "Diyanet · Namaz", url: "https://yayin.diyanet.gov.tr/File/Download?id=3102&path=3102_1.pdf"),
    ShelfItem(group: "Dualar", title: "Oturuş", body: "Hanefî örneğinde oturuşta Tahiyyât, son oturuşta ardından Salli, Bârik ve Rabbenâ duaları okunur.", source: "Diyanet · Namaz", url: "https://yayin.diyanet.gov.tr/File/Download?id=3102&path=3102_1.pdf"),
    ShelfItem(group: "Diğer namazlar", title: "Cuma", body: "Hutbeyi sessizce dinle. Farz için imama uymaya niyet et. İmamla birlikte iki rekât kıl ve selâmla bitir.", source: "TDV · Cuma", url: "https://islamansiklopedisi.org.tr/cuma"),
    ShelfItem(group: "Diğer namazlar", title: "Bayram", body: "İki rekât cemaatle kılınır. İlave tekbirlerde imamı takip et. Tekbirlerin yeri ve sayısı mezhebe göre değişir. Hutbe namazdan sonradır.", source: "TDV · Bayram", url: "https://islamansiklopedisi.org.tr/bayram"),
    ShelfItem(group: "Diğer namazlar", title: "Cenaze", body: "Ayakta kılınır. Rükû ve secde yoktur. Hanefî örneğinde ilk tekbirden sonra Sübhâneke, ikinciden sonra salavat, üçüncüden sonra cenaze duası okunur. Dördüncü tekbirden sonra selâm verilir.", source: "TDV · Cenaze", url: "https://islamansiklopedisi.org.tr/cenaze"),
    ShelfItem(group: "Diğer namazlar", title: "Teravih", body: "Ramazan gecelerinde yatsıdan sonra kılınır. İkişer rekât kılıp her iki rekâtta bir selâm verebilirsin. Cemaatle kılıyorsan imamı takip et.", source: "TDV · Teravih", url: "https://islamansiklopedisi.org.tr/teravih"),
    ShelfItem(group: "Diğer namazlar", title: "Teheccüd", body: "Gece uykudan kalktığında imsak girmeden iki rekât nafile namaza niyet et. İki rekâtı tamamlayıp selâm ver. Dilersen ikişer rekât devam et.", source: "TDV · Teheccüd", url: "https://islamansiklopedisi.org.tr/teheccud"),
    ShelfItem(group: "Diğer namazlar", title: "Kuşluk", body: "Güneş doğduktan sonraki kerahat vakti çıkınca ve öğle öncesindeki kerahat vakti başlamadan kılınır. İki rekât nafileye niyet edip sonunda selâm verebilirsin.", source: "TDV · Kuşluk namazı", url: "https://islamansiklopedisi.org.tr/kusluk-namazi"),
    ShelfItem(group: "Diğer namazlar", title: "İstihare", body: "Meşru bir tercih için düşünüp danıştıktan sonra iki rekât nafile namaz kıl. Ardından istihare duasıyla Allah’tan hayırlı olanı iste. Duanın anlamını kaynakta okuyabilirsin.", source: "TDV · İstihare", url: "https://islamansiklopedisi.org.tr/istihare")
  ]
}

struct ResourceShelf: View {
  @Environment(\.tokens) private var colors
  @Environment(\.dismiss) private var dismiss
  let guide: Bool
  @State private var search: String
  /// Boş: tümü.
  @State private var group = ""
  init(guide: Bool = false, initial: String = "") {
    self.guide = guide
    _search = State(initialValue: initial)
  }
  var body: some View {
    let all = ShelfItem.all.filter { $0.guide == guide }
    let daily = all.filter { $0.group == "Günlük sünnetler" }
    let pick = daily.isEmpty ? nil : daily[(Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1) % daily.count]
    let q = QuranSearch.normalize(search)
    let results = all.filter { (group.isEmpty || $0.group == group) && $0.matches(q) }
      .sorted { $0 == pick && $1 != pick }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(t(guide ? "academy.guide" : "academy.library")).font(.title2.bold())
        Spacer()
        CircleIconButton(icon: "close", accessibilityLabel: t("common.close")) { dismiss() }
      }
      Text(t("academy.preview")).font(.footnote).foregroundStyle(colors.textSecondary)
      TextField(t("academy.shelfSearch"), text: $search).padding().background(colors.surface, in: Capsule())
      ScrollView(.horizontal, showsIndicators: false) {
        HStack {
          ForEach(([""] + all.map(\.group)).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { name in
            Button(name.isEmpty ? t("academy.all") : AcademyText.text(name)) { group = name }.padding(.horizontal, 14).frame(minHeight: 46)
              .foregroundStyle(group == name ? colors.accent : colors.textSecondary)
              .background(group == name ? colors.accent.opacity(0.13) : colors.surface, in: Capsule())
          }
        }
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          if results.isEmpty { Text(t("academy.noResults")) }
          ForEach(results, id: \.title) { entry in
            VStack(alignment: .leading, spacing: 8) {
              Text(entry == pick ? t("academy.todaySunnah") : AcademyText.text(entry.group)).font(.footnote).foregroundStyle(colors.accent)
              Text(AcademyText.text(entry.title)).font(.headline)
              Text(AcademyText.text(entry.body)).lineSpacing(4)
              if let url = URL(string: AcademyText.localizedURL(entry.url, language: Localizer.shared.language)) {
                Link(AcademyText.text(entry.source) + " ↗", destination: url).font(.subheadline).foregroundStyle(colors.accent).frame(minHeight: 44)
              }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(colors.surface, in: RoundedRectangle(cornerRadius: 18))
          }
        }
      }.id(group + q).scrollDismissesKeyboard(.interactively)
    }.padding(16).foregroundStyle(colors.textPrimary).learnBackground()
  }
}
