import Testing
import Foundation
import SwiftUI
import WidgetKit
@testable import Salah

@MainActor
struct StudioTests {
  @Test func fourPreviewsUseOneDesign() throws {
    let formats=StudioFormat.allCases
    #expect(formats.count==4)
    #expect(StudioFormat(rawValue:1) == .medium)
    #expect(StudioFormat.extraLarge.canvas.height>StudioFormat.large.canvas.height)
    let families=StudioFormat.supportedFamilies
    #expect(families.contains(.accessoryRectangular))
    #if compiler(>=6.4)
    if #available(iOS 27.0,*) { #expect(families.contains(.systemExtraLargePortrait)) }
    #endif
    var draft=StudioDesign(theme:"blue",blocks:["timer","prayer","times","tracker","date","note"],note:"Örnek")
    draft.setStyle("timer",StudioStyle(scale:130,ink:"FFDA87"))
    for format in formats {
      let canvas=format.canvas
      let face=StudioFace(design:draft,content:.sample,date:Date())
      let renderer=ImageRenderer(content:face.background(face.backdrop).frame(width:canvas.width,height:canvas.height))
      renderer.scale=1
      let image=try #require(renderer.uiImage)
      #expect(image.size==canvas)
      #expect(draft.rowAt(14,height:canvas.height)=="timer")
      #expect(draft.rowAt(canvas.height-14,height:canvas.height)=="note")
    }
  }
  @Test func studioHistoryBranches() {
    var history=StudioHistory()
    for i in 0..<16 { history.record(StudioDesign(name:String(i))) }
    #expect(history.past.count==16)
    for i in 16..<70 { history.record(StudioDesign(name:String(i))) }
    #expect(history.past.count==60)
    let latest=StudioDesign(name:"Son")
    let prior=history.travel(from:latest,redo:false)
    #expect(prior.name=="69")
    let restored=history.travel(from:prior,redo:true)
    #expect(restored==latest)
    let undone=history.travel(from:latest,redo:false)
    history.record(undone)
    #expect(history.future.isEmpty)
  }
  @Test func styleRoundTripAndLegacyDesigns() throws {
    let basic=StudioDesign(id:"mine")
    var legacy=try #require(JSONSerialization.jsonObject(with:JSONEncoder().encode(basic)) as? [String:Any])
    legacy.removeValue(forKey:"styles")
    var draft=try JSONDecoder().decode(StudioDesign.self,from:JSONSerialization.data(withJSONObject:legacy))
    #expect(draft==basic)
    let style=StudioStyle(align:"right",scale:130,ink:"FFDA87",space:155)
    draft.setStyle("timer",style)
    #expect(!StudioBook().allowed(draft,access:false,plusOnly:false))
    draft.blocks=["timer","prayer","times"]
    var restored=try JSONDecoder().decode(StudioDesign.self,from:JSONEncoder().encode(draft))
    #expect(restored.style("timer")==style)
    #expect(restored.style("prayer")==StudioStyle())
    #expect(restored.rowAt(74,height:158)=="timer")
    #expect(restored.rowAt(102,height:158)=="prayer")
    #expect(restored.rowAt(154,height:158)=="times")
    restored.setStyle("timer",StudioStyle())
    #expect(!restored.premium)
    restored.blocks=[]
    #expect(restored.rowAt(1,height:158)==nil)
  }
  @Test func studioPreviewRequiresMembershipToSave() {
    let design=StudioDesign(id:"a")
    #expect(!StudioBook().allowed(design,access:false))
    #expect(!StudioBook(items:[design]).allowed(design,access:false))
    #expect(StudioBook().allowed(design,access:true))
  }
  @Test func freePlanAndAccess() {
    let first=StudioDesign(id:"a")
    let book=StudioBook(items:[first])
    #expect(book.allowed(first,access:false,plusOnly:false))
    #expect(!book.allowed(StudioDesign(id:"b"),access:false,plusOnly:false))
    #expect(book.allowed(StudioDesign(id:"b"),access:true))
    #expect(!StudioBook().allowed(StudioDesign(theme:"auto"),access:false,plusOnly:false))
    #expect(!StudioBook().allowed(StudioDesign(image:"x"),access:false,plusOnly:false))
  }
  @Test func mobileSettingsAndTemplate() throws {
    let json=Data(#"{"enabled":true,"ai":false,"disabled":["city"],"templates":[{"id":"test","name":"Cuma","theme":"cream","align":"center","blocks":["date","prayer"],"plus":false,"serif":false}]}"#.utf8)
    let policy=try JSONDecoder().decode(StudioPolicy.self,from:json)
    #expect(!policy.keys.contains("city"))
    let design=try #require(policy.templates.first?.design)
    #expect(design.source=="test")
    #expect(design.blocks==["date","prayer"])
    #expect(!design.premium)
  }
  @Test func roundTripKeepsPhotoAndOrder() throws {
    let design=StudioDesign(blocks:["esma","tracker","timer"],image:"abc")
    let decoded=try JSONDecoder().decode(StudioDesign.self,from:JSONEncoder().encode(design))
    #expect(design==decoded)
  }
  @Test func suggestionKeepsIdentityAndOnlyUsesLayout() throws {
    let base=StudioDesign(id:"mine",name:"İstanbul",note:"Özel",size:2)
    let input=StudioTemplate(id:"other",name:"Other",theme:"gold",blocks:["date","timer"],align:"center",serif:true,image:"ignored")
    let result=try studioSuggestion(base,input,StudioPolicy())
    #expect(result==StudioDesign(id:"mine",name:"İstanbul",theme:"gold",blocks:["date","timer"],serif:true,note:"Özel",size:2))
    #expect(base.theme=="emerald")
  }
  @Test func rejectUnavailableContent() {
    let policy=StudioPolicy(disabled:["city"])
    for keys in [["city"],["timer","timer"],[],["other"]] {
      let input=StudioTemplate(theme:"cream",blocks:keys,align:"left",serif:false)
      #expect(throws:URLError.self) { try studioSuggestion(StudioDesign(),input,policy) }
    }
  }
  @Test func textsFollowLanguageAndMatchWidgetTable() {
    defer { Localizer.shared.setPreference(.system);WL.languageOverride=nil }
    for language in AppLanguage.allCases {
      Localizer.shared.setPreference(.fixed(language))
      WL.languageOverride=language.rawValue
      #expect(studioNames["prayer"]==t("studioWidget.prayer"))
      #expect(StudioDesign().name==t("studioWidget.myDay"))
      #expect(StudioFormat.large.title==t("studioWidget.large"))
      #expect(PlusFeature.insights.title==t("plus.featureInsights"))
      // Widget tablosu (wl.py) uygulamanın dil dosyalarıyla aynı kalmalı.
      for key in studioKeys+["myDay","placeholder","description","allDone","leftToday","ramadanDay","ramadanOff","dhikrToday","streakDays","readingVerse","sampleVerse","sampleDua","sampleIftar"] {
        let app=t("studioWidget."+key).replacingOccurrences(of:#"\{\{\w+\}\}"#,with:"%@",options:.regularExpression)
        #expect(app != "studioWidget."+key)
        #expect(WL.t("studioWidget."+key)==app)
      }
      let names=["sabah","ogle","ikindi","aksam","yatsi"].map(studioInitial)
      #expect(names.allSatisfy { !$0.isEmpty })
      let sample=StudioContent.sample.text
      #expect(!sample.values.contains { $0.contains("{{") || $0.contains("%@") || $0.contains("studioWidget.") })
    }
  }
}
