import Testing
import UIKit
import Foundation
@testable import Salah

@MainActor
struct StudioSelectionTests {
  private let index=[StudioIndexEntry(id:"free",name:"Sade",premium:false,counters:["a"]),
                     StudioIndexEntry(id:"plus",name:"Plus",premium:true,counters:[])]
  private func pick(_ selected:String?,member:Bool,free:Bool,index list:[StudioIndexEntry]? = nil)->String? {
    StudioStore.pick(selected,index:list ?? index,member:member,free:free)
  }
  @Test func selection() {
    // Seçim yok.
    #expect(pick(nil,member:true,free:true)==nil)
    #expect(pick("",member:true,free:true)==nil)
    // Seçim var.
    #expect(pick("plus",member:true,free:false)=="plus")
    #expect(pick("free",member:true,free:false)=="free")
    // Silinmiş.
    #expect(pick("gone",member:true,free:true)==nil)
    // Plus süresi bitmiş: ücretsiz tasarım ancak ücretsiz kullanım açıksa.
    #expect(pick("plus",member:false,free:true)==nil)
    #expect(pick("free",member:false,free:true)=="free")
    #expect(pick("free",member:false,free:false)==nil)
    // Oturumsuz ya da panelce kapalı: yayın boş.
    #expect(pick("free",member:false,free:false,index:[])==nil)
    #expect(pick("plus",member:true,free:true,index:[])==nil)
  }
  @Test func counterIncrementsAndResetsByDay() {
    func values(_ d:[String:Any])->[String:Int] { d["values"] as? [String:Int] ?? [:] }
    var stored=StudioStore.increment(nil,id:"a",today:"2027-01-01",keep:["a","b"])
    #expect(stored["day"] as? String=="2027-01-01")
    stored=StudioStore.increment(stored,id:"a",today:"2027-01-01",keep:["a","b"])
    stored=StudioStore.increment(stored,id:"b",today:"2027-01-01",keep:["a","b"])
    #expect(values(stored)==["a":2,"b":1])
    #expect(values(StudioStore.increment(stored,id:"b",today:"2027-01-02",keep:["a","b"]))==["b":1])
    // Tasarımlarda kalmayan kimlik silinir; dizin okunamadıysa dokunulmaz.
    #expect(values(StudioStore.increment(stored,id:"a",today:"2027-01-01",keep:["a"]))==["a":3])
    #expect(values(StudioStore.increment(stored,id:"a",today:"2027-01-01",keep:[]))==["a":3,"b":1])
    let full:[String:Any]=["day":"2027-01-01","values":["a":9999]]
    #expect(values(StudioStore.increment(full,id:"a",today:"2027-01-01",keep:[]))==["a":9999])
  }
  @Test func staleDesignKeys() {
    let keys=["studio.design.a","studio.design.b","studio.active","studio.index","other"]
    #expect(StudioStore.staleKeys(keys,ids:["a"])==["studio.design.b"])
    #expect(StudioStore.staleKeys(keys,ids:[])==["studio.design.a","studio.design.b"])
    #expect(StudioStore.staleKeys(["studio.thumb.a","studio.thumb.b","studio.design.a"],ids:["a"])==["studio.thumb.b"])
  }
  @MainActor @Test func thumbnailIsSmallAndDrawn() throws {
    for item in StudioPieces.templates(StudioPolicy()) {
      let data=try #require(studioThumbnail(item.design)),image=try #require(UIImage(data:data))
      #expect(image.size.width>150 && image.size.width<220 && data.count>1500 && data.count<120_000)
    }
  }
}
