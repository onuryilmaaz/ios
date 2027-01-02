import SwiftUI
import WidgetKit
import PhotosUI

@MainActor enum StudioSync {
  static func key(_ id:String)->String { "studio.v1."+id }
  static func book(_ id:String)->StudioBook { LocalStore.decode(StudioBook.self,key(id)) ?? StudioBook() }
  static func refreshAccess() async {
    guard !DebugLaunch.isIsolated,let user=AuthStore.shared.user,
      let config=AppControlStore.shared.snapshot.plus, config.audience != "off" else { return }
    guard let access=try? await AppControlStore.shared.fetchPlusAccess(),access.id==user.id,
          LocalStore.string(key(user.id)) != nil else { return }
    var current=book(user.id)
    current.until=access.until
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
    // Sıralı anahtar: değişmeyen veri aynı baytları versin, widget boşuna yenilenmesin.
    let encoder=JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    func put(_ key:String,_ data:Data?) {
      if ud.data(forKey:key) != data { ud.set(data,forKey:key);changed=true }
    }
    var facts=[String:String]()
    var until=Date.distantPast
    var list=[StudioDesign]()
    if visible,let id=user?.id {
      let b=book(id)
      until=b.until
      list=b.items.compactMap { item in
        var d=item.removing(disabled:policy.disabled)
        d.blocks=d.blocks.filter { policy.keys.contains($0) }
        let filled=d.canvas.map { $0.layouts.values.contains { !$0.isEmpty } } ?? !d.blocks.isEmpty
        return filled ? d:nil
      }
      if !list.isEmpty {
        facts["city"]=Locations.selectedDisplayName
        if let n=GamificationStore.shared.stats?.current_streak { facts["streak"]=t("studioWidget.streakDays",["count":n]);facts["streakCount"]=String(n) }
        if let r=QuranReadingStore.shared.lastRead { facts["reading"]=t("studioWidget.readingVerse",["surah":r.surahName,"verse":r.verseNumber]) }
      }
    }
    put("studio.active",list.first.flatMap { try? encoder.encode($0) })
    put("studio.free",plus.studioPlusOnly != false ? nil : list.first(where:{ !$0.premium }).flatMap { try? encoder.encode($0) })
    // Widget başına seçim: her tasarım kendi anahtarında, dizinde adı.
    for design in list {
      let key=StudioStore.designKey(design.id),thumb=StudioStore.thumbKey(design.id),data=try? encoder.encode(design)
      if ud.data(forKey:key) != data || ud.data(forKey:thumb)==nil { ud.set(studioThumbnail(design),forKey:thumb) }
      put(key,data)
    }
    put(StudioStore.indexKey,try? encoder.encode(list.map { design in
      StudioIndexEntry(id:design.id,name:design.name,premium:design.premium,
        counters:Set((design.canvas?.layouts.values.joined().filter { $0.data=="counter" } ?? []).map(\.id)).sorted())
    }))
    for key in StudioStore.staleKeys(ud.dictionaryRepresentation().keys,ids:list.map(\.id)) { ud.removeObject(forKey:key);changed=true }
    if ud.object(forKey:"studio.until") as? Date != until { ud.set(until,forKey:"studio.until");changed=true }
    if ud.dictionary(forKey:"studio.facts") as? [String:String] != facts { ud.set(facts,forKey:"studio.facts");changed=true }
    if changed { WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio") }
  }
}

/// Widget ayarındaki listede görünen küçük resim: küçük boyun gerçek çizimi, örnek veriyle.
@MainActor func studioThumbnail(_ design:StudioDesign)->Data? {
  let renderer=ImageRenderer(content:StudioThumb(design:StudioLogic.open(design),size:"small",scale:0.4))
  renderer.scale=3
  return renderer.uiImage?.pngData()
}

private var studioExamples:[String] { ["aiExColor","aiExWater","aiExRamadan","aiExVerse"].map { t("studio."+$0) } }
func studioSuggestion(_ current:StudioDesign,_ result:StudioTemplate,_ policy:StudioPolicy) throws -> StudioDesign {
  guard (1...6).contains(result.blocks.count),Set(result.blocks).count==result.blocks.count,
        result.blocks.allSatisfy({policy.keys.contains($0)}),studioThemes.contains(result.theme),
        ["left","center","right"].contains(result.align) else { throw URLError(.badServerResponse) }
  return StudioDesign(id:current.id,name:current.name,theme:result.theme,blocks:result.blocks,
    align:result.align,serif:result.serif,note:current.note,size:current.size)
}

struct StudioHistory {
  private(set) var past=[StudioDesign]()
  private(set) var future=[StudioDesign]()
  mutating func record(_ design:StudioDesign) {
    if past.last != design { past.append(design) }
    if past.count>60 { past.removeFirst() }
    future.removeAll()
  }
  mutating func travel(from current:StudioDesign,redo:Bool)->StudioDesign {
    if redo {
      guard let next=future.popLast() else { return current }
      past.append(current)
      return next
    }
    guard let last=past.popLast() else { return current }
    future.append(current)
    return last
  }
}

struct StudioEditor:View {
  @Environment(\.tokens) private var colors
  let id:String
  let policy:StudioPolicy
  let access:Bool
  let until:Date
  let exit,upgrade:()->Void
  /// Ekran görüntüsü için açılış hali (`plus-studio:<ad>`, yalnız DEBUG).
  var preview:String?
  var send:StudioAI.Send=StudioAI.live
  @State private var book=StudioBook()
  /// nil: kütüphane.
  @State private var session:StudioSession?
  @State private var tab=Tab.pieces
  @State private var info=""
  @State private var prompt=""
  @State private var ideas:StudioAI.Result?
  @State private var original=false
  /// Süren istek; doluysa yenisi başlamaz.
  @State private var aiTask:Task<Void,Never>?
  @State private var initialized=false
  @State private var longest=StudioCanvasData.sample(at:Date())
  /// Giriş sahnesi bu açılışta oynadı; düzenleyiciden dönünce yinelenmez.
  @State private var entered=false
  @FocusState private var writing:Bool

  private enum Tab:Int,CaseIterable {
    case pieces,style,background,templates,ai
    var title:String {
      t(["studio.tabPieces","studio.tabStyle","studio.tabBackground","studio.tabTemplates","studio.tabAi"][rawValue])
    }
  }
  private var tabs:[Tab] { Tab.allCases.filter { $0 != .ai || policy.ai } }
  private var aiTab:Bool { tab == .ai && policy.ai }
  private var loading:Bool { aiTask != nil }
  private func dropIdeas() { aiTask?.cancel();aiTask=nil;ideas=nil;original=false }
  private var plusOnly:Bool { AppControlStore.shared.snapshot.plus?.studioPlusOnly != false }
  private var member:Bool { access && until>Date() }

  private func persist() {
    if until != .distantPast { book.until=until }
    guard !DebugLaunch.isIsolated,AuthStore.shared.user?.id==id else { return }
    LocalStore.encode(book,for:StudioSync.key(id))
    StudioSync.publish()
    UserDataSync.shared.changed()
  }
  private func canSave(_ design:StudioDesign)->Bool { book.allowed(design,access:member,plusOnly:plusOnly) }
  private func filled(_ design:StudioDesign)->Bool { design.canvas?.layouts.values.contains { !$0.isEmpty }==true }

  @discardableResult private func save()->Bool {
    guard var current=session,filled(current.draft) else { return false }
    var design=current.draft
    if !canSave(design) { upgrade();return false }
    if design.id.isEmpty { design.id=UUID().uuidString }
    if design.name.trimmingCharacters(in:.whitespaces).isEmpty { design.name=t("studio.newDesign") }
    // Yerinde güncellenir; varsayılan yalnız "Varsayılan yap" ile değişir.
    if let i=book.items.firstIndex(where:{ $0.id==design.id }) { book.items[i]=design }
    else { book.items.append(design) }
    current.draft=design;current.saved()
    session=current
    persist()
    info="studio.savedHowToIos"
    Haptics.notify(.success)
    let source=design.source
    if !source.isEmpty && !DebugLaunch.isIsolated {
      Task { _ = try? await APIClient.shared.send("POST","/premium/studio/selected",body:.object(["id":.string(source)])) }
    }
    return true
  }
  private func open(_ design:StudioDesign) {
    session=StudioSession(design);tab=design.id.isEmpty ? .pieces : .style
    info="";dropIdeas()
  }
  private func close() { dismissKeyboard();dropIdeas();session=nil;info="" }
  private func back() {
    guard let session,session.dirty else { close();return }
    dismissKeyboard()
    AppAlert.show(.confirm,t("studio.unsavedTitle"),t("studio.unsavedBody"),buttons:[
      AppAlert.Button(text:t("common.save"),style:.default) { if save() { close() } },
      AppAlert.Button(text:t("studio.discard"),style:.destructive) { close() },
      AppAlert.Button(text:t("common.cancel"),style:.cancel),
    ])
  }
  private func blank()->StudioDesign {
    var design=StudioDesign(name:t("studio.newDesign"),blocks:Array(policy.keys.prefix(3)))
    design.canvas=StudioCanvas()
    return design
  }
  /// Şablonun kopyası: parça kimlikleri yenilenir ki sayaçlar paylaşılmasın.
  private func copy(_ design:StudioDesign)->StudioDesign {
    var next=design
    next.canvas=design.canvas.map { StudioLogic.renewIDs($0) }
    return next
  }

  private func act(_ action:StudioLibrary.Action) {
    switch action {
    case .new: open(blank())
    case .template(let design): open(copy(design))
    case .open(let design): open(design)
    case .rename(let design,let name):
      let trimmed=name.trimmingCharacters(in:.whitespaces)
      guard !trimmed.isEmpty,let i=book.items.firstIndex(where:{ $0.id==design.id }) else { return }
      book.items[i].name=String(trimmed.prefix(36));persist()
    case .duplicate(let design):
      var next=copy(design)
      next.id=UUID().uuidString;next.name=String(t("studio.copyName",["name":design.name]).prefix(36))
      // Eski (tuvalsiz) tasarımın kopyası da tuvalsiz kalır; aynen çoğaltılır.
      guard canSave(next) else { upgrade();return }
      book.items.append(next);persist()
    case .makeDefault(let design):
      guard let i=book.items.firstIndex(where:{ $0.id==design.id }) else { return }
      book.items.insert(book.items.remove(at:i),at:0);persist()
    case .delete(let design):
      AppAlert.confirm(t("studio.deleteConfirm",["name":design.name]),t("studio.deleteDesign"),
        confirmText:t("studio.delete"),destructive:true) {
        book.items.removeAll { $0.id==design.id };persist()
      }
    }
  }

  private func dismissKeyboard() {
    writing=false
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
  }
  private func setPrompt(_ value:String) {
    if value.hasSuffix("\n") { dismissKeyboard() }
    let normalized=value.replacingOccurrences(of:"\n",with:" ")
    prompt=String(normalized.prefix(350));info=""
  }
  private var promptText:String { prompt.trimmingCharacters(in:.whitespacesAndNewlines) }

  private func generate(change:Bool) {
    dismissKeyboard()
    guard aiTab,aiTask==nil,let current=session else { return }
    guard access else { upgrade();return }
    let text=promptText,base=current.draft,size=current.size
    guard text.count>=3 else { return }
    info="";ideas=nil;original=false
    aiTask=Task {
      do {
        let result=try await StudioAI.request(prompt:text,base:base,size:size,change:change,policy:policy,
          days:StudioAI.days(),today:localDateString(),send:send)
        guard !Task.isCancelled else { return }
        aiTask=nil
        guard session?.draft==base,session?.size==size else { return }
        ideas=result
        Haptics.notify(.success)
      } catch {
        guard !Task.isCancelled else { return }
        aiTask=nil
        failed(error,change:change)
      }
    }
  }
  private func failed(_ error:Error,change:Bool) {
    Haptics.notify(.error)
    switch (error as? APIError)?.status {
    case 402: PlusFlow.shared.denied(.studio)
    case 403:
      // Üyelik bittiyse paywall (PlusFlow.require), üyeyse yetki uyarısı.
      Task {
        _ = try? await AppControlStore.shared.fetchPlusAccess()
        if PlusFeature.studio.locked { PlusFlow.shared.require(.studio) {} }
        else { AppAlert.error(t("common.error"),t("studio.aiNoAccess")) }
      }
    case 429: AppAlert.warning(t("common.error"),t("studio.aiTooMany"))
    default:
      AppAlert.show(.error,t("common.error"),t("studio.aiFailed"),buttons:[
        AppAlert.Button(text:t("common.cancel"),style:.cancel),
        AppAlert.Button(text:t("common.retry"),style:.default) { generate(change:change) },
      ])
    }
  }
  /// Öneri tuvale tek adım olarak yazılır; geri alınabilir, kaydedilene kadar kalıcı değildir.
  private func use(_ design:StudioDesign) {
    Haptics.impact(.medium);dismissKeyboard()
    ideas=nil;original=false
    session?.selected=nil
    session?.change { draft in
      var next=design
      next.id=draft.id;next.name=draft.name
      draft=next
    }
    info="studio.ideaApplied"
  }

  // MARK: - Görünüm

  private func binding(_ value:StudioSession)->Binding<StudioSession> {
    Binding(get:{ session ?? value },set:{ if session != nil { session=$0 } })
  }
  private func header(_ value:StudioSession)->some View {
    HStack(spacing:8) {
      CircleIconButton(icon:dirIcon("chevron-back"),size:44,accessibilityLabel:t("common.back")) { back() }
      TextField(t("studio.designName"),text:Binding(get:{ session?.draft.name ?? "" },
        set:{ name in session?.change("name") { $0.name=String(name.prefix(36)) } }))
        .font(.system(size:17,weight:.semibold)).focused($writing).submitLabel(.done)
        .frame(minHeight:44).accessibilityLabel(t("studio.designName"))
      CircleIconButton(icon:"arrow-undo-outline",size:44,accessibilityLabel:t("studio.undo")) { Haptics.selection();session?.travel(redo:false) }
        .disabled(value.history.past.isEmpty).opacity(value.history.past.isEmpty ? 0.35 : 1)
      CircleIconButton(icon:"arrow-redo-outline",size:44,accessibilityLabel:t("studio.redo")) { Haptics.selection();session?.travel(redo:true) }
        .disabled(value.history.future.isEmpty).opacity(value.history.future.isEmpty ? 0.35 : 1)
    }
  }
  private func sizes(_ value:StudioSession)->some View {
    HStack(spacing:4) {
      ForEach(StudioCanvas.sizes.indices,id:\.self) { i in
        let size=StudioCanvas.sizes[i],active=value.size==size
        Button { Haptics.selection();session?.size=size } label:{
          Text(StudioFormat(rawValue:i)?.title ?? size).font(.footnote.weight(active ? .bold : .medium))
            .foregroundStyle(active ? colors.accent : colors.textSecondary).lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth:.infinity,minHeight:44).background(active ? colors.accentTint : .clear,in:Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(PressableStyle()).accessibilityAddTraits(active ? .isSelected : [])
      }
    }.padding(3).background(colors.surface,in:Capsule())
  }
  /// "Bunu değiştir" önerisi tuvalde gösteriliyorsa o tasarım.
  private var suggestion:StudioDesign? { aiTab && !original && ideas?.change==true ? ideas?.designs.first : nil }
  @ViewBuilder private func canvas(_ value:StudioSession)->some View {
    if let suggestion {
      GeometryReader { geo in
        let c=StudioCanvas.reference(value.size)
        StudioThumb(design:suggestion,size:value.size,scale:max(0.01,min(geo.size.width/c.w,geo.size.height/c.h,1.5)))
          .frame(width:geo.size.width,height:geo.size.height)
      }
    } else {
      StudioCanvasStage(session:binding(value),disabled:policy.disabled)
    }
  }
  @ViewBuilder private func warnings(_ value:StudioSession)->some View {
    let shown=suggestion?.canvas?.layout(value.size) ?? value.elements
    let result=studioCanvasWarnings(shown.filter { !policy.disabled.contains($0.data) },size:value.size,data:longest,at:Date())
    if result.cut || result.tiny {
      Text(t(result.cut ? "studio.cutText" : "studio.smallText")).font(.footnote).foregroundStyle(colors.gold)
        .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
    }
    if suggestion==nil && !value.isOwn && !value.elements.isEmpty {
      Text(t("studio.autoNote")).font(.footnote).foregroundStyle(colors.textSecondary)
        .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
    }
  }
  private func tabBar()->some View {
    ScrollView(.horizontal,showsIndicators:false) {
      HStack(spacing:4) {
        ForEach(tabs,id:\.self) { item in
          let active=item==tab
          Button { Haptics.selection();dismissKeyboard();tab=item;info="" } label:{
            Text(item.title).font(.subheadline.weight(active ? .bold : .medium)).foregroundStyle(active ? colors.accent : colors.textSecondary)
              .padding(.horizontal,14).frame(minHeight:44).background(active ? colors.accentTint : colors.surface,in:Capsule())
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(active ? .isSelected : [])
        }
      }
    }
  }
  @ViewBuilder private func panel(_ value:StudioSession)->some View {
    switch tab {
    case .pieces: StudioAddPanel(session:binding(value),policy:policy) { tab = .style }
    case .style: StudioStylePanel(session:binding(value),disabled:policy.disabled)
    case .background: StudioBackgroundPanel(session:binding(value)) { info="studio.photoFailed" }
    case .templates:
      VStack(alignment:.leading,spacing:12) {
        Text(t("studio.templateNote")).font(.footnote).foregroundStyle(colors.textSecondary)
        StudioTemplateGrid(policy:policy) { template in
          Haptics.impact(.light)
          var next=copy(template)
          session?.change { design in next.id=design.id;next.name=design.name;design=next }
          session?.size=StudioLogic.mainSize(next)
        }
      }
    case .ai: aiPanel(value)
    }
  }
  private func aiPanel(_ value:StudioSession)->some View {
    VStack(alignment:.leading,spacing:10) {
      Text(t(ideas==nil ? "studio.aiQuestion" : "studio.reviewIdea")).font(.headline)
      if let ideas {
        if !ideas.missing.isEmpty {
          Text(t("studio.aiMissing")).font(.footnote).foregroundStyle(colors.gold).fixedSize(horizontal:false,vertical:true)
        }
        if ideas.change {
          StudioChips(values:[true,false],names:[t("studio.current"),t("studio.idea")],current:original) { original=$0 }
        } else {
          Text(t("studio.aiPick")).font(.subheadline.bold()).foregroundStyle(colors.textSecondary)
          HStack(alignment:.top,spacing:10) {
            ForEach(ideas.designs.indices,id:\.self) { i in
              Button { use(ideas.designs[i]) } label:{
                StudioFrame(design:ideas.designs[i],height:130,size:value.size).padding(8)
                  .background(colors.surface,in:RoundedRectangle(cornerRadius:22))
                  .overlay { RoundedRectangle(cornerRadius:22).strokeBorder(colors.line) }
              }.buttonStyle(PressableStyle()).accessibilityLabel(t("studio.idea")+" \(i+1)")
            }
          }
        }
      }
      VStack(spacing:6) {
        TextField(t("studio.promptHint"),text:Binding(get:{ prompt },set:setPrompt),axis:.vertical)
          .lineLimit(3...5).focused($writing).submitLabel(.done).onSubmit { dismissKeyboard() }.disabled(loading)
        HStack {
          Text("\(prompt.count) / 350").font(.caption).foregroundStyle(colors.textSecondary)
          Spacer()
          if !prompt.isEmpty && !loading { Button(t("studio.clear")) { setPrompt("") }.foregroundStyle(colors.textSecondary) }
        }.font(.subheadline).frame(minHeight:44)
      }.padding(.horizontal,16).padding(.vertical,12).background(colors.surface,in:RoundedRectangle(cornerRadius:20))
        .overlay { RoundedRectangle(cornerRadius:20).strokeBorder(writing ? colors.accent : colors.line).allowsHitTesting(false) }
      Text(t("studio.aiPrivacy")).font(.footnote).foregroundStyle(colors.textSecondary)
      if ideas==nil && !loading {
        Text(t("studio.startExample")).font(.subheadline.bold()).foregroundStyle(colors.textSecondary)
        ForEach(studioExamples,id:\.self) { example in
          Button { Haptics.selection();dismissKeyboard();setPrompt(example) } label:{
            Text(example).font(.subheadline).multilineTextAlignment(.leading).frame(maxWidth:.infinity,minHeight:44,alignment:.leading)
              .padding(.horizontal,14).padding(.vertical,4).background(colors.surface,in:RoundedRectangle(cornerRadius:21))
          }.buttonStyle(PressableStyle())
        }
      }
    }
  }
  @ViewBuilder private func actions(_ value:StudioSession)->some View {
    if !info.isEmpty {
      Text(t(info)).font(.footnote).foregroundStyle(colors.textSecondary).fixedSize(horizontal:false,vertical:true)
    }
    if aiTab {
      aiActions(value)
    } else {
      AppButton(title:t(canSave(value.draft) ? "common.save" : "plus.explore"),disabled:!filled(value.draft)) {
        Haptics.impact(.medium);dismissKeyboard();save()
      }
    }
  }
  @ViewBuilder private func aiActions(_ value:StudioSession)->some View {
    let short=promptText.count<3
    let hasPieces=value.elements.contains { !policy.disabled.contains($0.data) }
    if loading {
      Text(t("studio.aiWorking")).font(.footnote).foregroundStyle(colors.textSecondary)
      HStack(spacing:10) {
        AppButton(title:t("common.cancel"),variant:.outline) { Haptics.selection();dropIdeas() }
        AppButton(title:t("studio.aiWorking"),loading:true) {}
      }
    } else if !access {
      AppButton(title:t("plus.explore")) { Haptics.impact(.medium);upgrade() }
    } else if let ideas,ideas.change,let idea=ideas.designs.first {
      HStack(spacing:10) {
        AppButton(title:t("studio.renew"),variant:.outline,disabled:short) { Haptics.impact(.medium);generate(change:true) }
        AppButton(title:t("studio.applyIdea")) { use(idea) }
      }
    } else {
      HStack(spacing:10) {
        if hasPieces {
          AppButton(title:t("studio.aiChange"),variant:.outline,disabled:short) { Haptics.impact(.medium);generate(change:true) }
        }
        AppButton(title:t("studio.newDesign"),disabled:short) { Haptics.impact(.medium);generate(change:false) }
      }
    }
  }
  private func editor(_ value:StudioSession,_ space:CGSize)->some View {
    let wide=space.width>=640
    let top=VStack(spacing:8) {
      sizes(value)
      canvas(value).frame(maxHeight:wide ? .infinity : max(80,min(space.height*0.34,360)))
        .background { StudioHalo().frame(width:420,height:420).opacity(0.5).allowsHitTesting(false) }
      warnings(value)
    }
    let bottom=VStack(spacing:8) {
      tabBar()
      ScrollView {
        VStack(alignment:.leading,spacing:12) { panel(value) }.frame(maxWidth:.infinity,alignment:.leading)
      }.id(tab).scrollDismissesKeyboard(.immediately)
      actions(value)
    }
    return VStack(spacing:8) {
      header(value)
      if wide { HStack(alignment:.top,spacing:16) { top;bottom.frame(width:min(420,space.width*0.45)) } }
      else { top;bottom }
    }.padding(.horizontal,16).padding(.vertical,8)
  }

  private func start() {
    guard !initialized else { return }
    initialized=true
    book=StudioSync.book(id)
    longest=studioLongestTexts()
    #if DEBUG
    if let preview { debugStart(preview) }
    #endif
  }
  #if DEBUG
  /// Ağsız, bellekte iki örnek tasarım; kayıt yapılmaz.
  private func debugStart(_ mode:String) {
    let templates=StudioPieces.templates(policy)
    book=StudioBook(items:templates.prefix(2).enumerated().map { i,item in
      var design=item.design
      design.id="debug-\(i)"
      return design
    })
    StudioLibrary.debugMenu=mode=="menu"
    guard mode != "list",mode != "menu",let first=templates.first(where:{ $0.name==studioText("myDay") })?.design else { return }
    var value=StudioSession(copy(first))
    if mode=="warn" {
      value.size="small"
      value.edit { $0=[] }
      value.add("verse")
      value.edit { list in list=list.map { StudioLogic.place($0,StudioBox(x:14,y:14,w:100,h:40),"small") } }
    }
    if mode=="auto" { value.size="medium" }
    if mode=="style" { value.selected=value.elements.first { $0.data=="timer" }?.id }
    session=value
    tab=["style":.style,"background":.background,"templates":.templates][mode] ?? (mode.hasPrefix("ai") ? .ai : .pieces)
    guard mode.hasPrefix("ai") else { return }
    prompt=t("studio.aiExWater")
    if mode != "ai" {
      // Onay değişikliklerinden (seçim, taslak) sonra başlasın.
      Task { try? await Task.sleep(for:.seconds(1));generate(change:mode=="aichange") }
    }
  }
  #endif

  var body:some View {
    GeometryReader { geo in
      Group {
        if let session { editor(session,geo.size).transition(.opacity.combined(with:.scale(scale:0.97))) }
        else { StudioLibrary(items:book.items,policy:policy,ready:initialized,entered:$entered,exit:exit,act:act) }
      }.frame(width:geo.size.width,height:geo.size.height)
    }.onAppear(perform:start)
    .onDisappear { dropIdeas() }
    // Hesaptan gelen tasarımlar: yalnız liste tazelenir, açık taslağa dokunulmaz.
    .onChange(of:UserDataSync.shared.studioRevision) { _,_ in
      if preview == nil { book=StudioSync.book(id) }
    }
    .onChange(of:session?.size) { _,_ in dropIdeas() }
    .onChange(of:session?.draft) { _,_ in
      dropIdeas()
      if info=="studio.savedHowToIos" && session?.dirty==true { info="" }
    }.onChange(of:session?.selected) { _,selected in
      if selected != nil { tab = .style }
    }.onChange(of:policy) { _,_ in
      dropIdeas()
      if !policy.ai && tab == .ai { dismissKeyboard();tab = .pieces }
    }
  }
}

/// Uyarı için en uzun ayet, meal ve dua (widget'ın günlük havuzundan); yoksa örnek veri.
func studioLongestTexts(_ defaults:UserDefaults? = UserDefaults(suiteName:WidgetBridge.appGroupID))->StudioCanvasData {
  var data=StudioCanvasData.sample(at:Date())
  struct Pool:Decodable {
    struct Day:Decodable {
      struct Text:Decodable { var text:String?, source:String?, arabic:String? }
      var verse:Text?, dua:Text?
    }
    var days:[Day]
  }
  guard let raw=defaults?.data(forKey:"salah_daily_reading"),let pool=try? JSONDecoder().decode(Pool.self,from:raw) else { return data }
  if let verse=pool.days.compactMap(\.verse).max(by:{ ($0.text?.count ?? 0)<($1.text?.count ?? 0) }),let text=verse.text {
    data.verseText=text;data.verseArabic=verse.arabic;data.verseSource=verse.source
  }
  if let dua=pool.days.compactMap({ $0.dua?.text }).max(by:{ $0.count<$1.count }) { data.dua=dua }
  return data
}
