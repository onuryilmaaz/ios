import Testing
import Foundation
@testable import Salah

@MainActor
struct StudioTests {
  @Test func freePlanAndAccess() {
    let first=StudioDesign(id:"a")
    let book=StudioBook(items:[first])
    #expect(book.allowed(first,access:false))
    #expect(!book.allowed(StudioDesign(id:"b"),access:false))
    #expect(book.allowed(StudioDesign(id:"b"),access:true))
    #expect(!StudioBook().allowed(StudioDesign(theme:"auto"),access:false))
    #expect(!StudioBook().allowed(StudioDesign(image:"x"),access:false))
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
}
