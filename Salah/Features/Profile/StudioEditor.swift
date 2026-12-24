import SwiftUI
import WidgetKit
import PhotosUI

@MainActor enum StudioSync {
  static func key(_ id:String)->String { "studio.v1."+id }
  static func book(_ id:String)->StudioBook { LocalStore.decode(StudioBook.self,key(id)) ?? StudioBook() }
  static func refreshAccess() async {
    guard !DebugLaunch.isIsolated,let user=AuthStore.shared.user,
      AppControlStore.shared.snapshot.plus?.audience=="pilot",
      user.roles?.contains("admin") != true,
      LocalStore.string(key(user.id)) != nil else { return }
    struct Response:Decodable { struct Access:Decodable { let seconds:Int };let data:Access }
    guard let result=try? await APIClient.shared.get("/premium/plus-access",as:Response.self),
          AuthStore.shared.user?.id==user.id else { return }
    var current=book(user.id)
    current.until=Date().addingTimeInterval(Double(result.data.seconds))
    LocalStore.encode(current,for:key(user.id))
    publish()
  }
  static func publish() {
    guard !DebugLaunch.isIsolated,let ud=UserDefaults(suiteName:WidgetBridge.appGroupID) else { return }
    let plus=AppControlStore.shared.snapshot.plus ?? PlusSettings()
    let policy=plus.studio ?? StudioPolicy()
    let user=AuthStore.shared.user
    let admin=user?.roles?.contains("admin")==true
    let visible=policy.enabled && (plus.audience=="pilot" || (admin && plus.audience=="admin"))
    var changed=false
    func put(_ key:String,_ data:Data?) {
      if ud.data(forKey:key) != data { ud.set(data,forKey:key);changed=true }
    }
    var facts=[String:String]()
    var until=Date.distantPast
    var list=[StudioDesign]()
    if visible,let id=user?.id {
      let b=book(id)
      until=admin ? .distantFuture : b.until
      list=b.items.compactMap { item in
        var d=item
        d.blocks=d.blocks.filter { policy.keys.contains($0) }
        return d.blocks.isEmpty ? nil:d
      }
      if !list.isEmpty {
        facts["city"]=Locations.selectedDisplayName
        if let n=GamificationStore.shared.stats?.current_streak { facts["streak"]="\(n) günlük seri" }
        if let r=QuranReadingStore.shared.lastRead { facts["reading"]="\(r.surahName) · \(r.verseNumber). ayet" }
      }
    }
    put("studio.active",list.first.flatMap { try? JSONEncoder().encode($0) })
    put("studio.free",list.first(where:{ !$0.premium }).flatMap { try? JSONEncoder().encode($0) })
    if ud.object(forKey:"studio.until") as? Date != until { ud.set(until,forKey:"studio.until");changed=true }
    if ud.dictionary(forKey:"studio.facts") as? [String:String] != facts { ud.set(facts,forKey:"studio.facts");changed=true }
    if changed { WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio") }
  }
}

struct StudioEditor:View {
  @Environment(\.tokens) private var colors
  let id:String
  let policy:StudioPolicy
  let access:Bool
  let until:Date
  let exit,upgrade:()->Void
  @State private var book=StudioBook()
  @State private var draft=StudioDesign()
  @State private var section=0
  @State private var prompt=""
  @State private var info=""
  @State private var picker:PhotosPickerItem?
  @State private var loading=false
  @State private var deleting=false
  @State private var initialized=false
  private var valid:Bool {
    !draft.name.trimmingCharacters(in:.whitespaces).isEmpty && !draft.blocks.isEmpty &&
    draft.blocks.allSatisfy { policy.keys.contains($0) } &&
    (!draft.blocks.contains("note") || !draft.note.trimmingCharacters(in:.whitespaces).isEmpty)
  }
  private func persist(){
    if until != .distantPast { book.until=until }
    guard !DebugLaunch.isIsolated,AuthStore.shared.user?.id==id else { return }
    LocalStore.encode(book,for:StudioSync.key(id))
    StudioSync.publish()
  }
  private func save(){
    guard valid else { return }
    if !book.allowed(draft,access:access) { upgrade();return }
    if draft.id.isEmpty { draft.id=UUID().uuidString }
    book.items.removeAll { $0.id==draft.id }
    book.items.insert(draft,at:0)
    persist()
    info="Kaydedildi. Ana ekranda Düzenle → Widget Ekle → Salah Studio’yu seç."
    let source=draft.source
    if !source.isEmpty && !DebugLaunch.isIsolated {
      Task { _ = try? await APIClient.shared.send("POST","/premium/studio/selected",body:.object(["id":.string(source)])) }
    }
  }
  private func generate() async {
    guard access else { upgrade();return }
    struct Response:Decodable { let data:StudioTemplate }
    loading=true
    defer { loading=false }
    do {
      let raw=try await APIClient.shared.send("POST","/premium/studio/design",body:.object(["prompt":.string(prompt)]))
      var d=try JSONDecoder().decode(Response.self,from:raw).data.design
      guard (1...6).contains(d.blocks.count),Set(d.blocks).count==d.blocks.count,
        d.blocks.allSatisfy({policy.keys.contains($0)}),studioThemes.contains(d.theme) else { throw URLError(.badServerResponse) }
      d.id=draft.id; d.name=draft.name; d.note=draft.note
      draft=d;section=0;info="Öneri hazır. Düzenleyip kaydedebilirsin."
    } catch { info="Öneri alınamadı. Tasarımın korunuyor." }
  }
  private func chips(_ list:[String],_ current:Int,_ tap:@escaping (Int)->Void)->some View {
    ScrollView(.horizontal,showsIndicators:false) {
      HStack(spacing:6) {
        ForEach(list.indices,id:\.self) { i in PlanChip(label:list[i],checked:i==current) { tap(i) } }
      }
    }
  }
  private func move(_ key:String,to:Int){
    guard let i=draft.blocks.firstIndex(of:key),draft.blocks.indices.contains(to),i != to else { return }
    withAnimation { draft.blocks.remove(at:i);draft.blocks.insert(key,at:to) }
  }
  private var blocks:some View {
    VStack(alignment:.leading,spacing:10) {
      Text("Sırala · Basılı tutup sürükle     \(draft.blocks.count)/6").font(.subheadline).foregroundStyle(colors.textSecondary)
      ForEach(draft.blocks,id:\.self) { k in
        let i=draft.blocks.firstIndex(of:k) ?? 0
        HStack(spacing:4) {
          Ionicon("reorder-three-outline",size:24,color:colors.textSecondary).frame(width:38,height:48)
            .draggable(k)
          Text((studioNames[k] ?? "")+(policy.disabled.contains(k) ? " · Kapalı":""))
          Spacer()
          if i>0 { CircleIconButton(icon:"chevron-up",accessibilityLabel:"Yukarı") { move(k,to:i-1) } }
          if i+1<draft.blocks.count { CircleIconButton(icon:"chevron-down",accessibilityLabel:"Aşağı") { move(k,to:i+1) } }
          CircleIconButton(icon:"close",accessibilityLabel:"Kaldır") { draft.blocks.removeAll { $0==k } }
        }.padding(.horizontal,4).background(colors.surface,in:RoundedRectangle(cornerRadius:16))
          .dropDestination(for:String.self) { values,_ in
            guard let v=values.first,draft.blocks.contains(v) else { return false }
            move(v,to:i);return true
          }
      }
      if draft.blocks.contains("note") { InputField(label:"Notun",text:$draft.note,maxLength:100) }
      if draft.blocks.count<6 {
        Text("İçerik ekle").font(.headline)
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
          ForEach(policy.keys.filter { !draft.blocks.contains($0) },id:\.self) { k in
            Button { draft.blocks.append(k) } label: {
              Text("＋ "+(studioNames[k] ?? "")).font(.subheadline).foregroundStyle(colors.accent)
                .frame(maxWidth:.infinity,minHeight:46).background(colors.accentTint,in:RoundedRectangle(cornerRadius:14))
            }
          }
        }
      }
    }
  }
  private var looks:some View {
    VStack(alignment:.leading,spacing:10) {
      Text("Önizleme boyutu").font(.headline)
      chips(["Küçük","Orta","Büyük"],draft.size) { draft.size=$0 }
      Text("Renk koleksiyonu").font(.headline)
      LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
        ForEach(studioThemes.indices,id:\.self) { i in
          Button { draft.theme=studioThemes[i];draft.image=nil;draft.ink="" } label: {
            VStack {
              RoundedRectangle(cornerRadius:14).fill(studioGradient(studioThemes[i])).frame(height:44)
              Text((draft.theme==studioThemes[i] ? "✓ ":"")+studioTitles[i]+(i>2 ? " ✦":"")).font(.caption)
            }
          }.buttonStyle(.plain)
        }
      }
      Text("Tipografi · Plus").font(.headline)
      let align=["left","center","right"]
      chips(["Sol","Orta","Sağ"],align.firstIndex(of:draft.align) ?? 1) { draft.align=align[$0] }
      chips(["Modern","Klasik"],draft.serif ? 1:0) { draft.serif=$0==1 }
      chips(["Küçük","Normal","Büyük"],[85,100,120].firstIndex(of:draft.scale) ?? 1) { draft.scale=[85,100,120][$0] }
      let inks=["","FFFFFF","FFDA87","082B2A"]
      chips(["Otomatik","Beyaz","Altın","Koyu"],inks.firstIndex(of:draft.ink) ?? 0) { draft.ink=inks[$0] }
      PlanChip(label:"Süsleme",checked:draft.icons) { draft.icons.toggle() }
      PhotosPicker(selection:$picker,matching:.images) {
        Text("Fotoğraf seç · Plus").font(.headline).padding(12)
      }.foregroundStyle(colors.accent).onChange(of:picker) { _,item in
        guard let item else { return }
        Task {
          loading=true
          defer { loading=false;picker=nil }
          guard let bytes=try? await item.loadTransferable(type:Data.self),let image=UIImage(data:bytes),
                let small=await image.byPreparingThumbnail(ofSize:CGSize(width:900,height:900)),
                let jpeg=small.jpegData(compressionQuality:0.78) else { info="Fotoğraf açılamadı.";return }
          draft.image=jpeg.base64EncodedString()
        }
      }
      if draft.image != nil {
        chips(["Açık","Orta","Koyu"],[25,45,70].firstIndex(of:draft.opacity) ?? 1) { draft.opacity=[25,45,70][$0] }
        PlanChip(label:"Fotoğrafı kaldır",checked:false) { draft.image=nil }
      }
    }
  }
  private func blank()->StudioDesign { StudioDesign(blocks:Array(policy.keys.prefix(3))) }
  private var library:some View {
    VStack(alignment:.leading,spacing:10) {
      InputField(label:"Tasarım adı",text:$draft.name,maxLength:36)
      Text("Son kaydettiğin tasarım ana ekranda görünür. İlk tasarım ücretsiz.").foregroundStyle(colors.textSecondary)
      PlanChip(label:"＋ Yeni tasarım",checked:false) { draft=blank();info="" }
      if !book.items.isEmpty { Text("Tasarımlarım").font(.headline) }
      ForEach(book.items) { item in
        PlanChip(label:item.name+(book.items.first?.id==item.id ? " · Etkin":""),checked:item.id==draft.id) { draft=item;info="" }
      }
      if !draft.id.isEmpty {
        PlanChip(label:deleting ? "Silmeyi onayla":"Tasarımı sil",checked:false) {
          if deleting { book.items.removeAll { $0.id==draft.id };persist();draft=book.items.first ?? blank();info="" }
          deleting.toggle()
        }
      }
      Text("Hazır tasarımlar").font(.headline)
      let list=policy.templates.map(\.design)+[StudioDesign(name:"Günün akışı"),StudioDesign(name:"İlham",theme:"cream",blocks:["date","verse"]),StudioDesign(name:"Gece",theme:"night",blocks:["esma","dhikr"])]
      ForEach(list.indices,id:\.self) { i in
        let item=list[i]
        let allowed=item.blocks.filter { policy.keys.contains($0) }
        if !allowed.isEmpty {
          PlanChip(label:item.name+(item.premium ? " ✦":""),checked:false) { draft=item;draft.blocks=allowed;section=0;info="" }
        }
      }
    }
  }
  var body:some View {
    VStack(spacing:10) {
      HStack {
        Text("Salah Studio").font(.system(size:24,weight:.bold,design:.serif))
        Spacer()
        CircleIconButton(icon:"close",accessibilityLabel:"Kapat",action:exit)
      }
      let face=StudioFace(design:draft,content:.sample,date:Date())
      face.background(face.backdrop).frame(maxWidth:[160,400,235][draft.size]).frame(height:[146,158,212][draft.size])
        .clipShape(RoundedRectangle(cornerRadius:22)).accessibilityLabel("Örnek verili önizleme")
      Text("Örnek veriler · Kilit ekranında ilk iki satır gösterilir").font(.caption).foregroundStyle(colors.textSecondary)
      chips(["İçerik","Görünüm","Koleksiyon"]+(policy.ai ? ["Yapay zekâ"]:[]),section) { section=$0; info="" }
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          if section==0 { blocks } else if section==1 { looks } else if section==2 { library } else if policy.ai {
            InputField(label:"Nasıl bir widget istersin?",placeholder:"Siyah zemin, sayaç ve namaz takibi",text:$prompt,maxLength:350)
            Text("Yalnızca açıklaman yapay zekâ servisine gönderilir. Kişisel bilgi yazma.").foregroundStyle(colors.textSecondary)
            AppButton(title:"Tasarım öner · Plus",loading:loading,disabled:loading || prompt.count<3) { Task { await generate() } }
          }
        }.frame(maxWidth:.infinity,alignment:.leading)
      }.scrollDismissesKeyboard(.interactively)
      if !info.isEmpty { Text(info).font(.footnote).foregroundStyle(colors.textSecondary) }
      AppButton(title:book.allowed(draft,access:access) ? "Kaydet ve uygula":"Salah Plus’ı keşfet",disabled:loading || !valid,action:save)
    }.padding(.horizontal,16).padding(.vertical,8).frame(maxHeight:.infinity)
      .onAppear {
        if !initialized { book=StudioSync.book(id);draft=book.items.first ?? blank();initialized=true }
      }.onChange(of:draft.id) { _,_ in deleting=false }
  }
}
