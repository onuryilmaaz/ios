import SwiftUI
import WidgetKit

let studioKeys = ["prayer","timer","times","tracker","date","hijri","city","verse","dua","esma","dhikr","streak","reading","goals","ramadan","note"]
// Uygulama seçili dili Localizer'dan okur; widget eklentisi JSON okuyamadığı için WL tablosunu kullanır.
func studioText(_ key:String)->String {
  #if SALAH_WIDGET
  WL.t("studioWidget."+key)
  #else
  t("studioWidget."+key)
  #endif
}
var studioLanguage:String {
  #if SALAH_WIDGET
  WL.lang
  #else
  Localizer.shared.language.rawValue
  #endif
}
var studioLocale:Locale { Locale(identifier:studioLanguage=="th" ? "th@calendar=gregorian" : studioLanguage) }
/// Namaz takibi harfi: vakit adının ilk harfi (Arapça tanımlık atlanır, yoksa beşi de aynı harf olur).
func studioInitial(_ prayer:String)->String {
  #if SALAH_WIDGET
  let name=WL.prayer(prayer)
  #else
  let name=t("prayers."+prayer)
  #endif
  return String((name.hasPrefix("ال") ? name.dropFirst(2) : name[...]).prefix(1))
}
func studioTracker(_ done:[Bool])->String {
  zip(done,["sabah","ogle","ikindi","aksam","yatsi"]).map { ($0.0 ? "● ":"○ ")+studioInitial($0.1) }.joined(separator:"  ")+"   \(done.filter { $0 }.count)/5"
}
func studioDate(_ template:String,_ date:Date,_ zone:TimeZone,hijri:Bool = false)->String {
  let f=DateFormatter()
  f.locale=studioLocale
  f.timeZone=zone
  if hijri { f.calendar=Calendar(identifier:.islamicUmmAlQura) }
  f.setLocalizedDateFormatFromTemplate(template)
  return f.string(from:date)
}
/// Değişkenli metin: uygulamada `{{ad}}`, widget tablosunda sırayla `%@`.
func studioText(_ key:String,_ vars:[(String,String)])->String {
  var text=studioText(key)
  for (name,value) in vars {
    #if SALAH_WIDGET
    if let r=text.range(of:"%@") { text.replaceSubrange(r,with:value) }
    #else
    text=text.replacingOccurrences(of:"{{\(name)}}",with:value)
    #endif
  }
  return text
}
var studioNames:[String:String] { Dictionary(uniqueKeysWithValues:studioKeys.map { ($0,studioText($0)) }) }
let studioThemes = ["emerald","cream","night","sunset","gold","blue","rose","mint","black","auto"]
var studioTitles:[String] { studioThemes.map { $0=="gold" ? "Salah Plus" : $0=="black" ? "AMOLED" : studioText($0) } }
let studioPalette = ["176657 073832","FFFAEB EBD8B7","34406D 0C1732","AC4A36 4B2045","19564B 032A29","106DA0 0B244A","FFE1E7 E7B5C2","DAF9EA A8E1CB","000000 000000","E9BB75 133E62"]
func studioColor(_ hex:String) -> Color {
  let n = Int(hex, radix:16) ?? 0
  return Color(red:Double(n>>16)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255)
}
func studioGradient(_ key:String) -> LinearGradient {
  let pair=studioPalette[studioThemes.firstIndex(of:key) ?? 0]
  return LinearGradient(colors:pair.split(separator:" ").map { studioColor(String($0)) },startPoint:.topLeading,endPoint:.bottomTrailing)
}
// Representative iPhone canvases in points. WidgetKit supplies the actual size at runtime.
enum StudioFormat:Int,CaseIterable,Identifiable {
  case small,medium,large,extraLarge
  var id:Int { rawValue }
  var title:String {
    switch self {
    case .small: studioText("small")
    case .medium: studioText("medium")
    case .large: studioText("large")
    case .extraLarge: studioText("extraLarge")
    }
  }
  var canvas:CGSize {
    switch self {
    case .small: CGSize(width:158,height:158)
    case .medium: CGSize(width:338,height:158)
    case .large: CGSize(width:338,height:354)
    case .extraLarge: CGSize(width:338,height:550)
    }
  }
  static var supportedFamilies:[WidgetFamily] {
    var result:[WidgetFamily]=[.systemSmall,.systemMedium,.systemLarge]
    #if compiler(>=6.4)
    if #available(iOS 27.0,*) { result.append(.systemExtraLargePortrait) }
    #endif
    result.append(.accessoryRectangular)
    return result
  }
}

struct StudioStyle: Codable,Equatable {
  var align:String?
  var scale:Int?
  var ink:String?
  var serif:Bool?
  var space=100
  var bold:Bool?
}
struct StudioDesign: Codable,Equatable,Identifiable {
  var id="", name=studioText("myDay"), theme="emerald"
  var blocks=["prayer","timer","times"]
  var align="center", serif=false, plus=false
  var image:String?
  var note="", scale=100, opacity=45, icons=true, ink="", source="", size=1
  var styles:[String:StudioStyle]?
  /// Studio 2 tuvali. Doluysa yeni çizim kullanılır; yoksa tasarım eskisi gibi çizilir.
  var canvas:StudioCanvas?
  func style(_ k:String)->StudioStyle { styles?[k] ?? StudioStyle() }
  mutating func setStyle(_ k:String,_ style:StudioStyle) {
    var map=styles ?? [:]
    map[k]=style==StudioStyle() ? nil : style
    styles=map.isEmpty ? nil : map
  }
  func weight(_ k:String)->CGFloat {
    let base:CGFloat=k=="timer" ? 1.65 : ["verse","dua"].contains(k) ? 1.8 : 1
    return base*CGFloat(min(180,max(60,style(k).space)))/100
  }
  func rowAt(_ y:CGFloat,height:CGFloat)->String? {
    var cursor=(y-12)/max(1,height-24)*blocks.map(weight).reduce(0,+)
    for k in blocks { cursor-=weight(k);if cursor<=0 { return k } }
    return blocks.last
  }
  var premium:Bool {
    canvas != nil || blocks.contains { style($0) != StudioStyle() } || plus || !studioThemes.prefix(3).contains(theme) || image != nil || serif || scale != 100 || align != "center" || !ink.isEmpty || !icons
  }
}
struct StudioTemplate: Codable,Equatable {
  var id,name:String?
  var theme:String
  var blocks:[String]
  var align:String
  var serif:Bool
  var plus:Bool?
  var image:String?
  var design:StudioDesign {
    StudioDesign(name:name ?? studioText("myDay"),theme:theme,blocks:blocks,align:align,serif:serif,plus:plus ?? false,image:image,source:id ?? "")
  }
}
struct StudioPolicy: Codable,Equatable {
  var enabled=true, ai=false
  var disabled:[String]=[]
  var templates:[StudioTemplate]=[]
  var keys:[String] { studioKeys.filter { !disabled.contains($0) } }
}
struct StudioBook: Codable {
  var items:[StudioDesign]=[]
  var until=Date.distantPast
  func allowed(_ d:StudioDesign,access:Bool,plusOnly:Bool = true) -> Bool {
    access || (!plusOnly && !d.premium && (items.isEmpty || items.contains { $0.id == d.id }))
  }
}
struct StudioContent {
  var text:[String:String]=[:]
  var end:Date?
  var phase="emerald"
  /// Tuvalli tasarımın verisi.
  var data:StudioCanvasData?
  static var sample:StudioContent {
    let lang=studioLanguage,tr=lang=="tr",rtl=lang=="ar" || lang=="ur"
    #if SALAH_WIDGET
    let asr=WL.prayer("ikindi")
    #else
    let asr=t("prayers.ikindi")
    #endif
    let zone=TimeZone(secondsFromGMT:0)!
    return StudioContent(text:["prayer":asr+" · "+WL.clock("16:42"),"timer":"01:24:36","times":["05:12","13:08","16:42","19:31","21:00"].map { WL.clock($0,marker:false) }.joined(separator:"   "),
      "tracker":studioTracker([true,true,false,false,false]),"city":tr ? "İstanbul" : "Istanbul",
      "date":studioDate("dMMMMEEEE",Date(timeIntervalSince1970:1_747_047_600),zone),
      "hijri":studioDate("dMMMM",Date(timeIntervalSince1970:1_736_942_400),zone,hijri:true),
      "reading":studioText("readingVerse",[("surah",tr ? "Bakara" : rtl ? "البقرة" : "Al-Baqarah"),("verse","35")]),
      "goals":studioText("leftToday",[("count","3")]),"streak":studioText("streakDays",[("count","12")]),
      "esma":tr ? "Er-Rahmân" : rtl ? "الرحمن" : "Ar-Rahman","verse":studioText("sampleVerse"),"dua":studioText("sampleDua"),
      "dhikr":studioText("dhikrToday",[("count","33")]),"ramadan":studioText("sampleIftar",[("time",WL.clock("19:31"))])],
      data:.sample(at:Date()))
  }
}
struct StudioFace:View {
  let design:StudioDesign
  let content:StudioContent
  let date:Date
  /// Tuvalli tasarımda widget ailesinin boyu ("small" ... "tall").
  var size:String?
  @Environment(\.layoutDirection) private var direction
  private var key:String { design.theme=="auto" ? content.phase : design.theme }
  private var light:Bool { ["cream","mint","rose"].contains(key) && design.image==nil }
  private var ink:Color { studioColor(design.ink.isEmpty ? (light ? "15382F":"FFFAE9") : design.ink) }
  private var accent:Color { studioColor(light ? "805825":"FFDA87") }
  @ViewBuilder var backdrop:some View {
    if let canvas=design.canvas {
      StudioCanvasBackdrop(canvas:canvas,phase:content.phase,image:design.image)
    } else {
      blocksBackdrop
    }
  }
  private var blocksBackdrop:some View {
    GeometryReader { g in
      ZStack {
        studioGradient(key)
        if let raw=design.image,let data=Data(base64Encoded:raw),let photo=UIImage(data:data) {
          Image(uiImage:photo).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height)
          Color.black.opacity(Double(design.opacity)/100)
        } else if key != "black" {
          ForEach(0..<12,id:\.self) { i in
            Ellipse().stroke(accent.opacity(0.19),lineWidth:0.7).frame(width:46,height:186)
              .rotationEffect(.degrees(Double(i)*15)).position(x:g.size.width,y:g.size.height*0.12)
          }
        }
      }.frame(width:g.size.width,height:g.size.height).clipped()
    }
  }
  @ViewBuilder private func line(_ k:String, height:CGFloat,width:CGFloat,magnification:CGFloat) -> some View {
    let style=design.style(k)
    let align=style.align ?? design.align
    // Tasarımdaki sol/sağ fizikseldir; sağdan sola dillerde leading/trailing yer değiştirir.
    let rtl=direction == .rightToLeft
    let leading=align==(rtl ? "right":"left"),trailing=align==(rtl ? "left":"right")
    let alignment:Alignment=leading ? .leading : trailing ? .trailing : .center
    let timer=k=="timer"
    let first=design.blocks.first==k
    let big=timer || design.blocks.count==1
    let base:CGFloat=timer ? min(42*magnification,width/5.8) : (big ? 24:16)*magnification
    let size=min(height*0.68,base*CGFloat(style.scale ?? design.scale)/100)
    let compactTimes=k=="times" && width<240
    let raw=k=="note" ? design.note : content.text[k] ?? ((studioNames[k] ?? "")+" · —")
    let text=compactTimes ? raw.split(separator:" ").joined(separator:" ") : raw
    Group {
      if timer,let end=content.end,end>date {
        Text(timerInterval:date...end,countsDown:true).monospacedDigit()
      } else {
        Text((design.icons && first && !timer && !compactTimes ? "✦  ":"")+text)
      }
    }.multilineTextAlignment(leading ? .leading : trailing ? .trailing : .center)
      .font(.system(size:max(8,size),weight:(style.bold ?? (big || first)) ? .bold : .regular,design:(style.serif ?? design.serif) ? .serif : .default))
      .fontWidth(compactTimes ? .condensed : .standard)
      .foregroundStyle(style.ink.map(studioColor) ?? (first && !timer && design.image==nil && design.ink.isEmpty ? accent:ink))
      .lineLimit(["note","verse","dua"].contains(k) ? 5 : 1).minimumScaleFactor(compactTimes ? 0.36:0.56)
      .frame(width:max(1,width-26),height:max(1,height),alignment:alignment)
  }
  @ViewBuilder var body:some View {
    if let canvas=design.canvas {
      StudioCanvasFace(canvas:canvas,data:content.data ?? StudioCanvasData(),phase:content.phase,photo:design.image != nil,date:date,family:size)
    } else {
      blocksBody
    }
  }
  private var blocksBody:some View {
    GeometryReader { g in
      let magnification:CGFloat=g.size.height>420 ? 1.42 : g.size.height>255 ? 1.18 : 1
      let unit=max(1,g.size.height-24)/max(1,design.blocks.map(design.weight).reduce(0,+))
      VStack(spacing:0) {
        ForEach(design.blocks,id:\.self) { k in line(k,height:unit*design.weight(k),width:g.size.width,magnification:magnification) }
      }.frame(width:g.size.width,height:g.size.height)
    }
  }
}
