import Foundation

// Düzenleyicinin saf hesabı: tutunma, sınırlama, kimlik, boy ayrımı ve geri alma (prototipteki sürükleme ile aynı).
// Ölçüler boyun referans noktalarındadır (orta 338x158).

struct StudioBox:Equatable { var x,y,w,h:Double }
struct StudioGuides:Equatable { var x:Double?, y:Double? }

enum StudioLogic {
  static let snapDistance=4.0
  static let margin=14.0

  static func box(_ e:StudioElement,_ size:String)->StudioBox {
    let c=StudioCanvas.reference(size)
    return StudioBox(x:e.x*c.w,y:e.y*c.h,w:e.w*c.w,h:e.h*c.h)
  }
  static func place(_ e:StudioElement,_ b:StudioBox,_ size:String)->StudioElement {
    let c=StudioCanvas.reference(size)
    var next=e
    next.w=r4(min(1,max(0.04,b.w/c.w)));next.h=r4(min(1,max(0.02,b.h/c.h)))
    next.x=r4(min(1-next.w,max(0,b.x/c.w)));next.y=r4(min(1-next.h,max(0,b.y/c.h)))
    return next
  }
  private static func r4(_ n:Double)->Double { (n*1e4).rounded()/1e4 }
  private static func clamp(_ v:Double,_ a:Double,_ b:Double)->Double { min(b,max(a,v)) }

  /// Tutunma çizgileri: tuvalin kenarı, ortası, kenar boşluğu ve diğer parçalar.
  static func lines(_ size:String,others:[StudioElement])->(x:[Double],y:[Double]) {
    let c=StudioCanvas.reference(size)
    var x=[0,c.w/2,c.w,margin,c.w-margin],y=[0,c.h/2,c.h,margin,c.h-margin]
    for e in others {
      let b=box(e,size)
      x+=[b.x,b.x+b.w/2,b.x+b.w];y+=[b.y,b.y+b.h/2,b.y+b.h]
    }
    return (x,y)
  }
  private static func snap(_ points:[Double],_ lines:[Double])->(shift:Double,line:Double)? {
    var best:(shift:Double,line:Double)?
    for p in points {
      for a in lines where abs(a-p)<snapDistance && (best==nil || abs(a-p)<abs(best!.shift)) { best=(a-p,a) }
    }
    return best
  }
  static func move(_ start:StudioBox,dx:Double,dy:Double,size:String,others:[StudioElement])->(box:StudioBox,guides:StudioGuides) {
    let c=StudioCanvas.reference(size),all=lines(size,others:others)
    var b=start,g=StudioGuides()
    b.x=clamp(start.x+dx,0,c.w-b.w);b.y=clamp(start.y+dy,0,c.h-b.h)
    if let s=snap([b.x,b.x+b.w/2,b.x+b.w],all.x) { b.x=clamp(b.x+s.shift,0,c.w-b.w);g.x=s.line }
    if let s=snap([b.y,b.y+b.h/2,b.y+b.h],all.y) { b.y=clamp(b.y+s.shift,0,c.h-b.h);g.y=s.line }
    return (b,g)
  }
  static func resize(_ start:StudioBox,dx:Double,dy:Double,size:String,others:[StudioElement])->(box:StudioBox,guides:StudioGuides) {
    let c=StudioCanvas.reference(size),all=lines(size,others:others)
    var b=start,g=StudioGuides()
    b.w=clamp(start.w+dx,16,c.w-b.x);b.h=clamp(start.h+dy,10,c.h-b.y)
    if let s=snap([b.x+b.w],all.x) { b.w=clamp(b.w+s.shift,16,c.w-b.x);g.x=s.line }
    if let s=snap([b.y+b.h],all.y) { b.h=clamp(b.h+s.shift,10,c.h-b.y);g.y=s.line }
    return (b,g)
  }

  /// Yeni parçanın varsayılan kutusu (prototipteki `D`).
  static func defaultBox(_ data:String)->(w:Double,h:Double) {
    let list:[String:(Double,Double)]=["timer":(110,110),"prayer":(140,34),"times":(300,46),"tracker":(210,40),
      "dhikr":(84,84),"hijri":(140,24),"date":(140,24),"verse":(290,70),"esma":(120,54),"streak":(110,28),
      "event":(120,90),"counter":(100,84),"note":(180,40),"ornament":(80,80)]
    return list[data] ?? (140,30)
  }
  /// En az örtüşen ilk boş yer.
  static func freeSpot(_ w:Double,_ h:Double,size:String,others:[StudioElement])->StudioBox {
    let c=StudioCanvas.reference(size),scale=min(1,(c.w-16)/w,(c.h-16)/h)
    var best=StudioBox(x:8,y:8,w:w*scale,h:h*scale),overlap=Double.infinity
    let boxes=others.map { box($0,size) }
    for y in stride(from:8.0,through:max(8,c.h-best.h-7),by:10) {
      for x in stride(from:8.0,through:max(8,c.w-best.w-7),by:10) {
        let area=boxes.reduce(0.0) { $0+max(0,min(x+best.w,$1.x+$1.w)-max(x,$1.x))*max(0,min(y+best.h,$1.y+$1.h)-max(y,$1.y)) }
        if area<overlap { overlap=area;best.x=x;best.y=y }
      }
    }
    return best
  }
  /// Kimlikler yenilenir (sayaçlar paylaşılmasın); aynı parça boylar arasında aynı yeni kimliği alır.
  static func renewIDs(_ canvas:StudioCanvas,_ make:()->String = { UUID().uuidString })->StudioCanvas {
    var map=[String:String](),next=canvas
    for size in StudioCanvas.sizes {
      guard let list=canvas.layouts[size] else { continue }
      next.layouts[size]=list.map { e in
        var copy=e
        let id=map[e.id] ?? make()
        map[e.id]=id;copy.id=id
        return copy
      }
    }
    return next
  }
  /// Eski tasarım tuvale çevrilmiş olarak açılır; kayıtlı olan değişmez.
  static func open(_ design:StudioDesign)->StudioDesign {
    var next=design
    if next.canvas==nil { next.canvas=StudioCanvas.migrate(design) }
    return next
  }
  /// Kayıtlı tasarımın gösterileceği boy.
  static func mainSize(_ design:StudioDesign)->String {
    let own=design.canvas?.layouts ?? [:]
    return ["medium","small","large","tall"].first { own[$0] != nil } ?? "medium"
  }
}

/// Bir tasarımın düzenleme oturumu. Her değişiklik bir geri alma adımıdır; aynı `key` art arda tek adım sayılır.
struct StudioSession {
  var draft:StudioDesign
  private(set) var baseline:StudioDesign
  private(set) var history=StudioHistory()
  var size:String { didSet { selected=nil;key=nil } }
  var selected:String?
  private var key:String?
  private var dragStart:StudioDesign?

  init(_ design:StudioDesign) {
    let opened=StudioLogic.open(design)
    draft=opened;baseline=opened
    size=StudioLogic.mainSize(opened)
  }
  var canvas:StudioCanvas { draft.canvas ?? StudioCanvas() }
  var elements:[StudioElement] { canvas.layout(size) }
  var element:StudioElement? { elements.first { $0.id==selected } }
  var dirty:Bool { draft != baseline }
  var isOwn:Bool { canvas.layouts[size] != nil }
  var canAuto:Bool { isOwn && canvas.layouts.count>1 }

  mutating func saved() { baseline=draft;key=nil }

  /// `coalesce`: yazı, renk ve kaydırıcı gibi art arda gelen değişiklikler tek adım olsun.
  mutating func change(_ coalesce:String? = nil,_ apply:(inout StudioDesign)->Void) {
    var next=draft
    apply(&next)
    guard next != draft else { return }
    if coalesce==nil || coalesce != key { history.record(draft) }
    key=coalesce
    draft=next
  }
  mutating func travel(redo:Bool) {
    let id=draft.id
    draft=history.travel(from:draft,redo:redo)
    // İlk kayıttan önceki adıma dönmek tasarımı ikinci kez oluşturmasın.
    draft.id=id
    key=nil
    if element==nil { selected=nil }
  }
  /// Etkin boyun yerleşimini değiştirir; boy henüz uyarlanmışsa kendi yerleşimi olur.
  mutating func edit(_ coalesce:String? = nil,_ apply:(inout [StudioElement])->Void) {
    let current=elements
    var list=current
    apply(&list)
    guard list != current else { return }
    let size=size
    change(coalesce) { $0.canvas?.layouts[size]=list }
  }
  mutating func update(_ id:String,_ coalesce:String? = nil,_ apply:(inout StudioElement)->Void) {
    edit(coalesce) { list in
      guard let i=list.firstIndex(where:{ $0.id==id }) else { return }
      apply(&list[i])
    }
  }
  /// Metin, tarih ve hedef parçanın bütün boylarında aynıdır.
  mutating func content(_ id:String,_ coalesce:String,_ apply:(inout StudioElement)->Void) {
    let size=size,current=elements
    change(coalesce) { design in
      guard var canvas=design.canvas else { return }
      var changed=current
      if let i=changed.firstIndex(where:{ $0.id==id }) { apply(&changed[i]) }
      if changed==current { return }
      canvas.layouts[size]=changed
      for (name,var list) in canvas.layouts where name != size {
        if let i=list.firstIndex(where:{ $0.id==id }) { apply(&list[i]);canvas.layouts[name]=list }
      }
      design.canvas=canvas
    }
  }
  @discardableResult
  mutating func add(_ data:String,text:String? = nil,date:String? = nil,id:String = UUID().uuidString)->Bool {
    guard elements.count<StudioCanvas.maxElements,let view=StudioCanvas.views[data]?.first else { return false }
    var e=StudioElement(id:id,data:data,view:view)
    e.text=text;e.date=date
    if data=="counter" { e.goal=8 }
    let box=StudioLogic.defaultBox(data)
    let placed=StudioLogic.place(e,StudioLogic.freeSpot(box.w,box.h,size:size,others:elements),size)
    edit { $0.append(placed) }
    selected=id
    return true
  }
  mutating func duplicate(id new:String = UUID().uuidString) {
    guard let e=element,elements.count<StudioCanvas.maxElements else { return }
    var box=StudioLogic.box(e,size)
    box.x+=12;box.y+=12
    var copy=StudioLogic.place(e,box,size)
    copy.id=new
    edit { $0.append(copy) }
    selected=new
  }
  mutating func remove() {
    guard let selected else { return }
    edit { $0.removeAll { $0.id==selected } }
    self.selected=nil
  }
  mutating func reorder(front:Bool) {
    guard let e=element else { return }
    edit { list in
      list.removeAll { $0.id==e.id }
      list.insert(e,at:front ? list.count : 0)
    }
  }
  /// Taşıma ya da boyutlandırma (sürüklemesiz: ok ve büyüt düğmeleri).
  mutating func nudge(dx:Double = 0,dy:Double = 0,grow:Double = 0) {
    guard let e=element else { return }
    var box=StudioLogic.box(e,size)
    let c=StudioCanvas.reference(size)
    if grow==0 { box.x=min(c.w-box.w,max(0,box.x+dx));box.y=min(c.h-box.h,max(0,box.y+dy)) }
    else {
      let factor=min(max(1+grow,16/box.w),c.w/box.w,c.h/box.h)
      box.w*=factor;box.h*=factor
    }
    let size=size
    update(e.id) { $0=StudioLogic.place($0,box,size) }
  }
  mutating func center() {
    guard let e=element else { return }
    var box=StudioLogic.box(e,size)
    box.x=(StudioCanvas.reference(size).w-box.w)/2
    let size=size
    update(e.id) { $0=StudioLogic.place($0,box,size) }
  }
  mutating func arrange(_ kind:Int) {
    let size=size
    edit { $0=StudioCanvas.arrange($0,size,kind) }
  }
  mutating func autoLayout() {
    guard canAuto else { return }
    let size=size
    change { $0.canvas?.layouts[size]=nil }
    selected=nil
  }

  /// Sürükleme boyunca taslak değişir; bırakınca tek adım yazılır.
  mutating func beginDrag() { if dragStart==nil { dragStart=draft } }
  mutating func drag(_ id:String,to box:StudioBox) {
    var list=elements
    guard dragStart != nil,let i=list.firstIndex(where:{ $0.id==id }) else { return }
    let next=StudioLogic.place(list[i],box,size)
    guard next != list[i] else { return }
    list[i]=next
    draft.canvas?.layouts[size]=list
  }
  mutating func endDrag() {
    if let dragStart,dragStart != draft { history.record(dragStart);key=nil }
    dragStart=nil
  }
}
