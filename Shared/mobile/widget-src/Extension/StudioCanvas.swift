import Foundation

// Studio 2 tuval modeli ve hesabı. Referans: .orkestra/studio-prototip/ref.ts (Android aynısını taşır).
// Uygulama ve widget ortak derler; yalnız Foundation'a bağlıdır.

struct StudioElement: Codable,Equatable {
  var id="", data="", view=""
  var x=0.0, y=0.0, w=0.5, h=0.5
  var color:String?, font:String?
  var bold:Bool?
  var align:String?
  var opacity:Double?
  var text:String?, date:String?
  var goal:Int?
}
struct StudioBackground: Codable,Equatable {
  var palette="emerald"
  var top:String?, bottom:String?
  var pattern="none"
  var dim=45
}
/// Dışarıdan gelen tarif: eksik, bilinmeyen ya da yanlış türde alan çözmeyi bozmaz.
enum StudioJSON: Decodable {
  case null, bool(Bool), number(Double), string(String), array([StudioJSON]), object([String:StudioJSON])
  init(from decoder:Decoder) throws {
    let c=try decoder.singleValueContainer()
    if c.decodeNil() { self = .null }
    else if let v=try? c.decode(Bool.self) { self = .bool(v) }
    else if let v=try? c.decode(Double.self) { self = .number(v) }
    else if let v=try? c.decode(String.self) { self = .string(v) }
    else if let v=try? c.decode([StudioJSON].self) { self = .array(v) }
    else { self = .object(try c.decode([String:StudioJSON].self)) }
  }
  subscript(_ key:String)->StudioJSON? { if case .object(let o)=self { o[key] } else { nil } }
  var string:String? { if case .string(let v)=self { v } else { nil } }
  var number:Double? { if case .number(let v)=self,v.isFinite { v } else { nil } }
  var integer:Double? { number.flatMap { $0==$0.rounded() ? $0 : nil } }
  var bool:Bool? { if case .bool(let v)=self { v } else { nil } }
}

struct StudioCanvas: Encodable,Equatable {
  var v=2
  var bg=StudioBackground()
  var layouts:[String:[StudioElement]]=[:]

  static let sizes=["small","medium","large","tall"]
  static func reference(_ size:String)->(w:Double,h:Double) {
    switch size {
    case "small": (158,158)
    case "medium": (338,158)
    case "large": (338,354)
    default: (338,550)
    }
  }
  static let views:[String:[String]]=[
    "timer":["ring","clock","bar","text"],"prayer":["badge","text","time"],"times":["row","list","line","text"],
    "tracker":["boxes","ring","text"],"dhikr":["button","ring","text"],"hijri":["text","leaf","day"],"date":["text","leaf","day"],
    "verse":["meaning","arabic","both"],"dua":["text"],"esma":["arabic","text"],"streak":["text","big"],"city":["text"],"reading":["text"],
    "goals":["text"],"ramadan":["text"],"event":["big","ring","text"],"counter":["button","ring","bar"],"note":["text"],
    "ornament":["star","mosque","crescent","circle","box","line"],
  ]
  static let fonts=["sans","rounded","serif","mono","naskh","kufi"]
  static let palettes=["emerald","cream","night","sunset","gold","blue","rose","mint","black","auto","dawn","mihrab","white","sea"]
  static let patterns=["none","star","rosette","mosque"]
  static let maxElements=14
}

// MARK: - Temizleme

private func r4(_ n:Double)->Double { (n*1e4).rounded()/1e4 }
private func clamp(_ v:Double,_ a:Double,_ b:Double)->Double { min(b,max(a,v)) }
private func isHex(_ s:String?)->Bool { s.map { $0.utf8.count==6 && $0.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) } } ?? false }
private func isDay(_ s:String)->Bool {
  let b=Array(s.utf8)
  return b.count==10 && b.enumerated().allSatisfy { i,c in i==4 || i==7 ? c==45 : (48...57).contains(c) }
}

extension StudioCanvas: Decodable {
  init(from decoder:Decoder) throws { self=StudioCanvas.sanitize(try StudioJSON(from:decoder)) }
}
extension StudioCanvas {
  /// Dışarıdan gelen (yapay zekâ, panel, eski sürüm) tarifi güvenli hale getirir. Bilinmeyen parça atılır.
  static func sanitize(_ d:StudioJSON)->StudioCanvas {
    let bg=d["bg"]
    var layouts:[String:[StudioElement]]=[:]
    for size in sizes {
      guard case .array(let raw)?=d["layouts"]?[size] else { continue }
      var ids=Set<String>(),out:[StudioElement]=[]
      for e in raw {
        if out.count==maxElements { break }
        guard let data=e["data"]?.string,let views=views[data],
              let x=e["x"]?.number,let y=e["y"]?.number,let rw=e["w"]?.number,let rh=e["h"]?.number else { continue }
        let w=clamp(rw,0.04,1),h=clamp(rh,0.02,1)
        var id="e\(out.count+1)-\(size)"
        if let own=e["id"]?.string,!own.isEmpty,!ids.contains(own) { id=String(own.prefix(40)) }
        var o=StudioElement(id:id,data:data,view:e["view"]?.string.flatMap { views.contains($0) ? $0 : nil } ?? views[0],
          x:r4(clamp(x,0,1-w)),y:r4(clamp(y,0,1-h)),w:r4(w),h:r4(h))
        if let c=e["color"]?.string,c=="accent" || c=="ink" || isHex(c) { o.color=c }
        if let f=e["font"]?.string,fonts.contains(f) { o.font=f }
        if e["bold"]?.bool==true { o.bold=true }
        if let a=e["align"]?.string,["left","center","right"].contains(a) { o.align=a }
        if let n=e["opacity"]?.number { o.opacity=r4(clamp(n,0.1,1)) }
        if let t=e["text"]?.string,["note","event","counter"].contains(data) { o.text=String(t.prefix(80)) }
        if data=="event",let day=e["date"]?.string,isDay(day) { o.date=day }
        if data=="counter" { o.goal=e["goal"]?.integer.map { Int(clamp($0,1,999)) } ?? 8 }
        ids.insert(o.id);out.append(o)
      }
      layouts[size]=out
    }
    var back=StudioBackground()
    if let p=bg?["palette"]?.string,palettes.contains(p) { back.palette=p }
    let top=bg?["top"]?.string,bottom=bg?["bottom"]?.string
    if isHex(top) && isHex(bottom) { back.top=top;back.bottom=bottom }
    if let p=bg?["pattern"]?.string,patterns.contains(p) { back.pattern=p }
    if let n=bg?["dim"]?.integer { back.dim=Int(clamp(n,0,90)) }
    return StudioCanvas(bg:back,layouts:layouts)
  }

  // MARK: - Yerleşim

  private static let weights:[String:Double]=["ring":2.4,"leaf":2.2,"big":2,"day":1.9,"list":3,"button":1.6,"clock":1.3,"boxes":1.3,"line":1.3,"row":1.2,"meaning":1.7,"both":2.6,"arabic":1.6,"bar":1]
  static func weight(_ e:StudioElement)->Double { e.data=="dua" ? 1.7 : weights[e.view] ?? 0.65 }

  /// Kutuları (px) alt alta, ağırlığa göre dizer.
  private static func stack(_ list:inout [StudioElement],_ indices:[Int],_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ c:(w:Double,h:Double),_ align:String? = nil) {
    let total=indices.reduce(0.0) { $0+weight(list[$1]) },gap=7.0
    var top=y
    for i in indices {
      let k=((h-gap*Double(indices.count-1))*weight(list[i]))/total
      list[i].x=r4(x/c.w);list[i].y=r4(top/c.h);list[i].w=r4(w/c.w);list[i].h=r4(k/c.h)
      if let align { list[i].align=align }
      top+=k+gap
    }
  }
  /// kind 0: alt alta; 1: öne çıkan parça üstte (orta boyda solda); 2: altta (sağda). Öğe sırası korunur.
  static func arrange(_ src:[StudioElement],_ size:String,_ kind:Int)->[StudioElement] {
    var list=src
    let c=reference(size),X=c.w,Y=c.h,p=14.0
    if list.count<2 || kind==0 { stack(&list,Array(list.indices),p,p,X-2*p,Y-2*p,c);return list }
    // En ağır parça; eşitlikte ilk gelen.
    var hero=0
    for i in list.indices where weight(list[i])>weight(list[hero]) { hero=i }
    let rest=list.indices.filter { $0 != hero }
    func put(_ x:Double,_ y:Double,_ w:Double,_ h:Double) {
      list[hero].x=r4(x/X);list[hero].y=r4(y/Y);list[hero].w=r4(w/X);list[hero].h=r4(h/Y)
    }
    if size != "medium" {
      let h=(Y-2*p)*(size=="small" ? 0.62 : 0.44),R=Y-2*p-h-7
      if kind==1 { put(p,p,X-2*p,h);stack(&list,rest,p,p+h+7,X-2*p,R,c) }
      else { stack(&list,rest,p,p,X-2*p,R,c);put(p,Y-p-h,X-2*p,h) }
    } else {
      let w=130.0,left=kind==1
      put(left ? p : X-p-w,p,w,Y-2*p)
      stack(&list,rest,left ? p+w+14 : p,p+4,X-2*p-w-14,Y-2*p-8,c,"left")
    }
    return list
  }
  /// İstenen boyun yerleşimi. Yoksa en yakın boydan uyarlanır (kaydedilmez, çizim anında hesaplanır).
  func layout(_ size:String)->[StudioElement] {
    if let own=layouts[size] { return own }
    let order=["small":["medium","large","tall"],"medium":["large","small","tall"],"large":["tall","medium","small"],"tall":["large","medium","small"]]
    guard let from=order[size]?.first(where:{ layouts[$0] != nil }),let src=layouts[from] else { return [] }
    if size=="small" && src.count>3 {
      let pick=Array(src.filter { !["times","verse","dua","ornament"].contains($0.data) }.prefix(3))
      return Self.arrange(pick.isEmpty ? Array(src.prefix(3)) : pick,size,1)
    }
    // Kesirli kutular tuvale göre esner; küçükten büyüğe geçişte yeniden dizilir.
    return from=="small" ? Self.arrange(src,size,1) : src
  }
}

/// `date` ("yyyy-MM-dd") gününe kalan gün; `today` vakit şehrinin günü. Geçtiyse 0, tarih yoksa nil.
func studioDaysLeft(_ date:String?,today:String)->Int? {
  func day(_ s:String)->Date? {
    let p=s.split(separator:"-").compactMap { Int($0) }
    guard p.count==3 else { return nil }
    var c=Calendar(identifier:.gregorian)
    c.timeZone=TimeZone(secondsFromGMT:0)!
    return c.date(from:DateComponents(year:p[0],month:p[1],day:p[2]))
  }
  guard let date,let to=day(date),let from=day(today) else { return nil }
  return max(0,Int((to.timeIntervalSince(from)/86400).rounded()))
}

/// Tuvalin çizildiği yapılandırılmış veri. Boş alan "veri yok" demektir.
struct StudioCanvasData {
  var zone=TimeZone.current
  /// Vakit şehrinin günü ("yyyy-MM-dd") ve çizim anındaki saati (gece yarısından dakika).
  var today=""
  var minutes=0
  /// Sıradaki vakit (kanonik Türkçe ad, ikon anahtarı, "HH:mm") ve sayacın hedefi.
  var next:String?
  /// Vakit penceresinin cümlesi ("İkindi vaktine"); sayaç çubuğu ve yazısı.
  var title:String?
  var nextKey="ogle"
  var nextTime=""
  var start:Date?
  var target:Date?
  /// imsak, güneş, öğle, ikindi, akşam, yatsı ("HH:mm").
  var times:[String]=[]
  var done=[false,false,false,false,false]
  /// Widget'ta işaretlenebilen namazlar (vakti girmiş, kılınmamış); uygulama önizlemesinde boş.
  var markable:[Bool]=[]
  var dhikrToday=0
  /// Gün, ay adı, yıl.
  var hijri:[String]?
  var hijriText:String?
  var verseText:String?, verseArabic:String?, verseSource:String?
  var dua:String?
  var esmaName:String?, esmaArabic:String?
  var city:String?, streak:String?, streakCount:String?, reading:String?, ramadan:String?
  /// Sayaç parçalarının bugünkü değeri (parça kimliği -> sayı).
  var counters:[String:Int]=[:]

  func progress(at date:Date)->Double {
    guard let start,let target,target>start else { return 0 }
    return min(1,max(0,date.timeIntervalSince(start)/target.timeIntervalSince(start)))
  }
}

extension StudioCanvas {
  /// v1 tasarım (satırlar) -> tuval. Yazı ölçeği kutu yüksekliğine çevrilir.
  static func migrate(_ d:StudioDesign)->StudioCanvas {
    let view=["timer":"clock","times":"row","tracker":"text","prayer":"text","dhikr":"text","verse":"meaning","esma":"text"]
    func w1(_ k:String)->Double { (k=="timer" ? 1.65 : ["verse","dua"].contains(k) ? 1.8 : 1)*clamp(Double(d.style(k).space),60,180)/100 }
    var layouts:[String:[StudioElement]]=[:]
    for size in sizes {
      let c=reference(size),total=d.blocks.reduce(0.0) { $0+w1($1) }
      var top=12.0
      layouts[size]=d.blocks.enumerated().map { i,k in
        let s=d.style(k),full=((c.h-24)*w1(k))/total,h=full*min(1,Double(s.scale ?? d.scale)/100),y=top+(full-h)/2
        top+=full
        var e=StudioElement(id:k,data:k,view:view[k] ?? "text",x:r4(13/c.w),y:r4(y/c.h),w:r4((c.w-26)/c.w),h:r4(h/c.h))
        e.align=s.align ?? d.align
        let ink=s.ink.flatMap { $0.isEmpty ? nil : $0 } ?? d.ink
        if !ink.isEmpty { e.color=ink } else if i==0 && k != "timer" && d.image==nil { e.color="accent" }
        if s.serif ?? d.serif { e.font="serif" }
        if s.bold ?? (i==0 || k=="timer" || d.blocks.count==1) { e.bold=true }
        if k=="note" { e.text=d.note }
        return e
      }
    }
    return StudioCanvas(bg:StudioBackground(palette:d.theme,pattern:d.image != nil || d.theme=="black" ? "none" : "rosette",dim:d.opacity),layouts:layouts)
  }
}

extension StudioDesign {
  /// Panelin kapattığı parçalar satırlardan ve tuvalden süzülür (süslemeye dokunulmaz).
  func removing(disabled:[String])->Self {
    var next=self
    next.blocks.removeAll { disabled.contains($0) }
    // Süzme bir boyu tamamen boşaltırsa o boy düşer; `layout` başka boydan uyarlar.
    next.canvas?.layouts=(canvas?.layouts ?? [:]).compactMapValues { list in
      let kept=list.filter { !disabled.contains($0.data) }
      return kept.isEmpty && !list.isEmpty ? nil : kept
    }
    return next
  }
}
