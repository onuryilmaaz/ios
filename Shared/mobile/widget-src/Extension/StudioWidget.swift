import SwiftUI
import WidgetKit
import AppIntents

struct StudioEntry:TimelineEntry {
  let date:Date
  let design:StudioDesign
  let content:StudioContent
}
struct StudioProvider:AppIntentTimelineProvider {
  func placeholder(in context:Context)->StudioEntry {
    StudioEntry(date:Date(),design:StudioDesign(),content:.sample)
  }
  func snapshot(for configuration:StudioConfigurationIntent,in context:Context) async->StudioEntry {
    if context.isPreview { return placeholder(in:context) }
    var cache=[String:StudioDesign]()
    return entry(Date(),selected:configuration.design?.id,cache:&cache)
  }
  func timeline(for configuration:StudioConfigurationIntent,in context:Context) async->Timeline<StudioEntry> {
    let now=Date(),cal=PrayerZone.calendar,selected=configuration.design?.id
    var dates:Set<Date>=[now]
    let midnight=cal.startOfDay(for:cal.date(byAdding:.day,value:1,to:now)!)
    dates.insert(midnight)
    for date in [now,midnight] {
      if let w=WidgetData.load(at:date) {
        for time in [w.imsak,w.gunes,w.ogle,w.ikindi,w.aksam,w.yatsi] {
          let parts=time.split(separator:":").compactMap { Int($0) }
          if parts.count==2, let d=cal.date(bySettingHour:parts[0],minute:parts[1],second:1,of:date),d>now { dates.insert(d) }
        }
      }
    }
    if let until=UserDefaults(suiteName:appGroupID)?.object(forKey:"studio.until") as? Date,until>now,until<midnight { dates.insert(until) }
    // Tasarım bütün girdiler için bir kez çözülür (fotoğraf büyük olabilir).
    var cache=[String:StudioDesign]()
    // Halka, çubuk ve gün çizgisi çizim anını gösterir; yalnız vakit girişlerinde yenilenirse hep başta kalır.
    if let canvas=design(at:now,selected:selected,cache:&cache)?.canvas,canvas.layouts.values.joined().contains(where:{ ($0.data=="timer" && ["ring","bar"].contains($0.view)) || ($0.data=="times" && $0.view=="line") }) {
      for step in stride(from:now.addingTimeInterval(1200),to:midnight,by:1200) { dates.insert(step) }
    }
    return Timeline(entries:dates.sorted().map { entry($0,selected:selected,cache:&cache) },policy:.after(midnight))
  }
  /// Seçili tasarım; gösterilemiyorsa (silinmiş, panelce kapalı, Plus bitmiş, oturum yok) varsayılan.
  /// Yalnız gereken anahtar çözülür.
  private func design(at date:Date,selected:String?,cache:inout [String:StudioDesign])->StudioDesign? {
    guard let ud=UserDefaults(suiteName:appGroupID) else { return nil }
    let member=(ud.object(forKey:"studio.until") as? Date ?? .distantPast)>date
    func load(_ key:String)->StudioDesign? {
      if let cached=cache[key] { return cached }
      guard let raw=ud.data(forKey:key),let design=try? JSONDecoder().decode(StudioDesign.self,from:raw) else { return nil }
      cache[key]=design
      return design
    }
    if selected?.isEmpty==false,let raw=ud.data(forKey:StudioStore.indexKey),
       let index=try? JSONDecoder().decode([StudioIndexEntry].self,from:raw),
       let id=StudioStore.pick(selected,index:index,member:member,free:ud.object(forKey:"studio.free") != nil),
       let design=load(StudioStore.designKey(id)) {
      return design
    }
    return load(member ? "studio.active":"studio.free")
  }
  private func entry(_ date:Date,selected:String?,cache:inout [String:StudioDesign])->StudioEntry {
    let ud=UserDefaults(suiteName:appGroupID)
    guard let design=design(at:date,selected:selected,cache:&cache) else {
      return StudioEntry(date:date,design:StudioDesign(blocks:["note"],note:WL.t("studioWidget.placeholder")),content:StudioContent())
    }
    let w=WidgetData.load(at:date),done=TrackerData.load(at:date)?.completedPrayers ?? []
    let win=computePrayerWindow(data:w,completed:done,at:date)
    var c=StudioContent(text:ud?.dictionary(forKey:"studio.facts") as? [String:String] ?? [:],end:win?.endDate)
    if let w {
      c.text["times"]=[w.imsak,w.ogle,w.ikindi,w.aksam,w.yatsi].map { WL.clock($0,marker:false) }.joined(separator:"   ")
      let now=PrayerZone.calendar.dateComponents([.hour,.minute],from:date)
      let time=String(format:"%02d:%02d",now.hour ?? 0,now.minute ?? 0)
      c.phase=time<w.imsak || time>=w.yatsi ? "night" : time<w.gunes ? "blue" : time<w.ogle ? "mint" : time<w.ikindi ? "emerald" : time<w.aksam ? "gold":"sunset"
    }
    if let win { c.text["prayer"]=win.headline+" · "+win.endTime }
    let slots=["sabah","ogle","ikindi","aksam","yatsi"].map { isPrayerCompleted($0,in:done) }
    let count=slots.filter { $0 }.count
    c.text["tracker"]=studioTracker(slots)
    c.text["goals"]=count==5 ? WL.t("studioWidget.allDone"):WL.t("studioWidget.leftToday",String(5-count))
    c.text["date"]=studioDate("dMMMMEEEE",date,PrayerZone.zone)
    c.text["hijri"]=HijriShared.text(at:date) ?? studioDate("dMMMMy",date,PrayerZone.zone,hijri:true)
    let reading=DailyReadingDay.load(for:PrayerZone.dayKey(date))
    c.text["verse"]=reading?.verse?.text
    c.text["dua"]=reading?.dua?.text
    c.text["esma"]=reading?.esma.map { $0.name+" · "+$0.meaning }
    c.text["ramadan"]=RamadanState.make(at:date).map { WL.t("studioWidget.ramadanDay",String($0.day),WL.clock($0.iftar)) } ?? WL.t("studioWidget.ramadanOff")
    c.text["dhikr"]=WL.t("studioWidget.dhikrToday",String(DhikrShared.rolled(DhikrShared.load() ?? DhikrShared.State()).today))
    if design.canvas != nil { c.data=canvasData(date,w:w,win:win,done:slots,reading:reading,text:c.text) }
    return StudioEntry(date:date,design:design,content:c)
  }
  private func canvasData(_ date:Date,w:WidgetData?,win:PrayerWindowState?,done:[Bool],reading:DailyReadingDay?,text:[String:String])->StudioCanvasData {
    let cal=PrayerZone.calendar
    var d=StudioCanvasData()
    d.zone=PrayerZone.zone
    d.today=PrayerZone.dayKey(date)
    let clock=cal.dateComponents([.hour,.minute],from:date)
    d.minutes=(clock.hour ?? 0)*60+(clock.minute ?? 0)
    if let w { d.times=[w.imsak,w.gunes,w.ogle,w.ikindi,w.aksam,w.yatsi] }
    if let win {
      d.next=win.mode == .current ? win.nextPrayer : win.prayerName
      d.nextKey=prayerKeyFromName(d.next ?? "")
      let end=cal.dateComponents([.hour,.minute],from:win.endDate)
      d.nextTime=String(format:"%02d:%02d",end.hour ?? 0,end.minute ?? 0)
      d.target=win.endDate
      d.title=win.headline
      // Sıradaki vakte sayılırken başlangıç, geçen son vakittir.
      d.start=win.startDate ?? d.times.compactMap { time -> Date? in
        let p=time.split(separator:":").compactMap { Int($0) }
        return p.count==2 ? cal.date(bySettingHour:p[0],minute:p[1],second:0,of:date) : nil
      }.filter { $0<=date }.max()
    }
    d.done=done
    d.markable=allPrayers.enumerated().map { i,p in done.indices.contains(i) && !done[i] && isPrayerAvailable(p,widget:w,at:date) }
    let dhikr=DhikrShared.rolled(DhikrShared.load() ?? DhikrShared.State(),now:date)
    d.dhikrToday=dhikr.today
    d.hijri=HijriShared.parts(at:date)
    d.hijriText=text["hijri"]
    d.verseText=reading?.verse?.text
    d.verseArabic=reading?.verse?.arabic
    d.verseSource=reading?.verse?.source
    d.dua=reading?.dua?.text
    d.esmaName=reading?.esma?.name
    d.esmaArabic=reading?.esma?.arabic
    d.city=text["city"]
    d.streak=text["streak"]
    d.streakCount=text["streakCount"]
    d.reading=text["reading"]
    d.ramadan=text["ramadan"]
    // {day, values:{parça kimliği: sayı}}; gün farklıysa sayaçlar sıfırdan.
    let counters=UserDefaults(suiteName:appGroupID)?.dictionary(forKey:StudioStore.countersKey)
    if counters?["day"] as? String==d.today { d.counters=counters?["values"] as? [String:Int] ?? [:] }
    return d
  }
}
private struct StudioDisplay:View {
  @Environment(\.widgetFamily) private var family
  let entry:StudioEntry
  var body:some View {
    if family == .accessoryRectangular {
      VStack(alignment:.leading,spacing:2) {
        if let canvas=entry.design.canvas {
          let data=entry.content.data ?? StudioCanvasData()
          ForEach(Array(canvas.layout("medium").filter { $0.data != "ornament" }.prefix(2)),id:\.id) { e in
            if e.data=="timer",let end=data.target,end>entry.date {
              Text(timerInterval:entry.date...end,countsDown:true).font(.headline).monospacedDigit()
            } else {
              Text(studioCanvasLine(e,data,at:entry.date)).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
            }
          }
        } else { ForEach(Array(entry.design.blocks.prefix(2)),id:\.self) { k in
          if k=="timer",let end=entry.content.end,end>entry.date {
            Text(timerInterval:entry.date...end,countsDown:true).font(.headline).monospacedDigit()
          } else {
            Text(k=="note" ? entry.design.note : entry.content.text[k] ?? "—")
              .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
          }
        } }
      }.containerBackground(.clear,for:.widget)
    } else {
      let size = family == .systemSmall ? "small" : family == .systemMedium ? "medium" : family == .systemLarge ? "large" : "tall"
      let face=StudioFace(design:entry.design,content:entry.content,date:entry.date,size:size)
      face.containerBackground(for:.widget) { face.backdrop }
    }
  }
}
struct StudioWidget:Widget {
  /// iOS 18+: eklenince tasarım seçimi kendiliğinden açılır. iOS 17: basılı tutup Widget'ı Düzenle.
  var body:some WidgetConfiguration {
    if #available(iOS 18.0,*) { return configuration.promptsForUserConfiguration() }
    else { return configuration }
  }
  private var configuration:some WidgetConfiguration {
    // Aynı `kind`: daha önce eklenmiş widget'lar kalır, seçimleri boş (varsayılan) olur.
    AppIntentConfiguration(kind:"SalahStudio",intent:StudioConfigurationIntent.self,provider:StudioProvider()) { e in
      StudioDisplay(entry:e)
    }.configurationDisplayName("Salah Studio").description(WL.t("studioWidget.description"))
      .supportedFamilies(StudioFormat.supportedFamilies).contentMarginsDisabled()
  }
}
