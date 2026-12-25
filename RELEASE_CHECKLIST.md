# SwiftUI geçişi: kalan kabul kontrolleri

Kod incelemesi: 18 Ekim 2026. Bu liste uygulanan kod ile cihazda/serviste doğrulanması gerekenleri ayırır. Salah Plus için Node-Ts/docs/SALAH_PLUS_STORE.md adımlarını tamamlayın. TestFlight üzerinden satın alma ve geri yüklemeyi doğrulamadan satışları açmayın.

Bu dosya ayrı iOS deposuna taşınmıştır. `mobile/` ve `Node-Ts/` adları önceki çalışma alanındaki ayrı React Native ve backend depolarını anlatır. `build/` altındaki test/arşiv çıktıları yereldir ve Git'e eklenmez.

## Hazır olan kod

- Admin: panel, aramalı ve sayfalı kullanıcı listesi, kullanıcı ayrıntısı, aktif/pasif hesap, premium verme/kaldırma, rol atama/kaldırma, oturum kapatma ve rol CRUD. Profilde admin bağlantısı var. Yetkisiz kullanıcıya içerik gösterilmez; sunucu da bütün `/admin` uçlarında admin rolü ister. Admin metinleri proje kuralı gereği RN'deki gibi Türkçe.
- Apple: son onaydan sonra taze yetki kodu alınır. Sunucu kodu token'a çevirir; imza, issuer, audience ve saklı Apple kullanıcı kimliğini doğruladıktan sonra `/auth/revoke` çağırır. Ağ çağrıları süre sınırlıdır. Apple'a ulaşılamaması hesap silme talebini engellemez; eski istemcilerin gövdesiz DELETE isteği çalışır. Apple belgesi: [TN3194](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple).
- Veri taşıma: RN AsyncStorage kısa/MD5 dosya değerleri ve eski Expo dizinleri okunur; kaynak dosyalar korunur. Tamamlanamayan taşıma yeniden denenir; kısmi taşımada kullanıcı değişiklikleri korunur. Eski AsyncStorage/App Group token'ları doğrulanarak Keychain'e geçirilir; daha taze widget token'ı ve çıkış damgası korunur.
- Kuyruk: RN JSON'u/tarih/clientRef korunur. Gönderim sürerken ekleme, silme ve düzenleme kaybolmaz. Oturum hazır olmadan gönderilmez. 401/403/408/429, 5xx ve ağ hatasında kayıtlar tutulur; kalıcı diğer 4xx atlanır. Başarıdan sonra güncel depodan yalnız gönderilen kayıt çıkarılır.

## Otomatik yayın kontrolü (21 Ekim 2026)

- [x] 208 XCTest geçti (`build/TestResults/Release-check-2026.10.21.xcresult`); Release `generic/platform=iOS` imzasız derleme başarılı.
- [x] Release paketi: `com.onur6541.salah` 1.1.0 (1), iki uzantı aynı sürüm/build; görünen ad "Salah"; API `https://api.onur-yilmaz.com/salah`; en düşük iOS 17.0; ikilide `SalahDebug` izi yok; önizleme JSON'ları pakette değil; 45 MB.
- [x] İzin metinleri artık üç dilde (`Salah/Resources/{tr,en,ar}.lproj/InfoPlist.strings`; konum ve AlarmKit). Önceden yalnız Türkçeydi. Uygulama adı bu dosyalarda yok (Debug "Salah Dev" kalsın).
- [x] Gizlilik bildirimi: gerekçe isteyen tek API UserDefaults (beyanlı); izleme yok. Fotoğraf seçici izin istemez.
- [x] Sunucu: `/health` 200, `/auth/apple` ve `/auth/google` boş gövdeye 400, `/assistant/reports` 401 (uçlar canlı).
- [ ] iOS'ta AI cevabını raporlama arayüzü yok (Android'de Sor ve Dua'da var, uç canlı).
- [ ] `aps-environment: development`: App Store dağıtımı için dışa aktarırken Xcode üretim değerini koyar; arşivin imzalı entitlements'ında `production` olduğunu doğrula.
- [ ] `ios/Shared/mobile` kopyası `mobile/`'dan geride (admin.*, assistant.report.*, widget.* anahtarları; `settings.adhan.foregroundHint` iOS'a özgü metinde). iOS'un kullandığı 585 anahtarın hepsi kopyada var; körlemesine eşitleme yapma.

## Yapılandırma

- [ ] TestFlight arşivinden önce App Store Connect'teki en son sürüm/build değerini kontrol et. `project.yml` şu an `MARKETING_VERSION: 1.1.0`, `CURRENT_PROJECT_VERSION: 1`; RN `mobile/app.json` build 6 ve EAS `autoIncrement: true` kullanıyordu. Yeni `1.1.0` build kimliği benzersiz olmalı; build değerini seçip `xcodegen generate` çalıştır, sonra Xcode'da Release/`com.onur6541.salah` ile dağıtım imzalı arşiv al. Bu listedeki `Salah-email-ready-2026.10.19.xcarchive` yalnız imzasız derleme doğrulamasıdır.
- [x] Yeni iOS API adresi: `https://api.onur-yilmaz.com/salah`. Kullanıcı VPS'te `/root/Projects/salah-api` klasörünü `salah-api` PM2 süreciyle 3001 portunda açtı. Cloudflare proxy ve mevcut wildcard Origin sertifikasıyla Nginx `/salah/` önekini kaldırarak iletir. Kullanıcının dış `/salah/health` çıktısı `status: ok`; PM2 süreç listesi kaydedildi ve `pm2-root.service` etkin. Güncel yapılandırmada hem Release hem Debug bu adrese gider; izole test/önizleme argümanları API'yi kapatır. Tam uygulama kabulü ve sunucu yeniden başlatma testi henüz yapılmadı.
- [x] `project.yml` içinde Debug ve Release için ayrı `GOOGLE_IOS_CLIENT_ID` değerleri tanımlı.
- [ ] Google girişinin gerçek cihaz kabulü ve backend `GOOGLE_CLIENT_IDS` eşleşmesi. Client ID gizli anahtar değildir; `.p8` dosyası/özel anahtar sohbete veya repoya konmamalı.
- [ ] Apple Developer Sign in with Apple anahtarı: backend ortamında `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`; izinli istemciler `APPLE_BUNDLE_IDS` (varsayılan mağaza ve Dev bundle ID'leri). Özel anahtar uygulama paketine girmez. Bu incelemede mevcut gizli değerler okunmadı/değiştirilmedi.
- [ ] Minimum iOS 17 kararı; RN'nin desteklediği iOS 15–16 kullanıcıları son RN sürümünde kalacak.
- [ ] Ayrı staging veritabanı. Yerel backend'in canlı DB kullanması staging kabulü değildir. Bu incelemede backend deploy edilmedi; testler DB'ye bağlanmadı.

## RN üstüne güncelleme: üç cihaz/hesap

Salah Dev ayrı bundle ID'dir; mağaza uygulamasının veri devrini doğrulamaz. Aynı bundle ID, takım, Keychain grubu ve App Group ile imzalanmış TestFlight sürümü RN'nin üstüne kurulmalı. Uygulamayı arada silmeyin.

| Senaryo | Cihaz/hesap 1 | Cihaz/hesap 2 | Cihaz/hesap 3 |
|---|---|---|---|
| RN'de giriş; tema/dil/ilçe, Kur'an son okuma ve alarm/bildirim tercihlerini kaydet | [ ] | [ ] | [ ] |
| Çevrimdışı namaz ve ibadet kayıtları ekle; bir kaydı iptal et | [ ] | [ ] | [ ] |
| SwiftUI sürümünü üstüne kur; internet yokken oturum ve veriyi kontrol et | [ ] | [ ] | [ ] |
| İnterneti aç; bekleyenler doğru tarih ve sırayla bir kez gönderilsin | [ ] | [ ] | [ ] |
| Yeniden başlat; onboarding tekrarlanmasın, seri ve kayıtlar doğru kalsın | [ ] | [ ] | [ ] |
| Mevcut widget'lar kalsın; Kıldım, Live Activity ve alarmlar çalışsın | [ ] | [ ] | [ ] |

SQLite envanteri: RN `Documents/SQLite/hadiths_v2.db` paketlenmiş hadis kataloğunun kopyasıdır; kişisel kayıt tablosu yoktur. Native aynı paket verisini okur; eski katalog silinmez. Kullanıcı yedek JSON'ları Documents'ta olduğu gibi kalır. Clerk SDK oturumunun kendisi native'e taşınmaz; uygulamanın ortak backend token'ı ve `auth_user` korunur.

## Gerçek servis ve cihaz kabulü

- [ ] Apple test hesabıyla giriş → silme → Apple yetkisinin kalkması → yeniden kayıt. Apple penceresini iptal etmek silme isteği göndermemeli. Eski Clerk/çoklu sağlayıcı bağlantılı Apple hesaplarının native Apple girişiyle eşleşmesi ayrıca doğrulanmalı; mevcut backend tek `auth_provider/provider_id` tutar.
- [ ] Admin test hesabında sayfalama/arama, rol CRUD, rol atama/kaldırma, premium ve oturum yönetimi. Yıkıcı işlemler için ayrı test hesabı/veritabanı kullanın; canlıdaki gerçek kullanıcıları kabul testi amacıyla değiştirmeyin.
- [ ] Bildirim izinleri, ön/arka plan/kapalı uygulamada ses; AlarmKit (iOS 26+) sessiz mod, Kıldım/Ertele; kilit ekranı/Dynamic Island push ve widget Kıldım.
- [ ] Kıble sensörü/kalibrasyon, Kur'an ve hutbe ses kesintileri/arka plan, Mushaf yatay yön/zoom, paylaşım/PDF.
- [ ] Auth token yenileme: geçici 503 oturumu kapatmasın; kesin 400/401 kapanmayı tetiklesin. Asistan/dua önerisi ve Özel Gün seri/muafiyet etkileri uçtan uca doğrulansın.
- [ ] RN referanslarıyla 3 dil × 2 tema; küçük ve büyük iPhone; erişilebilir yazı boyutları. Üretilmiş native görüntüler tek başına piksel eşleşmesi kabulü değildir.
- [ ] TestFlight iç/dış beta, Sentry hata/çökme karşılaştırması ve kademeli yayın. Backend dağıtımını ayrı backend deposunda koordine et.

## Yeniden doğrulama

Swift: `xcodegen generate`, sonra Salah şemasında Test. Test şeması `SALAH_TEST_ISOLATED=1` ile API ve kuyruk gönderimini kapatır. Taşıma testleri geçici dosyalar/ayrı UserDefaults ve sahte Keychain kullanır.

### Splash kontrolü

Xcode'da `Salah.xcodeproj` → `Salah` → iPhone simülatörü → Run. Normal açılış zümrüt zemin üzerinde altın hilal/yıldız ve amber Bungee SALAH animasyonuyla başlar; tanıtımı bitirmiş kullanıcı ana sayfaya, yeni kullanıcı onboarding'e geçer. Açılış ağ yanıtını beklemez. Arka plandan dönüşte yeniden oynatılmaz; uygulama tamamen kapatılıp açılınca oynatılır.

Scheme → Run → Arguments içinde aşağıdakilerle canlı API'ye bağlanmadan kontrol edilebilir (Release'te etkisiz):

```text
-SalahDebugOffline YES -SalahDebugSplash YES
-rn.@salah_onboarding_done true
-rn.@salah_language tr -rn.@salah_theme_mode dark
```

`true` yerine `false`: yeni kullanıcı geçişi. Dil `tr|en|ar`, tema `light|dark`. Sabit logo karesi için `-SalahDebugSplashFrame brand`; ilk zemin karesi için `start`. Animasyonu denemeden önce bu argümanı kaldırın. Hareket azaltma önizlemesi: `-SalahDebugReduceMotion YES`. Gerçek cihazda Ayarlar → Erişilebilirlik → Hareket → Hareketi Azalt ile de kontrol edin. Normal açılışa dönmeden önce önizleme argümanlarını kaldırın.

- [ ] Fiziksel cihazda ilk kurulum/güncelleme, soğuk açılış, arka plandan dönüş, VoiceOver ve Hareketi Azalt kabulü.

### Giriş paneli ve e-posta formları

Misafirken Kur'an, İbadet, Sor veya namaz takip düğmesine dokununca tam ekran karşılama paneli açılır. Çarpı paneli kapatır; e-posta seçimi yenilenen giriş ekranına, Kayıt Ol bağlantısı kayıt ekranına götürür. Geri düğmesi önceki ekrana döner. Debug'da canlı API olmadan doğrudan önizleme: `-SalahDebugOffline YES -SalahDebugAuth welcome|login|register -rn.@salah_onboarding_done true`; dil `-rn.@salah_language tr|en|ar`, tema `-rn.@salah_theme_mode light|dark`. Bu argümanlar Release'te etkisizdir.

- [x] İzole simülatör kabulü: misafir sekmeleri/namaz takibi, tam ekran panelin kapatılması, e-posta giriş/kayıt yönlendirmesi ve boş alan hataları. UI testleri ve TR/EN/AR × iki tema görüntüleri: `build/TestResults/Auth-guest-final-2026.10.19.xcresult`, `build/TestResults/Email-forms-2026.10.19.xcresult`, `build/EmailFormScreenshots/`, `build/AuthPanelScreenshots-2026.10.19/`. Son kaynaklardan imzasız Release arşivi: `build/Archives/Salah-email-ready-2026.10.19.xcarchive`.
- [ ] Gerçek cihazda Apple/Google/e-posta oturumu, şifre sıfırlama, kayıt/doğrulama, klavye ve VoiceOver ile uçtan uca kabul. Bu testler canlı hesap işlemi yapmadı.

Backend'in tamamını çalıştırmadan yalnız DB'siz testler (ayrı backend deposunda):

```sh
bun test src/services/__tests__/apple-revoke.test.ts src/services/__tests__/account-deletion.test.ts
bun run typecheck
```

Admin görsel önizlemesi (API kapalı, tüm yazmalar reddedilir): `-SalahDebugOffline YES -SalahDebugAdmin YES -SalahDebugRoute admin|adminUsers|adminDetail|adminRoles -rn.@salah_onboarding_done true`. Dil/tema için mevcut `-rn.@salah_language` ve `-rn.@salah_theme_mode` argümanları kullanılır. Bu araçlar Release'te etkisizdir.

## Widget teması (2026-11-05)
- Ayarlar > Uygulama > Widget teması (Telefon teması / Aydınlık / Karanlık), anahtar App Group `salah_widget_theme`. Namaz Vakitleri ve Gün Çemberi artık temaya uyar; koyu zemin `#113c2f` (Android ile aynı). Kilit ekranı, StandBy ve Live Activity değişmedi.
- Cihazda kontrol edilecek: gerçek ana ekranda üç seçenek, telefon modu değişince geçiş, Renklendirilmiş ve Saydam görünüm.
- Widget boşlukları: ana ekran widget'larında `contentMarginsDisabled`; kenar boşluğu yalnız görünümlerin kendi padding'i (14-18 pt, küçük Gün Çemberi 8 pt). Cihazda kontrol: ayet/hadis taşması, köşelere yakınlık, StandBy'daki küçük widget.
- Kilit ekranı (2026-11-06; Dinamik Ada denendi, kullanıcı eskisini tercih etti, geri alındı): Live Activity kilit ekranı kartı ve dikdörtgen kilit widget'ında canlı `ProgressView(timerInterval:)`, yuvarlak vakit widget'ında saat, Takip'te vakit ikonları, ayette satır içi ikon. Açılış animasyonu ~2,2 sn. Cihazda kontrol: dikdörtgen kilit widget'ı kesiliyor mu, çubuk rengi. ImageRenderer canlı çubuğu ve kilit ekranı ölçeğini doğru göstermiyor.
- Ramazan modu ve hatim planı (2026-11-06, 1. aşama; ayrıntı `android/HANDOFF.md`): kartlar, imsakiye, oruç işareti, hatim planı ve hatırlatma. Cihazda kontrol: hatırlatma bildirimi ve kayıt formuna geçiş, gerçek Ramazan tarihi Ocak 2027'de Diyanet verisiyle. Widget ve Dinamik Ada sıradaki aşama.
- **Ramazan görünürlüğü (2026-11-07):** Ayarlar'daki anahtar kaldırıldı. Panel "Ramazan özellikleri" kapalıysa herkese kapalı; açıkken herkes takvime göre (Ramazan'dan 30 gün önce başlar), yönetici hesabı Ramazan dışında örnek tarihlerle görür. **Yayın öncesi kontrol:** Ramazan widget'ları cihazda (iOS/Android), widget oruç düğmesi, `/ramadan/sync` canlıya alındıktan sonra bekleyen işaretlerin gitmesi. Ayrıca: Ramazan widget'ları cihazda (iOS/Android), widget oruç düğmesi, `/ramadan/sync` canlıya alındıktan sonra bekleyen işaretlerin gitmesi. Fitre yeni yıl tutarı Diyanet açıklayınca `RAMADAN_FITRE_AMOUNT` ve `RAMADAN_FITRE_PERIOD` ile güncellenecek. Dinamik Ada iftar sayacı ve son on gece bildirimi gerçek cihazda denenecek.
- Ramazan 4. aşama (2026-11-07; ayrıntı `android/HANDOFF.md`): hatim planı eşitleme, saatlik altın fiyatı, iftar duası, grup şikâyeti. Yayından önce backend'de migration `010` canlı olmalı. App Store incelemesi için şikâyetlere yanıt süresi kullanıcıda.

## Uygulama rengi ve simgeler (2026-11-08)
- Ayarlar > Uygulama rengi: dört rengi sırayla seç; ana sayfa, sekme çubuğu, kartlar ve widget'lar (Live Activity zemini dahil) aynı tona geçmeli. Debug: `-SalahDebugColor navy|purple|burgundy`.
- Uygulama ikonu: Lacivert, Mor, Bordo simgelerini seç; ana ekranda simge değişmeli.
- Ramazan önizlemesinde (yönetici hesabı) renk saate göre değişmeli; `-SalahDebugTint night|dawn|dusk` ile dene.


## 2026-11-12 eklemeleri (cihazda kontrol)
- Geçmiş namazlar: bugünün girmemiş vakti kilitli, vakit girince kilit kalkar.
- Siri: "Salah sıradaki vakit", vakit içindeyken "Salah kıldım" (TR/EN/AR); Kısayollar uygulamasında iki eylem.
- Çevrimdışı Kur'an: sure sesi indir, uçak modunda çal, sil; İndirilenler panelinde metinlerin tamamı.
- Backend 017/018 migration'ları ve yeni uçlar mobil yayından sonra deploy edilecek.

## Vakit kilidi (2026-11-14)
- Dağıtım onayı 2026-11-19'da geldi; 1.2.2'den beri `xcodegen generate` vakit kilidini her zaman ekler (eski `SALAH_PRAYER_LOCK` bayrağı kalktı).

## Mushaf hattı ve kelime meali (2026-11-14)
- Mushaf ayarlarında Yazı: Bilgisayar / Mushaf hattı / Tecvidli; kelimeye dokununca anlam kartı. Cihazda kontrol: sayfa çevirirken hat yüklenme hızı, gece temasında tecvidli, kelime sesi, İndirilenler'den mushafın tamamı.
- Sure ekranında "Kelime meali". Ayrıntı `android/HANDOFF.md`.
- Namaz vakitleri yıllık indirilir; 2027 veri seti sunucuya eklenmeli.

## Yol haritası 2 ve Almanca (2026-11-14)
- Yıl özeti, mushaf dinleme ve sayfa kaydı, değerlendirme isteği, kılınmamış vakit hatırlatması, Hedeflerim widget'ı, cihazda vakit hesabı, Almanca. Ayrıntı `android/HANDOFF.md`.
- Sunucuda migration 020 ve `yearSummary`/`languageDe` özellikleri yayına alınmadan bu özelliklerin sunucu tarafı gizli kalır.
- Almanca dua/Esma anlamları kontrol ettirilmeli; App Store'a Almanca açıklama ve görseller eklenmeli.
- Ezan sesi (2026-11-14): vakit ezanı 6 saniye (`notif_ezan.caf`, Android ile aynı kesit). Uygulama açıkken de sistem sesi olarak çalar: zil/uyarı ses düzeyi ve sessiz anahtarı her durumda aynı. Yönetici testi tam ezan dosyasını medya sesiyle dener.
- Yeni özellik turları (2026-11-15): ana sayfa (zikirmatik, kaza, birlikte seri, düzen), Kur'an (ezber, indirme), Mushaf (kelime anlamı, dinleme, görünüm), İbadet (yıl özeti) ana turlara eklendi. Ana turu önceki sürümde görmüş kullanıcıya aynı adımlar ayrı "yenilikler" turu olarak gösterilir: `homeNew`, `quranNew`, `mushafNew`, `trackerNew` (ana tur bunları `covers` ile görülmüş sayar). Ekran turları: `dhikr`, `kaza`, `hifz` (ilk girişte). Görünmeyen adım (gizli kart, sunucuda olmayan yıl özeti) atlanır; adımı kalmayan tur görülmüş sayılmaz, sonra yeniden denenir. Metinler `tour.<bölüm>.<adım>`.
- Yıl özeti (2026-11-15): yalnız Ocak ayında ve biten yıl için açılır (`revealedYear`; 1-31 Ocak 2027'de 2026 özeti). Diğer aylarda giriş kartı, rota ve tur adımı görünmez; yıl seçici kaldırıldı. Debug izole önizlemede her zaman geçen yıl.
- Yıl özeti hikâye akışı (2026-11-15): tam ekran sayfalar (giriş, namaz + oran halkası, seri, vakitlere göre çubuklar, en iyi ay, Kur'an, diğer ibadetler, kapanış/paylaş). Sayfa başına 6 sn kendiliğinden geçer; sağa dokun ileri, sola geri, basılı tut duraklat, kaydır; son sayfada "Baştan izle". Değeri olmayan sayfa atlanır. Metinler `yearSummary.story.*`. Sekme çubuğu gizli.
- Yıl özeti otomatik açılış (2026-11-15): 1 Ocak yerel saatle 10.00'dan Ocak sonuna kadar (`revealedYear`, `REVEAL_HOUR`), girişli kullanıcı uygulamayı öne getirince biten yılın hikâyesi bir kez kendiliğinden açılır (hesap ve yıl başına `@salah_year_story_shown_v1_<kullanıcı>_<yıl>`). Özet boşsa gösterilmez. Tur, giriş ya da uyarı açıksa kapanması beklenir (en fazla ~20 sn). İbadet kartı da 10.00'da belirir. Debug: iOS `-SalahDebugYearStory YES`, Android `--ez salah.debug.yearStory true`.
- Yayın 1.2.0 (2026-11-15): imzalı `bundleRelease -Psalah.versionCode=8` → `build-artifacts/play-upload/salah-1.2.0-vc8.aab` (versionName 1.2.0, upload SHA-256 0C:FA:EB…). Sonraki yükleme versionCode 9+. iOS `project.yml` 1.2.0 (1); App Store'da 1.1.2 yayındaydı. Sürüm notları `play-store/surum-notlari-1.2.0.txt`.
- Gün sayfası (2026-11-16): İbadet Defteri ısı haritasında güne dokununca `DayDetailView` (beş vakit `DayPrayerList`, kayıtlar, geriye dönük ekleme). Kayıt listesi `GET /tracker/by-date/:date` ister (backend deploy bekliyor; eski sunucuda liste boş). Debug: `-SalahDebugDay YYYY-MM-DD`.
- Vakit vakit ezan (2026-11-16): her vakit kendi ezanından 6 sn kesit (`notif_ezan_<vakit>.caf`, `AdhanSound.name`); bildirim ve uygulama açıkken aynı dosya. Genel `notif_ezan.caf` vakit dışı (alarm önizlemesi).
- Ezan güvenilirliği (2026-11-16): ezanı açık vakit her durumda vakit girince ezanlı bildirim alır (`NotificationPlan.prayerOffsets`); bildirimler kapalıyken ezan açılırsa bildirimler açılır; güneş ezan listesinden kaldırıldı.
- Plan imzası (2026-11-16): bildirim planı girdileri (ayarlar, ilçe, dil, saat dilimi, alarmlı vakitler, gün) değişince öne gelişte throttle beklenmeden yeniden kurulur (`NOTIF_PLAN_SIGNATURE_V1`).
- Yönetici "Bildirim planı" ekranı (2026-11-16): Admin Paneli > Bildirim planı (`AdminNotificationsView`): sistemde kurulu bildirimler (UNUserNotificationCenter), izin, son planlama, imza, vakit/ezan/alarm durumu; Yeniden planla ve Test bildirimi. Debug: `-SalahDebugRoute adminNotifications`.
- 64 bildirim sınırı (2026-11-16): sunucu her gece (İstanbul 03.00 sonrası) iOS cihazlarına sessiz `plan_refresh` gönderir (`startPlanRefreshWorker`, `apns-push-type: background`); uygulama `UIBackgroundModes: remote-notification` ile uyanıp `BackgroundRefresh.run()` çalıştırır. Plan toplamı `NotificationPlan.maxPending` (60) ile sınırlı; aşılırsa vakit/kılınmadı/geri dönüş korunur. 2. aşama planı `missed` ile hesaplanır (önceden 62-64'e çıkabiliyordu). Sessiz bildirim yalnız duyuruları açık (cihaz kaydı olan) cihazlara gider; kaydırılarak kapatılmış uygulamaya iOS teslim etmez. Mevcut "Bildirimlerin aksamasın" hatırlatması (3 gün) son çare olarak duruyor.
- Plan yerinde güncellenir (2026-11-17): bildirim planı artık önce tümüyle silinip yeniden kurulmuyor; aynı kimlikliler yerinde güncellenir, yalnız yeni planda olmayanlar silinir, en yakın tarihliler önce kurulur. Gece `plan_refresh`/BGAppRefresh yarıda kalınca (süre dolması, askıya alınma) telefonda bildirim kalmıyordu ve son planlama damgası eski görünüyordu. `BackgroundRefresh.run` önce planı kurar (ayet indirme sonra) ve ek arka plan süresi ister.
- Yayın 1.2.1 (2026-11-17): `project.yml` MARKETING_VERSION 1.2.1, build 1. Sürüm notları (App Store TR/EN/AR) `play-store/surum-notlari-1.2.1.txt`.
- Yayın 1.2.2 (2026-11-19): `project.yml` MARKETING_VERSION 1.2.2, build 1. Vakit kilidi artık her derlemede (`PrayerLock.yml` koşulsuz include; Family Controls Distribution ana uygulama ve iki uzantıda açık). Arşivden önce `xcodegen generate`; imzalamada üç App ID'nin profilleri yenilenir. Sürüm notları ve App Review notu `play-store/surum-notlari-1.2.2.txt`. Android aynı gün `salah-1.2.2-vc11.aab`, sonraki yükleme versionCode 12+.
- 1.2.2 build 2 (2026-11-20): TestFlight çökmesi düzeltildi. `TrackerStore.init` dünden kalan kaydı `set()` ile temizliyordu; `set()` → `GoalsWidgetSync.publish()` → `TrackerStore.shared` kurulurken kendini bekleyip SIGTRAP (`_dispatch_once_wait`). Gün değişince (ya da çıkış yapılmışken, logsDate nil) ilk açılışta oluyordu. Init artık yalnız diske yazar; widget'lar öne gelişte yenilenir.
- Vakit kilidi kipleri (2026-11-21): "Vakit girince" (15/30/45/60, Vakit çıkana kadar, Özel 1-300 dk) ve "Vakit çıkmadan önce" (vaktin çıkmasına X dk kala, vakit çıkınca açılır). Aralık vaktin dışına taşmaz (`PrayerLockShared.window`); yatsının çıkışı ertesi imsak. 15 dk'dan kısa aralık 15 dk'ya uzatılır, asıl bitiş `warningTime` + `intervalWillEndWarning` ile. Ayar değişince süren kilit kalkar ve plan yeniden kurulur. Debug: `-SalahDebugRoute prayerLock`. Gerçek cihazda kısa (ör. 5 dk) ve "çıkmadan önce" kilidinin açılışı denenmeli.
- Vakit kilidi modül oldu (2026-11-21): Ayarlar'dan çıktı; ana sayfada `prayerLock` kartı (`PrayerLockCard`: kapalı / uygulama seçilmedi / şu an kilitli / plan), Düzen ekranında gizlenebilir. Panel modülleri `prayer_lock` ve `home.prayerLock` (yalnız iOS; Android bilinmeyen kartı atlar). Sunucuda kayıt yokken açık kabul edilir. Turlar: `prayerLock` (ilk giriş: ne yapar, aç, gizlilik), `prayerLockSetup` (açılınca: uygulamalar, kip, süre, vakitler), ana sayfada `home.prayerLock` adımı (`homePrayerLock`). Backend `HOME_SECTIONS`'a `prayerLock` eklendi; deploy mobil yayından sonra.
- Onboarding yenilendi (2026-11-21): sahneler kendi çizimimiz Lottie animasyonları (`scripts/gen-onboarding-lottie.py` → `Shared/mobile/assets/lottie/onboarding_*.json`, paket `lottie-spm` 4.5.2). Renkler rol adlarıyla temadan boyanır (`OnboardingAnimation`), uygulama rengi ve koyu tema ile değişir; "Hareketi azalt"ta durağan. Eski `OnboardingArt` (mor/mavi/pembe, gradyan, gölge) kaldırıldı; düğme düz accent kapsül, başlık 28 bold. Debug: `-SalahDebugOnboarding YES -SalahDebugOnboardingPage N`.
- Onboarding birleştirildi (2026-11-21): tanıtım 5 sayfa (hoş geldin, vakitler ve widget'lar, Kur'an ve ezber, ibadet ve seri, kıble/zikirmatik/kaza) + iOS'ta vakit kilidi (`prayer_lock` modülü açıksa) + konum ve bildirim. Eski `onboarding.s2-s6` anahtarları kaldırıldı. Animasyonlar 0-30 giriş (bir kez), 30-150 döngü.
- Sahne animasyonları uygulamada (2026-11-21): `SceneAnimation` (Salah/UI) ve `EmptyState(scene:)`. Kullanım: vakit kilidi ekranı (prayerLock), ezber boş ve grup hatmi boş (quran), alarm izni kartı ve serbest alarm yok (notifications), konum aramasında sonuç yok (location). Android aynı yerler (`ui/SceneAnimation.kt`), vakit kilidi hariç.
- Ekran açılışında sahne (2026-11-21): `ScreenScene` (giriş + bir tur, sonra durur, içerikle kayar). Alarmlar (izin verilmişse, notifications), Kaza (tools), Ezber (liste doluysa, quran), Grup hatmi (grup varsa, quran), Hatim planı (quran; girişsizken de). Android aynı (`ui/SceneAnimation.kt` `ScreenScene`).
- Özellik listesi 2026-11-21: Kontrol Merkezi ve Eylem düğmesi denetimleri (`SalahControls.swift`, iOS 18), StandBy büyük saat, Cuma akışı kartı, dua defteri, kıble kamera görünümü (`QiblaCameraView.swift`, `NSCameraUsageDescription`). Denetimler ve StandBy cihazda görülmedi; kamera kipinin yönü gerçek cihazda doğrulanmalı.
- Yeni diller (2026-11-21): fr, id, ur (sağdan sola), ru (Boşnakça 2026-11-22'de çıkarıldı, App Store Connect'te yok). Metinler `locales/{fr,id,ur,ru}.json`, `*.lproj` (izin ve Siri), widget tablosu 8 sütun (`WidgetL10n`). Dua ve Esma çevirileri kontrol bekliyor. Mağaza metinleri hazır (2026-11-22): `store/ios/metinler/app-store-metinleri-de-fr-id-ur-ru.txt`, Play `store/android/metinler/listing.json`; görseller henüz yok.
- Rakip karşılaştırması sonrası özellikler (2026-11-28, iki uygulama): Kur'an sekmesinde "Keşfet" satırı.
  - Konular (`Resources/topics.json`, 12 konu, 176 ayet; numaralar quran.com metniyle kontrol edildi). Bildirim ayarında ilham konuları ve sıklık (2 saat, 4 saat, günde 2, günde 1). İlham widget'ı 4 saatlik dilimlerle değişir (cihazda görülmedi).
  - Duvar kağıtları (ayet/dua/Esma, 4 tasarım, fotoğraflara kaydet: `NSPhotoLibraryAddUsageDescription`). Tebrik kartları ekranı (tüm vesileler, 3 mesaj, 3 tasarım).
  - Kıssalar (`Resources/stories.json`, 22 kıssa, ayet aralıkları quran.com ile; özetler ve başlıklar model çevirisi). Günün okuması (`Resources/daily-hadiths.json`: 423 uygun hadis kimliği).
  - Kilit ekranı (Shield) yeniden tasarlandı: seçili uygulama simgesi, düz uygulama rengi zemin, altın düğme (cihazda doğrulanmalı).
  - Yeni diller: es, it, ms, bn, hi, th (14 dil). Meal: bn 161, hi 122, ms 39, th 230, es 83, it 153 (quran.com). Hadis bn `ben`, diğerleri İngilizce. Sunucuya `en`. Tayca Gregoryen takvim. Güneş vakti es/it "Shuruq", ms "Syuruk".
  - YAYIN ÖNCESİ BİR BİLENE KONTROL ETTİR: kıssa özetleri (14 dil), yeni 6 dilde dua/Esma anlamları, tebrik mesajları (`shareCards.greeting.<kind>2/3`). Mağaza metinleri ve görselleri yeni 6 dil için yok.

- Panel modülleri (2026-11-28): Keşfet grubu `daily_reading`, `topics`, `stories`, `wallpapers`, `greetings` (backend `MODULES` + iki uygulamada kutucuk, ekran ve kart bağlantıları). Eski sunucuda modül kaydı yoksa açık kalır.
- Mağaza seti es/it/ms/bn/hi/th (2026-11-28): iphone/duo slaytları, header/search videoları, metinler `store/ios/metinler/app-store-metinleri-es-it-ms-bn-hi-th.txt`. Duo Mushaf slaytı Duo iç ekran çekimiyle (Xcode 27'de Simulator yerine DeviceHub: Duo sekmesinde açık duruş seçilir, sonra `screenshot --display=LCD-1`).
- 1.3.0 ek özellikler (2026-11-28): Zikirler (sabah/akşam, `ezkar.json`, panel modülü `ezkar`, Keşfet ilk kutucuk ve Dua ekranı), nafile oruç hatırlatıcı (bildirim ayarları; Ramazan, 1 Şevval, 10-13 Zilhicce hariç), ayet dinleme (konu, kıssa, günün okuması, zikirler), Günün okuması widget'ı, Siri: günün ayeti ve sabah/akşam zikirleri. Hoca kontrolü: ezkar.json'daki 4 yeni zikrin meali ve yeni çeviri metinleri. Cihazda doğrulanacak: widget düzeni, bildirimlerin tetiklenmesi.
