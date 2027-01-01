import SwiftUI

/// Parça adları, simgeleri, ekleme kategorileri ve hazır tasarımlar.
enum StudioPieces {
  static func name(_ data:String)->String {
    ["event","counter","ornament"].contains(data) ? t("studio."+data) : studioText(data)
  }
  static let icons=["prayer":"sunny-outline","timer":"timer-outline","times":"time-outline",
    "tracker":"checkmark-circle-outline","date":"calendar-outline","hijri":"moon-outline",
    "city":"location-outline","verse":"book-outline","dua":"heart-outline","esma":"star-outline",
    "dhikr":"radio-button-on-outline","streak":"flame-outline","reading":"bookmark-outline",
    "goals":"flag-outline","ramadan":"partly-sunny-outline","note":"create-outline",
    "event":"hourglass-outline","counter":"add-circle-outline","ornament":"sparkles"]
  static var groups:[(title:String,items:[String])] {
    [(t("studio.groupPrayer"),["prayer","timer","times","tracker","ramadan","event"]),
     (t("studio.groupInspire"),["verse","dua","esma","dhikr","streak","reading","goals","counter"]),
     (t("studio.groupPersonal"),["date","hijri","city","note","ornament"])]
  }
  static func view(_ view:String)->String {
    t("studio."+(view=="line" ? "vLine" : "v"+view.prefix(1).uppercased()+view.dropFirst()))
  }
  /// `ornament` içindeki `line` görünümü gün çizgisinden ayrı adlanır.
  static func view(_ view:String,of data:String)->String {
    data=="ornament" && view=="line" ? t("studio.vRule") : self.view(view)
  }
  static func palette(_ key:String)->String {
    switch key {
    case "gold": t("studio.gold")
    case "black": "AMOLED"
    case "auto": t("studio.autoColors")
    case "dawn": t("studio.dawn")
    case "mihrab": t("studio.mihrab")
    case "white": t("studio.white")
    case "sea": t("studio.sea")
    default: studioText(key)
    }
  }
  /// Önümüzdeki 1 Ramazan ("yyyy-MM-dd"); gün sayacının varsayılanı.
  static func nextRamadan(_ now:Date = Date())->String {
    let calendar=ReligiousCalendarService.cached(),today=calendar.hijri(now)
    return localDateString(calendar.date(year:today.month<9 ? today.year : today.year+1,month:9,day:1))
  }

  /// Bir parçanın küçük gerçek önizlemesi (ekleme listesi ve görünüm seçimi).
  static func sample(_ element:StudioElement)->StudioDesign {
    let round=["ring","leaf","big","day","button","star","crescent","circle","mosque"].contains(element.view)
    var e=element
    e.x=round ? 0.21 : 0.06;w(&e,round)
    var design=StudioDesign(id:"preview")
    design.canvas=StudioCanvas(bg:StudioBackground(),layouts:["small":[e]])
    return design
  }
  private static func w(_ e:inout StudioElement,_ round:Bool) {
    let tall=e.view=="list",text=e.data=="verse" || e.data=="dua"
    e.w=round ? 0.58 : 0.88
    e.h=tall ? 0.9 : round ? 0.86 : text ? 0.72 : 0.42
    e.y=(1-e.h)/2
  }

  static func templates(_ policy:StudioPolicy)->[(name:String,design:StudioDesign)] {
    func el(_ data:String,_ view:String,_ x:Double,_ y:Double,_ w:Double,_ h:Double,align:String? = nil,font:String? = nil,
            text:String? = nil,date:String? = nil,goal:Int? = nil)->StudioElement {
      StudioElement(id:data,data:data,view:view,x:x,y:y,w:w,h:h,font:font,align:align,text:text,date:date,goal:goal)
    }
    func make(_ name:String,_ size:String,_ palette:String,_ pattern:String,_ list:[StudioElement])->(String,StudioDesign) {
      var design=StudioDesign(name:name,theme:palette)
      design.canvas=StudioCanvas(bg:StudioBackground(palette:palette,pattern:pattern),
        layouts:[size:list.map { StudioLogic.place($0,StudioBox(x:$0.x,y:$0.y,w:$0.w,h:$0.h),size) }])
      return (name,design)
    }
    let built=[
      make(t("studio.tplEvening"),"medium","night","star",[el("timer","ring",14,16,126,126),el("prayer","badge",158,22,164,38,align:"left"),
        el("hijri","text",158,66,164,22,align:"left"),el("tracker","boxes",156,100,168,42)]),
      make(studioText("dhikr"),"small","emerald","none",[el("dhikr","ring",19,12,120,112),el("hijri","text",14,130,130,18)]),
      make(studioText("ramadan"),"small","mihrab","mosque",[el("event","big",16,14,126,98,text:studioText("ramadan"),date:nextRamadan()),
        el("hijri","text",18,118,122,18)]),
      make(studioText("myDay"),"large","auto","mosque",[el("prayer","badge",20,18,190,38,align:"left"),el("hijri","leaf",250,18,68,76),
        el("timer","clock",20,60,216,50,align:"left"),el("times","line",20,122,298,52),el("tracker","boxes",20,192,298,56),
        el("verse","meaning",26,262,286,70)]),
      make(studioText("verse"),"medium","cream","rosette",[el("verse","both",24,18,290,122,font:"serif")]),
      make(t("studio.tplCalendar"),"medium","white","none",[el("hijri","leaf",18,18,104,122),el("times","list",146,14,172,130)]),
      make(t("studio.tplWater"),"medium","sea","none",[el("counter","button",18,20,142,118,text:t("studio.water"),goal:8),
        el("dhikr","button",178,20,142,118)]),
      make(t("studio.tplMinimal"),"small","black","none",[el("timer","clock",14,48,130,40),el("prayer","text",14,92,130,20)]),
    ]
    let panel=policy.templates.map { template->(String,StudioDesign) in
      var design=template.design
      design.blocks.removeAll { policy.disabled.contains($0) }
      return (design.name,StudioLogic.open(design))
    }
    return (panel+built).compactMap { name,design in
      let clean=design.removing(disabled:policy.disabled)
      guard clean.canvas?.layouts.values.contains(where:{ $0.contains { $0.data != "ornament" } })==true else { return nil }
      return (name,clean)
    }
  }
}
