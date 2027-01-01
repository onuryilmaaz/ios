import Testing
import Foundation
import SwiftUI
@testable import Salah

/// Ortak fixture (`.orkestra/studio-prototip/ref.ts` üretir; Android aynısını kullanır).
@MainActor
struct StudioCanvasTests {
  private struct Fixture:Decodable {
    struct Arrange:Decodable { let size:String,kind:Int,input,output:[StudioElement] }
    struct Layout:Decodable { let canvas:Raw,size:String,output:[StudioElement] }
    struct Sanitize:Decodable { let input:StudioJSON,output:Raw }
    struct Migrate:Decodable { let input:StudioJSON,output:Raw }
    /// Temizlemeden çözülen tuval: beklenen değer olduğu gibi okunur.
    struct Raw:Decodable {
      var v:Int,bg:StudioBackground,layouts:[String:[StudioElement]]
      var canvas:StudioCanvas { StudioCanvas(v:v,bg:bg,layouts:layouts) }
    }
    let arrange:[Arrange],layout:[Layout],sanitize:[Sanitize],migrate:[Migrate]
  }
  /// Test fixture'ında parçalar eksik alan içermez; StudioElement'in sentezlenen çözücüsü yeter.
  private func fixture() throws -> Fixture {
    let url=URL(fileURLWithPath:#filePath).deletingLastPathComponent().appending(path:"Fixtures/studio-canvas.json")
    let bundled=Bundle(for:BundleToken.self).url(forResource:"studio-canvas",withExtension:"json")
    return try JSONDecoder().decode(Fixture.self,from:Data(contentsOf:bundled ?? url))
  }
  private final class BundleToken {}

  private func same(_ a:[StudioElement],_ b:[StudioElement],_ label:String) {
    #expect(a.count==b.count,"\(label)")
    for (x,y) in zip(a,b) {
      for (m,n) in [(x.x,y.x),(x.y,y.y),(x.w,y.w),(x.h,y.h),(x.opacity ?? -1,y.opacity ?? -1)] { #expect(abs(m-n)<=0.0002,"\(label) \(x.id): \(m) \(n)") }
      var p=x,q=y
      p.x=0;p.y=0;p.w=0;p.h=0;p.opacity=nil;q.x=0;q.y=0;q.w=0;q.h=0;q.opacity=nil
      #expect(p==q,"\(label)")
    }
  }
  private func same(_ a:StudioCanvas,_ b:StudioCanvas,_ label:String) {
    #expect(a.v==b.v)
    #expect(a.bg==b.bg,"\(label)")
    #expect(Set(a.layouts.keys)==Set(b.layouts.keys),"\(label)")
    for (size,list) in b.layouts { same(a.layouts[size] ?? [],list,"\(label) \(size)") }
  }

  @Test func arrange() throws {
    let cases=try fixture().arrange
    #expect(!cases.isEmpty)
    for c in cases { same(StudioCanvas.arrange(c.input,c.size,c.kind),c.output,"arrange \(c.size) \(c.kind)") }
  }
  @Test func layout() throws {
    let cases=try fixture().layout
    #expect(!cases.isEmpty)
    for c in cases { same(c.canvas.canvas.layout(c.size),c.output,"layout \(c.canvas.layouts.keys.first ?? "") -> \(c.size)") }
  }
  @Test func sanitize() throws {
    let cases=try fixture().sanitize
    #expect(!cases.isEmpty)
    for (i,c) in cases.enumerated() { same(StudioCanvas.sanitize(c.input),c.output.canvas,"sanitize \(i)") }
  }
  @Test func migrate() throws {
    let cases=try fixture().migrate
    #expect(!cases.isEmpty)
    for (i,c) in cases.enumerated() {
      guard case .object(let input)=c.input else { Issue.record("girdi nesne değil");continue }
      var base=try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(StudioDesign())) as? [String:Any])
      for (key,value) in input { base[key]=plain(value) }
      let design=try JSONDecoder().decode(StudioDesign.self,from:JSONSerialization.data(withJSONObject:base))
      same(StudioCanvas.migrate(design),c.output.canvas,"migrate \(i)")
    }
  }
  private func plain(_ v:StudioJSON)->Any {
    switch v {
    case .null: NSNull()
    case .bool(let b): b
    case .number(let n): n==n.rounded() ? Int(n) as Any : n
    case .string(let s): s
    case .array(let a): a.map(plain)
    case .object(let o): o.mapValues(plain)
    }
  }

  @Test func oldDesignsStayAndCanvasIsPremium() throws {
    let old=StudioDesign(id:"a")
    let data=try JSONEncoder().encode(old)
    #expect(!String(decoding:data,as:UTF8.self).contains("canvas"))
    #expect(try JSONDecoder().decode(StudioDesign.self,from:data)==old)
    var json=try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
    json["canvas"]=["v":2,"new":true,"bg":"bozuk","layouts":["small":[["data":"note","x":0,"y":0,"w":1,"h":1,"future":[1]],7],"huge":[]]]
    let design=try JSONDecoder().decode(StudioDesign.self,from:JSONSerialization.data(withJSONObject:json))
    #expect(design.canvas?.layouts.keys.sorted()==["small"])
    #expect(design.canvas?.layouts["small"]?.map(\.view)==["text"])
    #expect(design.premium)
    #expect(!StudioBook().allowed(design,access:false,plusOnly:false))
    #expect(StudioBook().allowed(design,access:true))
    #expect(try JSONDecoder().decode(StudioDesign.self,from:JSONEncoder().encode(design))==design)
  }
  @Test func disabledPartsLeaveCanvas() {
    var design=StudioDesign(blocks:["city","timer"])
    design.canvas=StudioCanvas(layouts:["small":[StudioElement(id:"a",data:"city",view:"text"),StudioElement(id:"b",data:"ornament",view:"star")]])
    let next=design.removing(disabled:["city"])
    #expect(next.blocks==["timer"])
    #expect(next.canvas?.layouts["small"]?.map(\.id)==["b"])
    #expect(design.removing(disabled:[])==design)
    design.canvas?.layouts["large"]=[StudioElement(id:"c",data:"city",view:"text")]
    let dropped=design.removing(disabled:["city"])
    #expect(dropped.canvas?.layouts["large"]==nil)
    #expect(dropped.canvas?.layout("large").isEmpty==false)
  }
  @Test func daysLeft() {
    #expect(studioDaysLeft("2027-02-08",today:"2027-01-01")==38)
    #expect(studioDaysLeft("2026-12-31",today:"2027-01-01")==0)
    #expect(studioDaysLeft(nil,today:"2027-01-01")==nil)
  }

  // MARK: - Görsel döküm

  private static let templates:[(String,String,String,String,[(String,String,Double,Double,Double,Double,[String:String])])]=[
    ("01-aksam","medium","night","star",[("timer","ring",14,16,126,126,[:]),("prayer","badge",158,22,164,38,["al":"left"]),("hijri","text",158,66,164,22,["al":"left"]),("tracker","boxes",156,100,168,42,[:])]),
    ("02-zikir","small","emerald","none",[("dhikr","ring",19,12,120,112,[:]),("hijri","text",14,130,130,18,[:])]),
    ("03-ramazan","small","mihrab","mosque",[("event","big",16,14,126,98,["t":"Ramazan","dt":"2027-02-08"]),("hijri","text",18,118,122,18,[:])]),
    ("04-gunum","large","auto","mosque",[("prayer","badge",20,18,190,38,["al":"left"]),("hijri","leaf",250,18,68,76,[:]),("timer","clock",20,60,216,50,["al":"left"]),("times","line",20,122,298,52,[:]),("tracker","boxes",20,192,298,56,[:]),("verse","meaning",26,262,286,70,[:])]),
    ("05-ayet","medium","cream","rosette",[("verse","both",24,18,290,122,["f":"serif"])]),
    ("06-takvim","medium","white","none",[("hijri","leaf",18,18,104,122,[:]),("times","list",146,14,172,130,[:])]),
    ("07-su","medium","sea","none",[("counter","button",18,20,142,118,["t":"Su","hd":"8"]),("dhikr","button",178,20,142,118,[:])]),
    ("08-minimal","small","black","none",[("timer","clock",14,48,130,40,[:]),("prayer","text",14,92,130,20,[:])]),
  ]
  private func sample()->StudioCanvasData {
    var d=StudioCanvasData.sample(at:Date())
    d.verseText="Şüphesiz güçlükle beraber bir kolaylık vardır.";d.verseArabic="إِنَّ مَعَ الْعُسْرِ يُسْرًا";d.verseSource="İnşirâh 6"
    d.dua="Rabbimiz! Bize dünyada da iyilik ver, ahirette de iyilik ver ve bizi ateş azabından koru."
    d.counters=["c":3]
    return d
  }
  /// Yalnız `STUDIO_PNG_DIR` verilince diske yazar (xcodebuild: TEST_RUNNER_STUDIO_PNG_DIR).
  private func render(_ canvas:StudioCanvas,_ size:String,_ name:String,phase:String = "emerald",data:StudioCanvasData) throws {
    var design=StudioDesign();design.canvas=canvas
    let ref=StudioCanvas.reference(size)
    let content=StudioContent(phase:phase,data:data)
    let face=StudioFace(design:design,content:content,date:Date())
    let renderer=ImageRenderer(content:face.background(face.backdrop).frame(width:ref.w,height:ref.h))
    renderer.scale=3
    let image=try #require(renderer.uiImage)
    #expect(image.size==CGSize(width:ref.w,height:ref.h))
    guard let dir=ProcessInfo.processInfo.environment["STUDIO_PNG_DIR"] else { return }
    try FileManager.default.createDirectory(atPath:dir,withIntermediateDirectories:true)
    try image.pngData()?.write(to:URL(fileURLWithPath:dir).appending(path:name+".png"))
  }
  @Test func rendersRightToLeft() throws {
    let data=sample()
    let list=[("times","row",0.0,0.0,1.0,0.16),("times","list",0.0,0.18,0.5,0.4),("tracker","boxes",0.0,0.6,1.0,0.16),
      ("times","line",0.0,0.78,1.0,0.14),("prayer","badge",0.52,0.2,0.46,0.12),("timer","bar",0.52,0.36,0.46,0.16)].enumerated().map { i,p in
      StudioElement(id:"r\(i)",data:p.0,view:p.1,x:p.2,y:p.3,w:p.4,h:p.5)
    }
    let canvas=StudioCanvas(layouts:["large":list])
    for rtl in [false,true] {
      let face=StudioCanvasFace(canvas:canvas,data:data,phase:"emerald",photo:false,date:Date(),family:"large",rtl:rtl)
      let renderer=ImageRenderer(content:face.background(StudioCanvasBackdrop(canvas:canvas,phase:"emerald",image:nil)).frame(width:338,height:354))
      renderer.scale=3
      let image=try #require(renderer.uiImage)
      guard let dir=ProcessInfo.processInfo.environment["STUDIO_PNG_DIR"] else { continue }
      try image.pngData()?.write(to:URL(fileURLWithPath:dir).appending(path:rtl ? "rtl-on.png" : "rtl-off.png"))
    }
  }
  @Test func rendersEveryViewAndTemplate() throws {
    WL.languageOverride=Localizer.shared.language.rawValue
    defer { WL.languageOverride=nil }
    let data=sample()
    // Her parçanın her görünümü, açık ve koyu zeminde: sayfa başına en çok 8 kutu.
    for (piece,views) in StudioCanvas.views.sorted(by:{ $0.key<$1.key }) {
      for palette in ["emerald","cream"] {
        let list=views.enumerated().map { i,view in
          var e=StudioElement(id:i==0 ? "c" : "v\(i)",data:piece,view:view,x:Double(i%2)*0.5+0.02,y:Double(i/2)*0.33+0.02,w:0.46,h:0.29)
          if piece=="event" { e.date="2027-02-08" }
          if piece=="counter" { e.goal=8;e.text="Su" }
          if piece=="note" { e.text="Sabır ve namazla yardım dileyin" }
          return e
        }
        let canvas=StudioCanvas(bg:StudioBackground(palette:palette),layouts:["large":list])
        try render(canvas,"large","piece-\(piece)-\(palette)",data:data)
      }
    }
    for (name,size,palette,pattern,parts) in Self.templates {
      let ref=StudioCanvas.reference(size)
      let list=parts.enumerated().map { i,p in
        var e=StudioElement(id:p.0=="counter" ? "c" : "t\(i)",data:p.0,view:p.1,x:p.2/ref.w,y:p.3/ref.h,w:p.4/ref.w,h:p.5/ref.h)
        e.align=p.6["al"];e.font=p.6["f"];e.text=p.6["t"];e.date=p.6["dt"];e.goal=p.6["hd"].flatMap { Int($0) }
        return e
      }
      // Her şablon kendi zemininde, koyu ve açık zeminde.
      for (suffix,back) in [("",palette),("-dark","emerald"),("-light","cream")] {
        let canvas=StudioCanvas(bg:StudioBackground(palette:back,pattern:pattern),layouts:[size:list])
        try render(canvas,size,"tpl-\(name)\(suffix)",phase:"night",data:data)
      }
      // Kendi boyu dışındaki boylara uyarlama.
      for other in StudioCanvas.sizes where other != size {
        try render(StudioCanvas(bg:StudioBackground(palette:palette,pattern:pattern),layouts:[size:list]),other,"adapt-\(name)-\(other)",phase:"night",data:data)
      }
    }
    try render(StudioCanvas(layouts:["medium":[StudioElement(data:"verse",view:"both",x:0,y:0,w:1,h:1)]]),"medium","empty",data:StudioCanvasData())
  }
}
