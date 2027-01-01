import Testing
import Foundation
@testable import Salah

@MainActor
struct StudioAITests {
  private func element(_ id:String,_ data:String,text:String? = nil)->StudioElement {
    StudioElement(id:id,data:data,view:StudioCanvas.views[data]![0],x:0.1,y:0.1,w:0.3,h:0.3,text:text)
  }
  private func base()->StudioDesign {
    var d=StudioDesign(id:"mine",name:"Benim")
    d.image="photo"
    d.canvas=StudioCanvas(bg:StudioBackground(palette:"emerald",dim:70),
      layouts:["medium":[element("c","counter",text:"Su"),element("city","city")],"small":[element("c","counter",text:"Su")]])
    return d
  }
  private func reply(_ designs:String,missing:String = "[]")->Data {
    Data("{\"success\":true,\"data\":{\"designs\":[\(designs)],\"missing\":\(missing)}}".utf8)
  }
  private let one=#"{"bg":{"palette":"night"},"layouts":{"medium":[{"id":"c","data":"counter","view":"ring","x":0,"y":0,"w":0.5,"h":0.5,"text":"Çay","goal":5},{"id":"e1","data":"hijri","view":"text","x":0,"y":0.6,"w":0.5,"h":0.2},{"data":"weather","x":0,"y":0,"w":1,"h":1}]}}"#
  private func run(_ change:Bool,policy:StudioPolicy = StudioPolicy(),send:@escaping StudioAI.Send) async throws -> StudioAI.Result {
    try await StudioAI.request(prompt:"su sayacı",base:base(),size:"medium",change:change,policy:policy,
      days:[("Kadir","2027-03-05")],today:"2027-01-01",send:send)
  }

  @Test func bodyHasNoPhotoAndOnlyTheSelectedSize() throws {
    let current=StudioAI.visible(base(),size:"medium",disabled:["city"])
    let body=StudioAI.body(prompt:"abc",size:"medium",today:"2027-01-01",days:[("Kadir","2027-03-05")],current:current)
    #expect(body["prompt"]?.stringValue=="abc" && body["size"]?.stringValue=="medium" && body["today"]?.stringValue=="2027-01-01")
    #expect(body["days"] == .array([.object(["name":"Kadir","date":"2027-03-05"])]))
    guard case .object(let sent)?=body["current"],case .object(let layouts)?=sent["layouts"],case .array(let list)?=layouts["medium"] else {
      Issue.record("current");return
    }
    #expect(Set(sent.keys)==["bg","layouts"] && layouts.count==1 && list.count==1)
    let text=String(decoding:try JSONEncoder().encode(body),as:UTF8.self)
    #expect(!text.contains("photo") && !text.contains("image"))
    #expect(StudioAI.body(prompt:"abc",size:"small",today:"",days:[],current:nil)["current"]==nil)
  }
  @Test func upcomingDaysAreLimitedAndDated() {
    let days=StudioAI.days(ReligiousCalendar(),now:Date())
    #expect(!days.isEmpty && days.count<=12)
    #expect(days.allSatisfy { $0.date>=localDateString() && !$0.name.hasPrefix("religiousDays.") })
  }
  @Test func decodeSanitizesAndRejectsBrokenReplies() throws {
    let found=try StudioAI.decode(reply(one+",{},"+one+","+one,missing:#"["weather",3]"#),size:"medium",limit:2,disabled:[])
    #expect(found.canvases.count==2 && found.missing==["weather"])
    #expect(found.canvases[0].layouts["medium"]?.count==2)
    for raw in ["{}","[]","nonsense",#"{"success":false,"data":{"designs":[]}}"#,#"{"success":true,"data":{"designs":[{}]}}"#] {
      #expect(throws:(any Error).self) { try StudioAI.decode(Data(raw.utf8),size:"medium",limit:2,disabled:[]) }
    }
    #expect(throws:(any Error).self) { try StudioAI.decode(reply(one),size:"large",limit:2,disabled:[]) }
  }
  @Test func newDesignDropsThePhotoAndOtherSizes() async throws {
    var paths=[String]()
    let result=try await run(false) { path,_ in paths.append(path);return reply(one+","+one) }
    #expect(paths==["/premium/studio/canvas"] && result.designs.count==2 && !result.change)
    let design=result.designs[0]
    #expect(design.image==nil && design.id=="mine" && design.name=="Benim")
    #expect(Array(design.canvas!.layouts.keys)==["medium"] && design.canvas!.layouts["medium"]![0].id != "c")
    #expect(result.designs[0].canvas!.layouts["medium"]![0].id != result.designs[1].canvas!.layouts["medium"]![0].id)
  }
  @Test func changeKeepsPhotoOtherSizesAndDisabledPieces() async throws {
    let result=try await run(true,policy:StudioPolicy(disabled:["city"])) { _,_ in reply(one+","+one) }
    #expect(result.change && result.designs.count==1)
    let design=result.designs[0],canvas=design.canvas!
    #expect(design.image=="photo" && canvas.bg.dim==70 && canvas.bg.palette=="night")
    #expect(canvas.layouts["medium"]!.map(\.data)==["counter","hijri","city"])
    #expect(canvas.layouts["medium"]![0].id=="c" && canvas.layouts["medium"]![1].id != "e1")
    // Eklenen parça diğer boya işlenmez; ortak alanlar işlenir, yerleşim aynı kalır.
    let small=canvas.layouts["small"]!
    #expect(small.count==1 && small[0].text=="Çay" && small[0].goal==5 && small[0].x==0.1 && small[0].view=="button")
  }
  @Test func noteTextStaysOnTheDevice() async throws {
    var design=base()
    design.canvas!.layouts["medium"]!.append(element("n","note",text:"gizli sözüm"))
    var sent=""
    let answer=#"{"bg":{"palette":"night"},"layouts":{"medium":[{"id":"n","data":"note","view":"text","x":0,"y":0,"w":0.5,"h":0.5}]}}"#
    let result=try await StudioAI.request(prompt:"zemini değiştir",base:design,size:"medium",change:true,policy:StudioPolicy(),days:[],today:"2027-01-01") { _,body in
      sent=String(decoding:try JSONEncoder().encode(body),as:UTF8.self)
      return reply(answer)
    }
    #expect(sent.contains("note") && !sent.contains("gizli"))
    #expect(result.designs[0].canvas!.layouts["medium"]!.map(\.text)==["gizli sözüm"])
  }
  @Test func applyingCanBeUndone() async throws {
    var session=StudioSession(base())
    let before=session.draft
    let result=try await run(true) { _,_ in reply(one) }
    session.change { $0=result.designs[0] }
    #expect(session.dirty)
    session.travel(redo:false)
    #expect(session.draft==before && !session.dirty)
  }
  @Test func oldServerFallsBackToRowEndpoint() async throws {
    var paths=[String]()
    let result=try await run(true) { path,body in
      paths.append(path)
      if path.hasSuffix("canvas") { throw APIError.http(status:404,body:Data()) }
      #expect(body==["prompt":"su sayacı"])
      return Data(#"{"data":{"theme":"gold","blocks":["date","timer"],"align":"center","serif":false}}"#.utf8)
    }
    #expect(paths==["/premium/studio/canvas","/premium/studio/design"])
    #expect(!result.change && result.designs.first?.canvas?.layouts["medium"]?.map(\.data)==["date","timer"])
  }
  @Test func otherErrorsDoNotFallBack() async {
    for status in [403,429,503] {
      var count=0
      await #expect(throws:APIError.self) {
        try await run(false) { _,_ in count+=1;throw APIError.http(status:status,body:Data()) }
      }
      #expect(count==1)
    }
  }
}
