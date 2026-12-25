import SwiftUI

private struct PlanBanner: View {
  @Environment(\.tokens) private var colors
  let style: Int
  let title, subtitle: String
  var fraction: Double?
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.title2.bold()).foregroundStyle(.white)
      Text(subtitle).font(.body).foregroundStyle(.white.opacity(0.84)).lineSpacing(4)
      if let fraction {
        GeometryReader { proxy in
          Capsule().fill(.white.opacity(0.16))
            .overlay(alignment: .leading) { Capsule().fill(Gold.s300).frame(width: proxy.size.width * min(1, max(0, fraction))) }
        }.frame(height: 6)
      }
    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(alignment: .topTrailing) {
      ZStack {
        ForEach(0..<5, id: \.self) { i in
          let d = CGFloat(44 + i * 28)
          if style == 1 {
            LearnStar().stroke(Gold.s300.opacity(0.28), lineWidth: 1).frame(width: d, height: d)
          } else {
            LearnRosette(points: style == 2 ? 16 : 12).stroke(Gold.s300.opacity(0.28), lineWidth: 1).frame(width: d, height: d)
          }
        }
      }.offset(x: 51, y: -50)
    }.background(AppPalette(style == 1 ? .navy : style == 2 ? .burgundy : style == 3 ? .purple : .forest).accent[9])
      .clipShape(RoundedRectangle(cornerRadius: 24))
  }
}

struct PlanChip: View {
  @Environment(\.tokens) private var colors
  let label: String
  let checked: Bool
  let tap: () -> Void
  var body: some View {
    Button(action: tap) {
      Text(label).font(.subheadline.weight(checked ? .bold : .medium))
        .foregroundStyle(checked ? colors.accent : colors.textSecondary)
        .padding(.horizontal, 16).frame(minHeight: 48)
        .background(checked ? colors.accentTint : colors.surface, in: RoundedRectangle(cornerRadius: 14))
    }.buttonStyle(PressableStyle()).accessibilityAddTraits(checked ? .isSelected : [])
  }
}


struct PlusPlan: Codable, Equatable {
  var chapter = 36
  var name = "Yâsîn"
  var first = 1
  var last = 83
  var minutes = 10
  var start: Int
  var span = 30
  var days = Set(1...7)
  var log: [Int:Int] = [:]
  var repeats: [Int:Int] = [:]
  var shortDay: Int?
  var suggested: Int?
  var total: Int { last - first + 1 }
  var count: Int { log.values.reduce(0,+) }
  var next: Int { first + count }
  func eligible(_ day: Int) -> Bool { days.contains((day+3)%7 + 1) }
  func spent(_ day: Int) -> Int { 2 * (log[day] ?? 0) + (repeats[day] ?? 0) }
  func budget(_ day: Int,_ short: Bool) -> Int { short && shortDay == day ? 5 : minutes }
  func session(_ day: Int,_ due: Int,_ short: Bool) -> (Int,Int) {
    guard eligible(day) else { return (0,0) }
    let slots = max(1,(day..<max(day,start+span)).filter(eligible).count)
    let left = max(0,budget(day,short)-spent(day))
    let reviews = min(left,due)
    let target = (total-count+(log[day] ?? 0)+slots-1)/slots
    return (reviews,min((left-reviews)/2,max(0,target-(log[day] ?? 0))))
  }
  func finish(_ day: Int) -> Int {
    guard !days.isEmpty else { return day }
    var d = day
    var left = total - count
    while left > 0 {
      if eligible(d) { left -= minutes / 2 }
      if left > 0 { d += 1 }
    }
    return d
  }
  mutating func complete(_ day: Int,_ verse: Int,_ short: Bool) {
    guard verse == next, next <= last, session(day,0,short).1 > 0 else { return }
    log[day,default:0] += 1
  }
  func suggestion(_ day: Int) -> Int? {
    guard day-start >= 7, day-(suggested ?? start) >= 7, count < total else { return nil }
    let missed = ((day-7)..<day).filter { eligible($0) && spent($0) == 0 }.count
    if missed >= 2 { return [5,10,20].last { $0 < minutes } }
    if missed == 0 && finish(day) >= start + span { return [10,20,30].first { $0 > minutes } }
    return nil
  }
  static var today: Int {
    let parts = Calendar(identifier:.gregorian).dateComponents([.year,.month,.day],from:Date())
    var cal = Calendar(identifier:.gregorian)
    cal.timeZone = TimeZone(secondsFromGMT:0)!
    return Int((cal.date(from:parts) ?? Date()).timeIntervalSince1970 / 86400)
  }
  static func label(_ day: Int) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier:"tr_TR")
    f.timeZone = TimeZone(secondsFromGMT:0)
    f.dateFormat = "d MMM"
    return f.string(from:Date(timeIntervalSince1970:Double(day)*86400))
  }
}

private struct StudioLaunchCard:View {
  let action:()->Void
  var body:some View {
    Button(action:action) {
      VStack(alignment:.leading,spacing:10) {
        HStack(spacing:6) {
          Ionicon("sparkles",size:14,color:studioColor("FFE2A2"))
          Text("WIDGET ATÖLYESİ").font(.system(size:10,weight:.bold)).tracking(1.4)
        }.foregroundStyle(studioColor("FFE2A2"))
        Text("Salah Studio").font(.system(size:27,weight:.bold,design:.serif))
          .foregroundStyle(studioColor("FFFAE9")).lineLimit(1).minimumScaleFactor(0.7)
        HStack(spacing:10) {
          Text("Tasarla").font(.system(size:14,weight:.bold))
          Ionicon("arrow-forward",size:16,color:studioColor("07372F"))
        }.foregroundStyle(studioColor("07372F")).padding(.horizontal,16).frame(minHeight:34)
          .background(LinearGradient(colors:[studioColor("FFF1C1"),studioColor("F8C164")],startPoint:.leading,endPoint:.trailing),in:Capsule())
      }.padding(.vertical,17).padding(.leading,20).padding(.trailing,122)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background {
          GeometryReader { geo in
            let width=min(geo.size.width*0.65,270)
            ZStack(alignment:.trailing) {
              studioColor("052D2B")
              ZStack {
                Image("plus_sky").resizable()
                Image("plus_studio").resizable().scaledToFit().scaleEffect(1.14)
              }.frame(width:width,height:width/1.5).offset(x:width*0.12)
            }.frame(width:geo.size.width,height:geo.size.height)
              .overlay(LinearGradient(stops:[.init(color:studioColor("094F46"),location:0),.init(color:studioColor("052D2B"),location:0.44),.init(color:.clear,location:0.68)],startPoint:.leading,endPoint:.trailing))
          }
        }
        .clipShape(RoundedRectangle(cornerRadius:23))
        .overlay { RoundedRectangle(cornerRadius:23).strokeBorder(studioColor("F8D38D").opacity(0.45)) }
    }.buttonStyle(PressableStyle(pressedOpacity:0.85))
      .accessibilityLabel("Salah Studio, widget tasarla")
      .padding(.horizontal,14).padding(.bottom,10.5)
  }
}

enum PlusFeature: String {
  case academy = "Salah Akademi"
  case assistant = "Salah AI"
  case insights = "Gelişmiş istatistikler"

  var required: Bool {
    guard let config = AppControlStore.shared.snapshot.plus,
      config.audience == "pilot" || (config.audience == "admin" && AuthStore.shared.user?.roles?.contains("admin") == true) else { return false }
    switch self {
    case .academy: return config.academyPlus != false
    case .assistant: return config.assistantPlus != false
    case .insights: return config.insightsPlus != false
    }
  }

  var locked: Bool { required && !LearnPremiumState.isPremium }
}

struct PlusGate<Content: View>: View {
  let feature: PlusFeature
  let content: () -> Content
  @State private var checking = true
  init(_ feature: PlusFeature, @ViewBuilder content: @escaping () -> Content) {
    self.feature = feature
    self.content = content
  }

  var body: some View {
    let id = AuthStore.shared.user?.id
    Group {
      if !feature.locked { content() }
      else if let id {
        if checking { ProgressView().padding() }
        else { PlusEntry(id:id,feature:feature).id(id) }
      } else {
        AppButton(title:t("auth.login.submit")) { AuthFlow.shared.present() }.padding()
      }
    }.task(id:feature.required ? id : nil) {
      guard feature.required, let id else { return }
      repeat {
        await StudioSync.refreshAccess()
        checking = false
        let expiry = AppControlStore.shared.plusAccess?.until ?? Date.distantPast
        let delay = expiry > Date() ? min(60,max(1,expiry.timeIntervalSinceNow)) : 60
        try? await Task.sleep(for:.seconds(delay))
        if let previous = AppControlStore.shared.plusAccess, previous.id == id, previous.until <= Date() {
          AppControlStore.shared.plusAccess = nil
        }
      } while !Task.isCancelled && AuthStore.shared.user?.id == id
    }
  }
}

struct PlusEntry: View {
  static var studioAvailable:Bool {
    let config=AppControlStore.shared.snapshot.plus ?? PlusSettings()
    let admin=DebugLaunch.isIsolated || AuthStore.shared.user?.roles?.contains("admin")==true
    return AuthStore.shared.user != nil && Localizer.shared.language == .tr && AppControlStore.shared.isOn("quran")
      && config.studio?.enabled != false && (config.audience=="pilot" || (admin && config.audience=="admin"))
  }
  let id: String
  @Environment(\.tokens) private var colors
  @State private var plan: PlusPlan?
  let studio:Bool
  let account:Bool
  let feature:PlusFeature?
  @State private var open = false
  @State private var edit = false
  @State private var offer = true
  @State private var until = Date.distantPast
  @State private var now = Date()
  @State private var day = PlusPlan.today
  @State private var message = ""
  @State private var paid = false
  @State private var used = false
  @State private var busy = false
  private var config: PlusSettings { AppControlStore.shared.snapshot.plus ?? PlusSettings() }
  private var admin: Bool { DebugLaunch.isIsolated || AuthStore.shared.user?.roles?.contains("admin") == true }
  private var visible: Bool { config.audience == "pilot" || (config.audience == "admin" && admin) }
  private var unlocked: Bool { visible && max(now,Date()) < until }
  init(id:String,studio:Bool=false,feature:PlusFeature?=nil,account:Bool=false) {
    self.account=account
    self.feature=feature
    self.studio=studio
    self.id = id
    _plan = State(initialValue: (studio || feature != nil || account || DebugLaunch.isIsolated) ? nil : LocalStore.decode(PlusPlan.self,"plus.study.v2."+id))
  }
  private func access(_ start: Bool) {
    guard !busy, visible, AuthStore.shared.user?.id == id else { return }
    busy = true
    message = ""
    Task {
      defer { busy = false }
      struct Response: Decodable {
        struct Access: Decodable { let seconds: Int; let used: Bool; let paid: Bool }
        let data: Access
      }
      do {
        let raw = try await APIClient.shared.send(start ? "POST":"GET","/premium/plus-access",body:start ? .object([:]) : nil)
        let data = try JSONDecoder().decode(Response.self,from:raw).data
        guard AuthStore.shared.user?.id == id else { return }
        paid = data.paid
        used = data.used
        now = Date()
        until = now.addingTimeInterval(Double(data.seconds))
        AppControlStore.shared.plusAccess=(id,until)
        if data.seconds > 0 { offer = false; if feature != nil { open=false } }
        else if start || used { message = used ? "Deneme süren sona erdi. Kayıtların korunuyor." : "Deneme şu anda kapalı." }
      } catch { message = "Erişim kontrol edilemedi. Bağlantını kontrol et." }
    }
  }
  private func save(_ value: PlusPlan) {
    guard AuthStore.shared.user?.id == id, unlocked, config.program != false else { return }
    if !DebugLaunch.isIsolated { LocalStore.encode(value,for:"plus.study.v2."+id) }
    plan = value
    edit = false
  }
  var body: some View {
    if visible && (account || feature != nil || (Localizer.shared.language == .tr && AppControlStore.shared.isOn("quran") && (studio || config.program != false))) {
      let policy=config.studio ?? StudioPolicy()
      Group {
        if let feature {
          VStack(spacing:12) {
            PlanBanner(style:0,title:feature.rawValue,subtitle:"Bu özellik Salah Plus’a dahil. Tek üyelikle tüm Plus özelliklerini kullan.")
            AppButton(title:"Salah Plus’ı keşfet") { offer=true; open=true; access(false) }
          }.padding(16)
        } else if studio {
          if Self.studioAvailable {
            StudioLaunchCard { offer=false;open=true;now=Date();access(false) }
          }
        } else {
          LibraryAction(icon:"sparkles-outline",label:account ? "Salah Plus  ·  Üyeliğim" : "Kur’an programım  ·  "+(plan?.name ?? "Plan oluştur")) {
            now = Date()
            day = PlusPlan.today
            offer = visible && (plan == nil || !unlocked)
            edit = false
            open = true
            access(false)
          }.padding(.horizontal,14).padding(.bottom,14)
        }
      }
        .fullScreenCover(isPresented:$open) {
          Group {
            if busy && until == .distantPast {
              VStack { ProgressView("Erişim kontrol ediliyor…"); Button("Kapat") { open=false } }
            } else if !studio && config.program == false && !unlocked {
              PlusOffer(id:id,refresh:{access(false)},config:config,busy:busy,used:used,message:message,hasPlan:false,close:{open=false},history:{}) {
                if config.trial && !used { access(true) } else { open=false }
              }
            } else if studio && visible && policy.enabled {
              StudioEditor(id:id,policy:policy,access:unlocked,until:until,exit:{open=false},upgrade:{offer=true})
                .fullScreenCover(isPresented:$offer) {
                  PlusOffer(studioFirst:true,id:id,refresh:{access(false)},config:config,busy:busy,used:used || unlocked,message:message,hasPlan:false,
                    close:{offer=false},history:{}) {
                      if config.trial && !used && !unlocked { access(true) } else { offer=false }
                    }
                }
            } else if visible && (offer || (!unlocked && (studio || plan == nil))) {
              PlusOffer(id:id,refresh:{access(false)},config:config,busy:busy,used:used || unlocked,message:message,hasPlan:plan != nil,
                close:{ open = false },history:{ offer = false }) {
                  if config.trial && !used && !unlocked { access(true) }
                  else { open = false }
                }
            } else { workspace }
          }.foregroundStyle(colors.textPrimary).background(colors.canvas.ignoresSafeArea()).environment(\.tokens,colors)
            .task {
              var ticks = 0
              while !Task.isCancelled {
                if ticks == 4 { access(false); ticks = 0 }
                ticks += 1
                now = Date()
                day = PlusPlan.today
                try? await Task.sleep(for:.seconds(15))
              }
            }
        }
    }
  }
  private var workspace: some View {
    VStack {
      HStack {
        Text("Salah Plus").font(.title2.bold())
        Spacer()
        CircleIconButton(icon:"close",accessibilityLabel:t("common.close")) { open = false }
      }.padding()
      ScrollView {
        VStack(alignment:.leading,spacing:14) {
          if unlocked && paid { Text("Salah Plus aktif").font(.headline).foregroundStyle(colors.accent) }
          if unlocked && !paid {
            Text("Ücretsiz deneme · \(Int(ceil(until.timeIntervalSince(now)/86400))) gün kaldı").font(.subheadline.bold()).foregroundStyle(colors.accent)
          }
          if account || config.program == false {
            Text("Üyeliğine dahil özellikleri uygulamadan kullanabilirsin.")
            PlusCheckout(id:id,paid:paid) { access(false) }
          } else if unlocked && (plan == nil || edit) {
            Setup(active:plan,day:day,cancel:{ edit = false },save:save)
          } else if let current = plan {
            PlanBanner(style:0,title:"\(current.name)  ·  \(current.count)/\(current.total)",
              subtitle:current.next > current.last ? "Hedef tamamlandı" : "Sıradaki · \(current.next). ayet",
              fraction: Double(current.count)/Double(current.total))
            if unlocked {
              Practice(p:current,config:config,day:day,save:save) { verse in
                open = false
                NotificationCenter.default.post(name:Notification.Name("salah.find.tab"),object:RootView.Tab.quran)
                QuranNavigation.shared.path = [.surah(current.chapter,verse)]
              }
              LibraryAction(icon:"settings-outline",label:"Planı düzenle") { edit = true }
            } else { Text("Planın ve ilerlemen korunuyor. Yeni çalışmalar kapalı.") }
            if visible && !unlocked { LibraryAction(icon:"sparkles-outline",label:"Salah Plus’ı keşfet") { offer = true } }
            Text("Çalışma geçmişi").font(.headline)
            ForEach(Set(current.log.keys).union(current.repeats.keys).sorted(by:>),id:\.self) { d in
              Text("\(PlusPlan.label(d))  ·  \(current.log[d] ?? 0) ayet  ·  \(current.repeats[d] ?? 0) tekrar").foregroundStyle(colors.textSecondary)
            }
          }
        }.padding(18)
      }
    }
  }
}

private struct PlusOffer: View {
  var studioFirst=false
  let id:String
  let refresh:()->Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var lifted = false
  private let night = Color(hex:0x032a29)
  private let ivory = Color(hex:0xfffaeb)
  private let mist = Color(hex:0xbcd8d3)
  private let gold = Color(hex:0xffd888)
  let config: PlusSettings
  let busy,used: Bool
  let message: String
  let hasPlan: Bool
  let close,history,proceed: () -> Void
  private var trial: Bool { config.trial && !used }
  @State private var page = 0
  @Environment(\.dynamicTypeSize) private var typeSize
  private var slides: [(scene:String,title:String,detail:String)] {
    var items = [("quran",config.headline,"Kur’an çalışacağın günleri ve süreyi seç.\nSalah sana özel bir plan hazırlasın.")]
    if config.shortSession { items.append(("times","Bugün 5 dakikan mı var?","Kısa oturumda önce tekrarlarını yap.\nVaktin kalırsa yeni ayetlere geç.")) }
    if config.weekly { items.append(("tracker","Kendi ritmini bul.","Son yedi gündeki ilerlemeni gör.\nÖnerilen süreyi istersen planına uygula.")) }
    if config.program == false { items.removeAll() }
    if config.academyPlus != false { items.insert(("quran","Salah Akademi","Kur’an, namaz ve ezber çalışmalarını tek yerde sürdür."),at:0) }
    if config.assistantPlus != false { items.append(("studio","Salah AI","Sorularını asistana sor, dua önerileri al.")) }
    if config.insightsPlus != false { items.append(("tracker","Gelişmiş istatistikler","Aylık ve yıllık özetlerini, ibadet geçmişini ve hatim ilerlemeni gör.")) }
    if config.academyPlus == false && config.learnPremium == true { items.append(("quran","Öğren","Premium kurslara, ünitelere ve derslere eriş.")) }
    if config.studio?.enabled != false { items.append(("studio","Salah Studio","Widget’ını tasarla. Plus ile kaydet ve ana ekranında kullan.")) }
    if studioFirst && config.studio?.enabled != false { let studio=items.removeLast();items.insert(studio,at:0) }
    if items.isEmpty { items.append(("quran","Salah Plus","Üyelik bilgilerin")) }
    return items
  }

  private func slide(_ i:Int, art:CGFloat, measuring:Bool) -> some View {
    let item = slides[i]
    return VStack(spacing:0) {
      if measuring { Color.clear.frame(height:art) }
      else {
        ZStack {
          Image("plus_sky").resizable()
          Image("plus_"+item.scene).resizable().offset(y:reduceMotion ? 0 : (lifted ? -3 : 3))
        }.frame(width:art*1.5,height:art).accessibilityHidden(true)
      }
      Text(item.title).padding(.horizontal,20).font(.system(size:32,weight:.bold,design:.serif)).tracking(-0.7)
      Text(item.detail).padding(.horizontal,20).font(.body).lineSpacing(3).foregroundStyle(mist).padding(.top,10)
    }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
  }

  private func carousel(_ art:CGFloat) -> some View {
    let items = slides
    return ZStack {
      ForEach(items.indices,id:\.self) { i in slide(i,art:art,measuring:true) }
    }.hidden().frame(maxWidth:.infinity).overlay {
      TabView(selection:$page) {
        ForEach(items.indices,id:\.self) { i in slide(i,art:art,measuring:false).tag(i) }
      }.tabViewStyle(.page(indexDisplayMode:.never))
    }.onChange(of:items.count) { _,count in page = min(page,count-1) }
  }

  var body: some View {
    VStack(spacing:0) {
      HStack(spacing:7) {
        Ionicon("sparkles",size:18,color:gold)
        Text("Salah Plus").font(.system(size:20,weight:.bold,design:.serif))
      }.frame(maxWidth:.infinity,minHeight:48).overlay(alignment:.trailing) {
        Button(action:close) {
          Ionicon("close",size:22,color:ivory).frame(width:44,height:44).background(.white.opacity(0.08),in:Circle())
        }.accessibilityLabel(t("common.close"))
      }.padding(.horizontal,18)
      GeometryReader { proxy in
        let art = min(proxy.size.width / 1.5,max(160,min(346,proxy.size.height * 0.47)))
        ScrollView {
          VStack(spacing:0) {
            Spacer(minLength:0)
            carousel(art)
            Spacer(minLength:0)
            if slides.count > 1 {
              HStack(spacing:0) {
                ForEach(slides.indices,id:\.self) { i in
                  Button { withAnimation { page = i } } label: {
                    Capsule().fill(page == i ? gold : Color(hex:0x49716b))
                      .frame(width:page == i ? 28 : 8,height:6).frame(width:44,height:44).contentShape(Rectangle())
                  }.accessibilityLabel(slides[i].title).accessibilityAddTraits(page == i ? .isSelected : [])
                }
              }
            }
            Spacer(minLength:0)
            VStack(spacing:10) {
              PlusCheckout(id:id,refresh:refresh)
              if hasPlan { Button("Kayıtlı planımı gör",action:history).foregroundStyle(ivory).padding(12) }
              if !message.isEmpty { Text(message).foregroundStyle(mist) }
            }.padding(.horizontal,20)
            Spacer(minLength:0)
          }.frame(minHeight:proxy.size.height)
        }
      }
      VStack(spacing:12) {
        Button(action:proceed) {
          HStack(spacing:10) {
            Text(busy ? "Bekleyin…" : trial ? "\(config.trialDays ?? 7) gün ücretsiz dene" : "Kapat")
              .font(.headline.bold())
            if !busy { Ionicon("arrow-forward",size:20,color:night) }
          }.frame(maxWidth:.infinity).padding(17).foregroundStyle(night)
            .background(LinearGradient(colors:[Color(hex:0xffe8aa),Color(hex:0xf3bd62),Color(hex:0xffdc91)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
        }.buttonStyle(.plain).disabled(busy)
        Text(trial ? "Kart gerekmez. Deneme kendiliğinden biter." : "Bu özellik için aktif Salah Plus üyeliği gerekir.")
          .font(.footnote).foregroundStyle(mist).multilineTextAlignment(.center)
      }.padding(.horizontal,20).padding(.vertical,12)
    } .foregroundStyle(ivory).background(night.ignoresSafeArea()).preferredColorScheme(.dark)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration:2.4).repeatForever(autoreverses:true)) { lifted = true }
      }
  }
}

private struct Setup: View {
  @Environment(\.tokens) private var colors
  let active: PlusPlan?
  let day: Int
  let cancel: () -> Void
  let save: (PlusPlan) -> Void
  @State private var draft: PlusPlan
  @State private var a: String
  @State private var b: String
  @State private var picking = false
  @State private var confirm = false
  @State private var chapters = QuranService.surahsCached()
  init(active:PlusPlan?,day:Int,cancel:@escaping ()->Void,save:@escaping (PlusPlan)->Void) {
    self.active = active
    self.day = day
    self.cancel = cancel
    self.save = save
    let p = active ?? PlusPlan(start:day)
    _draft = State(initialValue:p)
    _a = State(initialValue:String(p.first))
    _b = State(initialValue:String(p.last))
  }
  private var chapterPicker: some View {
    let names = Dictionary(chapters.map { ($0.id,$0.name) },uniquingKeysWith:{ first,_ in first })
    return ScrollView {
      LazyVStack(spacing:8) {
        ForEach(1...114,id:\.self) { n in
          let name = names[n] ?? [1:"Fâtiha",36:"Yâsîn",112:"İhlâs"][n] ?? "\(n). sure"
          LibraryAction(icon:"book-outline",label:"\(n) · \(name)",selected:draft.chapter == n) {
            draft.chapter = n
            draft.name = name
            a = "1"
            b = String(QuranIndex.verseCounts[n-1])
            picking = false
          }
        }
      }.padding()
    }.learnBackground()
  }
  private func choices(_ list:[Int],_ unit:String,_ value:Binding<Int>) -> some View {
    ScrollView(.horizontal,showsIndicators:false) {
      HStack {
        ForEach(list,id:\.self) { n in
          PlanChip(label:"\(n) \(unit)",checked:value.wrappedValue == n) { value.wrappedValue = n }
        }
      }
    }
  }
  var body: some View {
    VStack(alignment:.leading,spacing:14) {
      Text("Nereden başlayalım?").font(.headline)
      LibraryAction(icon:"book-outline",label:draft.name+" · Sure seç") { picking = true }
        .sheet(isPresented:$picking) { chapterPicker }
      HStack {
        InputField(label:"İlk ayet",text:$a,keyboard:.numberPad,maxLength:3)
        InputField(label:"Son ayet",text:$b,keyboard:.numberPad,maxLength:3)
      }
      Text("Günlük süre").font(.headline)
      choices([5,10,20,30],"dk",$draft.minutes)
      Text("Çalışma günleri").font(.headline)
      ScrollView(.horizontal,showsIndicators:false) {
        HStack {
          ForEach(1...7,id:\.self) { d in
            PlanChip(label:["Pzt","Sal","Çar","Per","Cum","Cmt","Paz"][d-1],checked:draft.days.contains(d)) {
              if draft.days.contains(d) { draft.days.remove(d) } else { draft.days.insert(d) }
            }
          }
        }
      }
      Text("Hedef süresi").font(.headline)
      choices([7,14,30,60,90],"gün",$draft.span)
      validation
      if active != nil { PlanChip(label:"Vazgeç",checked:false,tap:cancel) }
    }.onChange(of:draft) { confirm = false }.onChange(of:a) { confirm = false }.onChange(of:b) { confirm = false }
      .task { if chapters.isEmpty && !DebugLaunch.isIsolated { chapters = await QuranService.surahs() } }
  }
  @ViewBuilder private var validation: some View {
    let n = QuranIndex.verseCounts[draft.chapter-1]
    if let first = Int(a),let last = Int(b),first >= 1,last >= first,last <= n,!draft.days.isEmpty {
      let replace = active != nil && (active?.chapter != draft.chapter || active?.first != first || active?.last != last)
      let value = adjusted(first,last,replace)
      let end = value.finish(day)
      let target = value.start + value.span - 1
      Text("Hedef · \(PlusPlan.label(target))   /   Yeni ayet başına yaklaşık 2 dk").foregroundStyle(colors.textSecondary)
      if end > target {
        Text("Bu süreyle en erken \(PlusPlan.label(end)) tarihinde bitebilir. Tekrarlar bitişi uzatabilir.").foregroundStyle(colors.accent)
      }
      if replace { Text("Aralığı değiştirince plan geçmişi sıfırlanır. Ezber kayıtları korunur.") }
      AppButton(title:confirm ? "Yeni planı onayla" : "Planı kaydet") {
        if replace && !confirm { confirm = true } else { save(value) }
      }
    } else { Text("1–\(n) arasında geçerli bir aralık ve en az bir gün seç.").foregroundStyle(colors.textSecondary) }
  }
  private func adjusted(_ first:Int,_ last:Int,_ replace:Bool) -> PlusPlan {
    var value = draft
    value.first = first
    value.last = last
    if replace {
      value.start = day
      value.log = [:]
      value.repeats = [:]
      value.shortDay = nil
      value.suggested = nil
    }
    return value
  }
}

private struct Practice: View {
  @Environment(\.tokens) private var colors
  let p: PlusPlan
  let config: PlusSettings
  let day: Int
  let save: (PlusPlan)->Void
  let read: (Int)->Void
  private var hifz: Bool { AppControlStore.shared.isOn("hifz") && !DebugLaunch.isIsolated }
  private var due: [HifzPlan.Card] {
    guard hifz else { return [] }
    return HifzStore.shared.due().filter { $0.surah == p.chapter && $0.verse >= p.first && $0.verse <= p.last }
  }
  private func update(_ edit:(inout PlusPlan)->Void) {
    var value = p
    edit(&value)
    save(value)
  }
  var body: some View {
    let (review,new) = p.session(day,due.count,config.shortSession)
    let budget = p.budget(day,config.shortSession)
    Text("Bugün · \(budget) dk").font(.headline)
    if config.shortSession && p.minutes > 5 && p.spent(day) == 0 && p.eligible(day) {
      PlanChip(label:budget == 5 ? "Normal süreye dön" : "Bugün 5 dakikam var",checked:budget == 5) {
        update { $0.shortDay = budget == 5 ? nil : day }
      }
    }
    Text("\(review) tekrar  ·  \(new) yeni ayet  ·  Hedef \(PlusPlan.label(p.start+p.span-1))").foregroundStyle(colors.textSecondary)
    if review > 0,let card = due.first {
      LibraryAction(icon:"book-outline",label:"Tekrar · \(card.verse). ayeti aç") { read(card.verse) }
      HStack {
        PlanChip(label:"Zorlandım",checked:false) { rate(card,.hard) }
        PlanChip(label:"Hatırladım",checked:false) { rate(card,.remembered) }
      }
    } else if new > 0 {
      let verse = p.next
      LibraryAction(icon:"book-outline",label:"Kur’an’da aç · \(verse). ayet") { read(verse) }
      AppButton(title:"\(verse). ayeti tamamladım") {
        update { $0.complete(day,verse,config.shortSession) }
      }
      if hifz && !HifzStore.shared.cards.contains(where:{ $0.surah == p.chapter && $0.verse == verse }) {
        PlanChip(label:"Ezber listeme ekle",checked:false) {
          HifzStore.shared.add(surah:p.chapter,verses:[(verse,QuranIndex.verseCounts.prefix(p.chapter-1).reduce(0,+)+verse)])
        }
      }
    } else {
      Text(p.eligible(day) ? "Bugünkü çalışma tamamlandı." : "Bugün dinlenme günü.").foregroundStyle(colors.textSecondary)
    }
    if config.weekly { weekly }
  }
  private func rate(_ card:HifzPlan.Card,_ rating:HifzPlan.Rating) {
    guard due.contains(card) else { return }
    HifzStore.shared.rate(card,rating)
    update { $0.repeats[day,default:0] += 1 }
  }
  @ViewBuilder private var weekly: some View {
    let week = (day-6)...day
    let days = week.filter { p.spent($0)>0 }.count
    let verses = week.reduce(0) { $0+(p.log[$1] ?? 0) }
    let repeats = week.reduce(0) { $0+(p.repeats[$1] ?? 0) }
    Text("Son 7 gün").font(.headline)
    Text("\(days) gün  ·  \(verses) ayet  ·  \(repeats) tekrar").foregroundStyle(colors.textSecondary)
    HStack(alignment:.bottom,spacing:8) {
      ForEach(Array(week),id:\.self) { d in
        VStack(spacing:5) {
          let n = p.spent(d)
          RoundedRectangle(cornerRadius:6).fill(n > 0 ? colors.accent : colors.line)
            .frame(height:CGFloat(4+38*n/max(p.minutes,n)))
            .frame(height:42,alignment:.bottom)
          Text(String(PlusPlan.label(d).prefix(2)).trimmingCharacters(in:.whitespaces)).font(.caption).foregroundStyle(colors.textSecondary)
        }
      }
    }.padding(14).background(colors.surface,in:RoundedRectangle(cornerRadius:18))
    if let next = p.suggestion(day) {
      Text(next < p.minutes ? "Kaçırdığın günler için daha kısa bir süre deneyebilirsin." : "Hedefine yaklaşmak için süreyi artırabilirsin.")
      HStack {
        PlanChip(label:"\(next) dk uygula",checked:true) { update { $0.minutes = next; $0.suggested = day } }
        PlanChip(label:"Şimdi değil",checked:false) { update { $0.suggested = day } }
      }
    }
  }
}
