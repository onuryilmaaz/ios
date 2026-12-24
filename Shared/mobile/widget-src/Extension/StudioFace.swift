import SwiftUI
import WidgetKit

let studioKeys = ["prayer","timer","times","tracker","date","hijri","city","verse","dua","esma","dhikr","streak","reading","goals","ramadan","note"]
let studioNames = Dictionary(uniqueKeysWithValues:zip(studioKeys,["Vakit","Geri sayım","Beş vakit","Namaz takibi","Tarih","Hicri tarih","Konum","Ayet","Dua","Esma","Zikir","Seri","Son okuma","Günlük hedef","Ramazan","Not"]))
let studioThemes = ["emerald","cream","night","sunset","gold","blue","rose","mint","black","auto"]
let studioTitles = ["Zümrüt","Kum","Gece","Gün batımı","Salah Plus","Boğaz","Gül","Nane","AMOLED","Vakte göre"]
let studioPalette = ["176657 073832","FFFAEB EBD8B7","34406D 0C1732","AC4A36 4B2045","19564B 032A29","106DA0 0B244A","FFE1E7 E7B5C2","DAF9EA A8E1CB","000000 000000","E9BB75 133E62"]
func studioColor(_ hex:String) -> Color {
  let n = Int(hex, radix:16) ?? 0
  return Color(red:Double(n>>16)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255)
}
func studioGradient(_ key:String) -> LinearGradient {
  let pair=studioPalette[studioThemes.firstIndex(of:key) ?? 0]
  return LinearGradient(colors:pair.split(separator:" ").map { studioColor(String($0)) },startPoint:.topLeading,endPoint:.bottomTrailing)
}
struct StudioDesign: Codable,Equatable,Identifiable {
  var id="", name="Benim günüm", theme="emerald"
  var blocks=["prayer","timer","times"]
  var align="center", serif=false, plus=false
  var image:String?
  var note="", scale=100, opacity=45, icons=true, ink="", source="", size=1
  var premium:Bool {
    plus || !studioThemes.prefix(3).contains(theme) || image != nil || serif || scale != 100 || align != "center" || !ink.isEmpty || !icons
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
    StudioDesign(name:name ?? "Benim günüm",theme:theme,blocks:blocks,align:align,serif:serif,plus:plus ?? false,image:image,source:id ?? "")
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
  func allowed(_ d:StudioDesign,access:Bool) -> Bool {
    access || (!d.premium && (items.isEmpty || items.contains { $0.id == d.id }))
  }
}
struct StudioContent {
  var text:[String:String]=[:]
  var end:Date?
  var phase="emerald"
  static var sample:StudioContent {
    StudioContent(text:["prayer":"İkindi vaktine · 16:42","timer":"01:24:36","times":"05:12   13:08   16:42   19:31   21:00",
      "tracker":"● S   ● Ö   ○ İ   ○ A   ○ Y    2/5","city":"İstanbul","date":"12 Mayıs Pazartesi","hijri":"15 Recep",
      "reading":"Bakara · 35. ayet","goals":"Bugün 3 vakit kaldı","streak":"12 günlük seri","esma":"Er-Rahmân","verse":"Günün ayeti","dua":"Günün duası","dhikr":"Bugün 33 zikir","ramadan":"İftar · 19:31"])
  }
}
struct StudioFace:View {
  let design:StudioDesign
  let content:StudioContent
  let date:Date
  private var key:String { design.theme=="auto" ? content.phase : design.theme }
  private var light:Bool { ["cream","mint","rose"].contains(key) && design.image==nil }
  private var ink:Color { studioColor(design.ink.isEmpty ? (light ? "15382F":"FFFAE9") : design.ink) }
  private var accent:Color { studioColor(light ? "805825":"FFDA87") }
  private var alignment:Alignment { design.align=="left" ? .leading : design.align=="right" ? .trailing : .center }
  var backdrop:some View {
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
  private func weight(_ k:String) -> CGFloat { k=="timer" ? 1.65 : ["verse","dua"].contains(k) ? 1.8 : 1 }
  @ViewBuilder private func line(_ k:String, height:CGFloat,width:CGFloat) -> some View {
    let timer=k=="timer"
    let first=design.blocks.first==k
    let big=timer || design.blocks.count==1
    let size=min(height*0.68,(timer ? min(42,width/5.8) : big ? 24:16)*CGFloat(design.scale)/100)
    let text=k=="note" ? design.note : content.text[k] ?? ((studioNames[k] ?? "")+" · —")
    Group {
      if timer,let end=content.end,end>date {
        Text(timerInterval:date...end,countsDown:true).monospacedDigit()
      } else {
        Text((design.icons && first && !timer ? "✦  ":"")+text)
      }
    }.multilineTextAlignment(design.align=="left" ? .leading : design.align=="right" ? .trailing : .center)
      .font(.system(size:max(8,size),weight:big || first ? .bold : .regular,design:design.serif ? .serif : .default))
      .foregroundStyle(first && !timer && design.image==nil ? accent:ink)
      .lineLimit(["note","verse","dua"].contains(k) ? 5 : 1).minimumScaleFactor(0.56)
      .frame(width:max(1,width-26),height:max(1,height),alignment:alignment)
  }
  var body:some View {
    GeometryReader { g in
      let unit=max(1,g.size.height-24)/max(1,design.blocks.map(weight).reduce(0,+))
      VStack(spacing:0) {
        ForEach(design.blocks,id:\.self) { k in line(k,height:unit*weight(k),width:g.size.width) }
      }.frame(width:g.size.width,height:g.size.height)
    }
  }
}
