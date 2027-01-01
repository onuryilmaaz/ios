import Testing
import Foundation
@testable import Salah

@MainActor
struct StudioEditorTests {
  private func design(_ layouts:[String:[StudioElement]])->StudioDesign {
    var d=StudioDesign(id:"d",name:"D")
    d.canvas=StudioCanvas(layouts:layouts)
    return d
  }
  private func element(_ id:String,_ data:String,x:Double = 0.1,y:Double = 0.1,w:Double = 0.3,h:Double = 0.3)->StudioElement {
    StudioElement(id:id,data:data,view:StudioCanvas.views[data]![0],x:x,y:y,w:w,h:h)
  }

  @Test func moveSnapsToEdgesCentreAndStaysInside() {
    let start=StudioBox(x:40,y:40,w:60,h:30)
    let centre=StudioLogic.move(start,dx:97,dy:0,size:"medium",others:[])
    #expect(centre.box.x==139 && centre.guides.x==169)
    let out=StudioLogic.move(start,dx:900,dy:-900,size:"medium",others:[])
    #expect(out.box.x==278 && out.box.y==0)
    let other=element("o","hijri",x:200.0/338,y:100.0/158,w:0.2,h:0.2)
    let near=StudioLogic.move(start,dx:158,dy:0,size:"medium",others:[other])
    #expect(abs(near.box.x-200)<0.1)
  }
  @Test func resizeHasMinimumAndStaysInside() {
    let start=StudioBox(x:20,y:20,w:60,h:30)
    let small=StudioLogic.resize(start,dx:-900,dy:-900,size:"small",others:[]).box
    #expect(small.w==16 && small.h==10)
    let big=StudioLogic.resize(start,dx:900,dy:900,size:"small",others:[]).box
    #expect(big.x+big.w<=158 && big.y+big.h<=158)
  }
  @Test func legacyDesignIsNotChangedUntilSaved() {
    let old=StudioDesign(id:"old",name:"Eski",blocks:["timer","times"],note:"not")
    let session=StudioSession(old)
    #expect(old.canvas==nil)
    #expect(session.draft.canvas != nil && session.draft.blocks==old.blocks && session.draft.note=="not")
    #expect(!session.dirty)
  }
  @Test func adaptedSizeBecomesOwnOnFirstChangeAndCanReturn() {
    var session=StudioSession(design(["medium":[element("a","timer"),element("b","hijri",x:0.5)]]))
    session.size="large"
    #expect(!session.isOwn && session.elements.map(\.id)==["a","b"])
    session.selected="a"
    session.nudge(dx:4)
    #expect(session.isOwn && session.canAuto)
    #expect(session.elements.map(\.id)==["a","b"])
    #expect(session.canvas.layouts["medium"]?[0].x==0.1)
    session.autoLayout()
    #expect(!session.isOwn)
  }
  @Test func dragIsOneUndoStepAndTypingCoalesces() {
    var session=StudioSession(design(["medium":[element("a","note")]]))
    let first=session.draft
    session.beginDrag()
    for x in [50.0,60,70] { session.drag("a",to:StudioBox(x:x,y:20,w:100,h:40)) }
    session.endDrag()
    #expect(session.history.past.count==1)
    session.travel(redo:false)
    #expect(session.draft==first)
    session.travel(redo:true)
    for text in ["a","ab","abc"] { session.content("a","text") { $0.text=text } }
    #expect(session.history.past.count==2)
  }
  @Test func contentIsSharedAcrossSizes() {
    var session=StudioSession(design(["medium":[element("a","counter")],"small":[element("a","counter")]]))
    session.content("a","goal") { $0.goal=20 }
    #expect(session.canvas.layouts.values.allSatisfy { $0[0].goal==20 })
  }
  @Test func newPiecesAreUniqueAndLimited() {
    var session=StudioSession(design([:]))
    #expect(session.elements.isEmpty)
    for _ in 0..<StudioCanvas.maxElements { let added=session.add("counter");#expect(added) }
    let extra=session.add("counter")
    #expect(!extra)
    #expect(Set(session.elements.map(\.id)).count==14)
    for e in session.elements { #expect(e.x>=0 && e.x+e.w<=1.0001 && e.y+e.h<=1.0001) }
  }
  @Test func renewedIDsMatchAcrossSizesAndDifferBetweenCopies() {
    let canvas=StudioCanvas(layouts:["medium":[element("a","counter"),element("b","dhikr")],"small":[element("a","counter")]])
    let one=StudioLogic.renewIDs(canvas),two=StudioLogic.renewIDs(canvas)
    #expect(one.layouts["small"]?[0].id==one.layouts["medium"]?[0].id)
    #expect(one.layouts["medium"]?[0].id != "a")
    #expect(one.layouts["medium"]?[0].id != two.layouts["medium"]?[0].id)
  }
  @Test func disabledPiecesAreHiddenFromTemplates() {
    let policy=StudioPolicy(disabled:["timer","counter"])
    let list=StudioPieces.templates(policy)
    #expect(!list.isEmpty)
    #expect(list.allSatisfy { $0.design.canvas!.layouts.values.joined().allSatisfy { !policy.disabled.contains($0.data) } })
    #expect(StudioPieces.templates(StudioPolicy()).count==8)
  }
  @Test func warnsAboutTinyAndCutText() {
    var data=StudioCanvasData.sample(at:Date())
    data.verseText=String(repeating:"uzun bir ayet meali ",count:30)
    let tight=element("v","verse",w:0.3,h:0.15)
    #expect(studioCanvasWarnings([tight],size:"small",data:data,at:Date()).cut)
    let roomy=element("h","hijri",x:0,y:0,w:0.9,h:0.3)
    let fine=studioCanvasWarnings([roomy],size:"medium",data:data,at:Date())
    #expect(!fine.cut && !fine.tiny)
    #expect(studioCanvasWarnings([element("t","hijri",w:0.06,h:0.05)],size:"small",data:data,at:Date()).tiny)
  }
  @Test func longestTextsComeFromDailyPool() {
    let name="studio.editor.tests"
    let defaults=UserDefaults(suiteName:name)!
    defer { defaults.removePersistentDomain(forName:name) }
    defaults.set(Data(#"{"days":[{"verse":{"text":"kısa","source":"1"}},{"verse":{"text":"daha uzun metin","source":"2"},"dua":{"text":"dua"}}]}"#.utf8),forKey:"salah_daily_reading")
    let data=studioLongestTexts(defaults)
    #expect(data.verseText=="daha uzun metin" && data.verseSource=="2" && data.dua=="dua")
  }
  @Test func addedTextsExistInEveryLanguage() {
    defer { Localizer.shared.setPreference(.system) }
    for language in AppLanguage.allCases {
      Localizer.shared.setPreference(.fixed(language))
      for data in ["event","counter","ornament"] { #expect(!StudioPieces.name(data).hasPrefix("studio.")) }
      for (data,views) in StudioCanvas.views { for view in views { #expect(!StudioPieces.view(view,of:data).hasPrefix("studio.")) } }
      for key in StudioCanvas.palettes { #expect(!StudioPieces.palette(key).contains("studio")) }
    }
  }
}
