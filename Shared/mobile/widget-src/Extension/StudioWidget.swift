import SwiftUI
import WidgetKit

struct StudioEntry:TimelineEntry {
  let date:Date
  let design:StudioDesign
  let content:StudioContent
}
struct StudioProvider:TimelineProvider {
  func placeholder(in context:Context)->StudioEntry {
    StudioEntry(date:Date(),design:StudioDesign(),content:.sample)
  }
  func getSnapshot(in context:Context,completion:@escaping (StudioEntry)->Void) {
    completion(context.isPreview ? placeholder(in:context):entry(Date()))
  }
  func getTimeline(in context:Context,completion:@escaping (Timeline<StudioEntry>)->Void) {
    let now=Date(),cal=PrayerZone.calendar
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
    completion(Timeline(entries:dates.sorted().map(entry),policy:.after(midnight)))
  }
  func entry(_ date:Date)->StudioEntry {
    let ud=UserDefaults(suiteName:appGroupID)
    let expiry=ud?.object(forKey:"studio.until") as? Date ?? .distantPast
    let key=expiry>date ? "studio.active":"studio.free"
    guard let raw=ud?.data(forKey:key),let design=try? JSONDecoder().decode(StudioDesign.self,from:raw) else {
      return StudioEntry(date:date,design:StudioDesign(blocks:["note"],note:"Profil · Salah Studio"),content:StudioContent())
    }
    let w=WidgetData.load(at:date),done=TrackerData.load(at:date)?.completedPrayers ?? []
    let win=computePrayerWindow(data:w,completed:done,at:date)
    var c=StudioContent(text:ud?.dictionary(forKey:"studio.facts") as? [String:String] ?? [:],end:win?.endDate)
    if let w {
      c.text["times"]=[w.imsak,w.ogle,w.ikindi,w.aksam,w.yatsi].joined(separator:"   ")
      let now=PrayerZone.calendar.dateComponents([.hour,.minute],from:date)
      let time=String(format:"%02d:%02d",now.hour ?? 0,now.minute ?? 0)
      c.phase=time<w.imsak || time>=w.yatsi ? "night" : time<w.gunes ? "blue" : time<w.ogle ? "mint" : time<w.ikindi ? "emerald" : time<w.aksam ? "gold":"sunset"
    }
    if let win { c.text["prayer"]=win.headline+" · "+win.endTime }
    let slots=["sabah","ogle","ikindi","aksam","yatsi"].map { isPrayerCompleted($0,in:done) }
    let count=slots.filter { $0 }.count
    c.text["tracker"]=zip(slots,["S","Ö","İ","A","Y"]).map { ($0.0 ? "● ":"○ ")+$0.1 }.joined(separator:"  ")+"   \(count)/5"
    c.text["goals"]=count==5 ? "5 vakit tamamlandı":"Bugün \(5-count) vakit kaldı"
    let f=DateFormatter()
    f.locale=Locale(identifier:"tr_TR"); f.timeZone=PrayerZone.zone; f.dateFormat="d MMMM EEEE"
    c.text["date"]=f.string(from:date)
    f.calendar=Calendar(identifier:.islamicUmmAlQura); f.dateFormat="d MMMM y"
    c.text["hijri"]=f.string(from:date)
    let reading=DailyReadingDay.load(for:PrayerZone.dayKey(date))
    c.text["verse"]=reading?.verse?.text
    c.text["dua"]=reading?.dua?.text
    c.text["esma"]=reading?.esma.map { $0.name+" · "+$0.meaning }
    c.text["ramadan"]=RamadanState.make(at:date).map { "Ramazan · \($0.day). gün · İftar "+$0.iftar } ?? "Ramazan modu kapalı"
    c.text["dhikr"]="Bugün \(DhikrShared.rolled(DhikrShared.load() ?? DhikrShared.State()).today) zikir"
    return StudioEntry(date:date,design:design,content:c)
  }
}
private struct StudioDisplay:View {
  @Environment(\.widgetFamily) private var family
  let entry:StudioEntry
  var body:some View {
    if family == .accessoryRectangular {
      VStack(alignment:.leading,spacing:2) {
        ForEach(Array(entry.design.blocks.prefix(2)),id:\.self) { k in
          if k=="timer",let end=entry.content.end,end>entry.date {
            Text(timerInterval:entry.date...end,countsDown:true).font(.headline).monospacedDigit()
          } else {
            Text(k=="note" ? entry.design.note : entry.content.text[k] ?? "—")
              .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
          }
        }
      }.containerBackground(.clear,for:.widget)
    } else {
      let face=StudioFace(design:entry.design,content:entry.content,date:entry.date)
      face.containerBackground(for:.widget) { face.backdrop }
    }
  }
}
struct StudioWidget:Widget {
  var body:some WidgetConfiguration {
    StaticConfiguration(kind:"SalahStudio",provider:StudioProvider()) { e in
      StudioDisplay(entry:e)
    }.configurationDisplayName("Salah Studio").description("Profilde tasarladığın kişisel widget.")
      .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryRectangular]).contentMarginsDisabled()
  }
}
