import SwiftUI
import WidgetKit
import PhotosUI

@MainActor enum StudioSync {
  static func key(_ id:String)->String { "studio.v1."+id }
  static func book(_ id:String)->StudioBook { LocalStore.decode(StudioBook.self,key(id)) ?? StudioBook() }
  static func refreshAccess() async {
    guard !DebugLaunch.isIsolated,let user=AuthStore.shared.user,
      let config=AppControlStore.shared.snapshot.plus, config.audience != "off" else { return }
    struct Response:Decodable { struct Access:Decodable { let seconds:Int };let data:Access }
    guard let result=try? await APIClient.shared.get("/premium/plus-access",as:Response.self),
          AuthStore.shared.user?.id==user.id else { return }
    let expiry=Date().addingTimeInterval(Double(result.data.seconds))
    AppControlStore.shared.plusAccess=(user.id,expiry)
    guard LocalStore.string(key(user.id)) != nil else { return }
    var current=book(user.id)
    current.until=expiry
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
      until=b.until
      list=b.items.compactMap { item in
        var d=item
        d.blocks=d.blocks.filter { policy.keys.contains($0) }
        return d.blocks.isEmpty ? nil:d
      }
      if !list.isEmpty {
        facts["city"]=Locations.selectedDisplayName
        if let n=GamificationStore.shared.stats?.current_streak { facts["streak"]=t("studioWidget.streakDays",["count":n]) }
        if let r=QuranReadingStore.shared.lastRead { facts["reading"]=t("studioWidget.readingVerse",["surah":r.surahName,"verse":r.verseNumber]) }
      }
    }
    put("studio.active",list.first.flatMap { try? JSONEncoder().encode($0) })
    put("studio.free",plus.studioPlusOnly != false ? nil : list.first(where:{ !$0.premium }).flatMap { try? JSONEncoder().encode($0) })
    if ud.object(forKey:"studio.until") as? Date != until { ud.set(until,forKey:"studio.until");changed=true }
    if ud.dictionary(forKey:"studio.facts") as? [String:String] != facts { ud.set(facts,forKey:"studio.facts");changed=true }
    if changed { WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio") }
  }
}

private var studioExamples:[(String,String,String,String)] { [
  (t("studio.exNight"),t("studio.exNightText"),"moon-outline","293664"),
  (t("studio.exSimple"),t("studio.exSimpleText"),"book-outline","805825"),
  (t("studio.exDynamic"),t("studio.exDynamicText"),"sunny-outline","126453")
] }
private func studioPercent(_ value:Int)->String { (Double(value)/100).formatted(.percent.locale(Localizer.shared.locale)) }
private let studioIcons = ["prayer":"sunny-outline","timer":"timer-outline","times":"time-outline",
  "tracker":"checkmark-circle-outline","date":"calendar-outline","hijri":"moon-outline",
  "city":"location-outline","verse":"book-outline","dua":"heart-outline","esma":"star-outline",
  "dhikr":"radio-button-on-outline","streak":"flame-outline","reading":"bookmark-outline",
  "goals":"flag-outline","ramadan":"partly-sunny-outline","note":"create-outline"]

func studioSuggestion(_ current:StudioDesign,_ result:StudioTemplate,_ policy:StudioPolicy) throws -> StudioDesign {
  guard (1...6).contains(result.blocks.count),Set(result.blocks).count==result.blocks.count,
        result.blocks.allSatisfy({policy.keys.contains($0)}),studioThemes.contains(result.theme),
        ["left","center","right"].contains(result.align) else { throw URLError(.badServerResponse) }
  return StudioDesign(id:current.id,name:current.name,theme:result.theme,blocks:result.blocks,
    align:result.align,serif:result.serif,note:current.note,size:current.size)
}

extension StudioDesign {
  func removingRow(_ key:String)->Self {
    guard blocks.contains(key) else { return self }
    var next=self
    next.setStyle(key,StudioStyle())
    next.blocks.removeAll { $0==key }
    return next
  }
}

struct StudioHistory {
  private(set) var past=[StudioDesign]()
  private(set) var future=[StudioDesign]()
  mutating func record(_ design:StudioDesign) {
    if past.last != design { past.append(design) }
    if past.count>12 { past.removeFirst() }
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

private struct StudioInks:View {
  @Environment(\.tokens) private var colors
  let value:String
  let automatic:String
  let set:(String)->Void
  private let values=["","FFFFFF","FFDA87","082B2A","ACF5DE","FFD0CE"]
  var body:some View {
    let names=[automatic,t("studio.white"),t("studio.gold"),t("studio.dark"),t("studio.mint"),t("studio.rose")]
    VStack(alignment:.leading,spacing:6) {
      HStack {
        Text(t("studio.inkColor")).font(.headline)
        Spacer()
        Text(names[values.firstIndex(of:value) ?? 0]).font(.subheadline).foregroundStyle(colors.textSecondary)
      }
      HStack(spacing:0) {
        ForEach(values.indices,id:\.self) { i in
          let active=values[i]==value
          Button { set(values[i]) } label:{
            Circle().fill(i==0 ? colors.surface : studioColor(values[i]))
              .overlay { Circle().strokeBorder(colors.line,lineWidth:1) }
              .overlay {
                if i==0 { Text("Aa").bold().foregroundStyle(colors.accent) }
                else if active { Ionicon("checkmark",size:20,color:i==3 ? .white : studioColor("082B2A")) }
              }
              .frame(width:34,height:34).padding(4)
              .overlay { Circle().strokeBorder(active ? colors.accent : .clear,lineWidth:2) }
              .frame(maxWidth:.infinity,minHeight:46).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(names[i]).accessibilityAddTraits(active ? .isSelected : [])
        }
      }
    }
  }
}

enum StudioRowAction:Equatable {
  case edit, close, reveal, delete, ignore

  // Only the tap recognizer can request an edit. Even a drag that returns
  // to its starting point is still a drag.
  static func resolve(drag:CGSize?,width:CGFloat,exposed:CGFloat,anotherOpen:Bool)->Self {
    guard let drag else { return exposed>0 || anotherOpen ? .close : .edit }
    guard abs(drag.width)>abs(drag.height)*1.3 else { return .ignore }
    let distance=drag.width+exposed
    if drag.width>0 && studioDeleteReady(distance,width:width) { return .delete }
    return distance>revealWidth*0.45 ? .reveal : .close
  }

  static let revealWidth:CGFloat=88
}

func studioDeleteReady(_ distance:CGFloat,width:CGFloat)->Bool {
  width>0 && distance>=width*0.65
}

// Global sürükleme ekran yönündedir, satırın offset'i ise sağdan sola dillerde aynalanır; satır mantığı "sona doğru" değeri artı sayar.
func studioSwipe(_ drag:CGSize,rtl:Bool)->CGSize {
  CGSize(width:rtl ? -drag.width : drag.width,height:drag.height)
}

// A small dead band prevents repeated swaps near the midpoint of two rows.
func studioSlot(_ position:CGFloat,previous:Int,count:Int)->Int {
  guard count>0 else { return 0 }
  if abs(position-CGFloat(previous))<0.56 { return previous }
  return min(count-1,max(0,Int(position.rounded())))
}

// Track the finger in window coordinates so moving the grip never changes the translation.
private struct StudioGrip:UIViewRepresentable {
  let changed:(CGFloat)->Void
  let ended:(Bool)->Void
  func makeUIView(context:Context)->UIView {
    let view=UIView()
    let press=UILongPressGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.track(_:)))
    press.minimumPressDuration=0
    view.addGestureRecognizer(press)
    return view
  }
  func updateUIView(_ view:UIView,context:Context) { context.coordinator.owner=self }
  func makeCoordinator()->Coordinator { Coordinator(self) }
  static func dismantleUIView(_ view:UIView,coordinator:Coordinator) { coordinator.stop() }

  @MainActor final class Coordinator:NSObject {
    var owner:StudioGrip
    weak var scroll:UIScrollView?
    var origin:CGFloat=0
    var initialScroll:CGFloat=0
    var finger:CGFloat=0
    var link:CADisplayLink?
    init(_ owner:StudioGrip) { self.owner=owner }
    func stop() { link?.invalidate();link=nil;scroll=nil }
    @objc func track(_ press:UILongPressGestureRecognizer) {
      finger=press.location(in:nil).y
      switch press.state {
      case .began:
        var ancestor=press.view?.superview
        while let v=ancestor, !(v is UIScrollView) { ancestor=v.superview }
        scroll=ancestor as? UIScrollView
        origin=finger
        initialScroll=scroll?.contentOffset.y ?? 0
        owner.changed(0)
        let display=CADisplayLink(target:self,selector:#selector(tick(_:)))
        link=display
        display.add(to:.main,forMode:.common)
      case .changed: report()
      case .ended: report();stop();owner.ended(true)
      case .cancelled,.failed: stop();owner.ended(false)
      default: break
      }
    }
    private func report() { owner.changed(finger-origin+((scroll?.contentOffset.y ?? 0)-initialScroll)) }
    @objc func tick(_ link:CADisplayLink) {
      guard let scroll,abs(finger-origin)>4 else { return }
      let frame=scroll.convert(scroll.bounds,to:nil)
      let band=min(48,frame.height/4)
      guard band>0 else { return }
      let direction=min(1,max(0,(finger-frame.maxY+band)/band))-min(1,max(0,(frame.minY+band-finger)/band))
      guard direction != 0 else { return }
      let low = -scroll.adjustedContentInset.top
      let high=max(low,scroll.contentSize.height-frame.height+scroll.adjustedContentInset.bottom)
      let y=min(high,max(low,scroll.contentOffset.y+direction*340*min(link.targetTimestamp-link.timestamp,0.04)))
      if y != scroll.contentOffset.y { scroll.contentOffset.y=y;report() }
    }
  }
}

struct StudioEditor:View {
  @Environment(\.tokens) private var colors
  @Environment(\.layoutDirection) private var direction
  let id:String
  let policy:StudioPolicy
  let access:Bool
  let until:Date
  let exit,upgrade:()->Void
  @State private var book=StudioBook()
  @State private var draft=StudioDesign()
  @State private var section=0
  @State private var previewFormat=StudioFormat.medium
  @State private var expandedPreview=false
  @FocusState private var writing:Bool
  @State private var suggestion:StudioDesign?
  @State private var history=StudioHistory()
  @State private var original=false
  @State private var prompt=""
  private var aiTab:Bool { section==3 && policy.ai }
  private var preview:StudioDesign {
    if aiTab && !original { return suggestion ?? draft }
    var copy=draft
    copy.blocks=orderedRows
    return copy
  }
  private func dismissKeyboard() {
    writing=false
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
  }
  private func setPrompt(_ value:String) {
    if value.hasSuffix("\n") { dismissKeyboard() }
    let normalized=value.replacingOccurrences(of:"\n",with:" ")
    prompt=String(normalized.prefix(350));suggestion=nil;original=false;info=""
  }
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
  private var canSave:Bool {
    let member = access && until > Date()
    return book.allowed(draft,access:member,plusOnly:AppControlStore.shared.snapshot.plus?.studioPlusOnly != false)
  }
  private func save(){
    guard valid else { return }
    if !canSave { upgrade();return }
    history=StudioHistory()
    if draft.id.isEmpty { draft.id=UUID().uuidString }
    book.items.removeAll { $0.id==draft.id }
    book.items.insert(draft,at:0)
    persist()
    info="studio.savedHintIos"
    let source=draft.source
    if !source.isEmpty && !DebugLaunch.isIsolated {
      Task { _ = try? await APIClient.shared.send("POST","/premium/studio/selected",body:.object(["id":.string(source)])) }
    }
  }
  private func generate() async {
    dismissKeyboard()
    guard aiTab,!loading else { return }
    guard access else { upgrade();return }
    let text=prompt.trimmingCharacters(in:.whitespacesAndNewlines)
    guard text.count>=3 else { return }
    let base=draft
    struct Response:Decodable { let data:StudioTemplate }
    loading=true
    info=""
    defer { loading=false }
    do {
      let raw=try await APIClient.shared.send("POST","/premium/studio/design",body:.object(["prompt":.string(text)]),timeout:30)
      guard aiTab,draft==base,text==prompt.trimmingCharacters(in:.whitespacesAndNewlines),!Task.isCancelled else { return }
      let layout=try JSONDecoder().decode(Response.self,from:raw).data
      suggestion=try studioSuggestion(base,layout,policy)
      original=false
    } catch {
      guard aiTab,!Task.isCancelled else { return }
      switch (error as? APIError)?.status {
      case 403: info="studio.aiNoAccess"
      case 429: info="studio.aiTooMany"
      default: info="studio.aiFailed"
      }
    }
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
  @State private var panel=""
  @State private var before:StudioDesign?
  private var panelTitle:String {
    let titles=["add":"studio.addContent","theme":"studio.background","type":"studio.textIcons","photo":"studio.photo","templates":"studio.templates"]
    return titles[panel].map { t($0) } ?? studioNames[panel] ?? "Salah Studio"
  }
  private func open(_ key:String) {
    dismissKeyboard();before=draft;panel=key;info=""
  }
  private func finish(_ cancel:Bool=false) {
    dismissKeyboard()
    if let before {
      if cancel { draft=before } else if before != draft { history.record(before) }
    }
    before=nil;panel=""
  }
  private func link(_ icon:String,_ title:String,_ detail:String="",_ key:String)->some View {
    Button { open(key) } label:{
      HStack(spacing:12) {
        Ionicon(icon,size:20,color:colors.accent).frame(width:36,height:36).background(colors.accentTint,in:RoundedRectangle(cornerRadius:12))
        VStack(alignment:.leading,spacing:2) {
          Text(title).font(.headline)
          if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(colors.textSecondary) }
        }
        Spacer()
        Ionicon(dirIcon("chevron-forward"),size:18,color:colors.textSecondary)
      }.padding(13).background(colors.surface,in:RoundedRectangle(cornerRadius:17))
    }.buttonStyle(.plain)
  }
  private var addPanel:some View {
    let groups=[(t("studio.groupPrayer"),["prayer","timer","times","tracker","ramadan"]),
                (t("studio.groupInspire"),["verse","dua","esma","dhikr","streak","reading","goals"]),
                (t("studio.groupPersonal"),["date","hijri","city","note"])]
    return VStack(alignment:.leading,spacing:12) {
      ForEach(groups.indices,id:\.self) { i in
        let items=groups[i].1.filter { policy.keys.contains($0) && !draft.blocks.contains($0) }
        if !items.isEmpty {
          Text(groups[i].0).font(.headline)
          LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
            ForEach(items,id:\.self) { k in
              Button {
                draft.blocks.append(k)
                if k=="note" { panel=k } else { finish() }
              } label:{
                HStack {
                  Ionicon(studioIcons[k] ?? "grid-outline",size:18,color:colors.accent)
                  Text(studioNames[k] ?? "").font(.subheadline)
                  Spacer(minLength:0)
                }.padding(14).background(colors.surface,in:RoundedRectangle(cornerRadius:14))
              }.buttonStyle(.plain)
            }
          }
        }
      }
    }
  }
  private func choices<T:Equatable>(_ key:WritableKeyPath<StudioStyle,T>,_ values:[T],_ names:[String])->some View {
    let style=draft.style(panel)
    return chips(names,values.firstIndex(of:style[keyPath:key]) ?? 0) { index in
      var updated=style
      updated[keyPath:key]=values[index]
      draft.setStyle(panel,updated)
    }
  }
  private var rowPanel:some View {
    let i=draft.blocks.firstIndex(of:panel) ?? 0
    return VStack(alignment:.leading,spacing:12) {
      if panel=="note" { InputField(label:t("studio.yourNote"),text:$draft.note,maxLength:100) }
      if draft.blocks.count>1 {
        Text(t("studio.order",["position":i+1,"total":draft.blocks.count])).font(.headline)
        HStack {
          if i>0 { PlanChip(label:"↑ "+t("studio.up"),checked:false) { move(panel,to:i-1) } }
          if i+1<draft.blocks.count { PlanChip(label:"↓ "+t("studio.down"),checked:false) { move(panel,to:i+1) } }
        }
      }
      Text(t("studio.rowFormat")).font(.subheadline.bold()).foregroundStyle(colors.accent)
      Text(t("studio.textSize")).font(.headline)
      choices(\.scale,[nil,75,90,110,130],[t("studio.general")]+[75,90,110,130].map(studioPercent))
      Text(t("studio.align")).font(.headline)
      choices(\.align,[nil,"left","center","right"],[t("studio.general"),t("studio.left"),t("studio.center"),t("studio.right")])
      StudioInks(value:draft.style(panel).ink ?? "",automatic:t("studio.general")) { hex in
        var style=draft.style(panel)
        style.ink=hex.isEmpty ? nil : hex
        draft.setStyle(panel,style)
      }
      if panel != "timer" {
        Text(t("studio.font")).font(.headline)
        choices(\.serif,[nil,false,true],[t("studio.general"),t("studio.modern"),t("studio.classic")])
        choices(\.bold,[nil,false,true],[t("studio.general"),t("studio.normal"),t("studio.bold")])
      }
      if draft.blocks.count>1 {
        Text(t("studio.rowHeight")).font(.headline)
        choices(\.space,[70,100,155],[t("studio.narrow"),t("studio.normal"),t("studio.wide")])
      }
      if draft.style(panel) != StudioStyle() {
        PlanChip(label:t("studio.resetFormat"),checked:false) { draft.setStyle(panel,StudioStyle()) }
      }
      Button(t("studio.removeContent"),role:.destructive) {
        draft=draft.removingRow(panel);finish()
      }.padding(12)
    }
  }
  @State private var revealed:String?
  @State private var lifted:String?
  @State private var destination=0
  @State private var fingerY:CGFloat=0
  @ScaledMetric(relativeTo:.body) private var rowHeight:CGFloat=52
  private var pitch:CGFloat { max(52,rowHeight)+10 }
  private var orderedRows:[String] {
    var rows=draft.blocks
    if let lifted,let from=rows.firstIndex(of:lifted),rows.indices.contains(destination),destination != from {
      rows.insert(rows.remove(at:from),at:destination)
    }
    return rows
  }
  private func drag(_ key:String,_ delta:CGFloat) {
    guard let from=draft.blocks.firstIndex(of:key),draft.blocks.count>1 else { return }
    if lifted==nil {
      revealed=nil;destination=from;lifted=key
      Haptics.impact(.light)
    }
    guard lifted==key else { return }
    fingerY=min(CGFloat(draft.blocks.count-1)*pitch,max(0,CGFloat(from)*pitch+delta))
    let target=studioSlot(fingerY/pitch,previous:destination,count:draft.blocks.count)
    if target != destination { destination=target;Haptics.selection() }
  }
  private func release(_ key:String,commit:Bool) {
    guard key==lifted else { return }
    let result=orderedRows
    withAnimation(.snappy(duration:0.22)) {
      if commit && result != draft.blocks {
        history.record(draft);draft.blocks=result;info=""
      }
      lifted=nil
    }
  }
  @GestureState private var swipe:CGSize = .zero
  @GestureState private var swiping:String?
  private let revealWidth=StudioRowAction.revealWidth
  private func removeRow(_ key:String) {
    guard draft.blocks.contains(key) else { return }
    history.record(draft)
    withAnimation(.easeOut(duration:0.2)) {
      revealed=nil
      draft=draft.removingRow(key)
    }
    info=""
  }
  private func handleRow(_ key:String,drag:CGSize?,width:CGFloat) {
    guard lifted==nil, panel.isEmpty, section==0, draft.blocks.contains(key) else { return }
    let action=StudioRowAction.resolve(drag:drag,width:width,exposed:revealed==key ? revealWidth:0,anotherOpen:revealed != nil)
    switch action {
    case .edit: open(key)
    case .close: withAnimation(.easeOut(duration:0.18)) { revealed=nil }
    case .reveal: withAnimation(.easeOut(duration:0.18)) { revealed=key }
    case .delete: removeRow(key)
    case .ignore: break
    }
  }
  private func rowInteraction(_ key:String,width:CGFloat)->some Gesture {
    let rtl=direction == .rightToLeft
    return DragGesture(minimumDistance:12,coordinateSpace:.global)
      .exclusively(before:TapGesture())
      .updating($swiping) { gesture,state,_ in
        guard case .first(let value)=gesture else { return }
        if abs(value.translation.width)>abs(value.translation.height)*1.3 { state=key }
      }
      .updating($swipe) { gesture,state,_ in
        if case .first(let value)=gesture { state=studioSwipe(value.translation,rtl:rtl) }
      }
      .onEnded { gesture in
        switch gesture {
        case .first(let value): handleRow(key,drag:studioSwipe(value.translation,rtl:rtl),width:width)
        case .second: handleRow(key,drag:nil,width:width)
        }
      }
  }
  private func rowBody(_ k:String,width:CGFloat)->some View {
    HStack(spacing:4) {
      Ionicon("reorder-three-outline",size:24,color:colors.textSecondary)
        .frame(width:44,height:50).contentShape(Rectangle())
        .accessibilityLabel(t("studio.sort"))
        .overlay {
          if draft.blocks.count>1 {
            StudioGrip(changed:{ drag(k,$0) },ended:{ release(k,commit:$0) })
          }
        }
      HStack(spacing:10) {
          Ionicon(studioIcons[k] ?? "grid-outline",size:19,color:colors.accent)
            .frame(width:34,height:34).background(colors.accentTint,in:RoundedRectangle(cornerRadius:11))
          Text((studioNames[k] ?? "")+(policy.disabled.contains(k) ? " · "+t("studio.off"):"")).font(.body.weight(.semibold))
          Spacer()
          if draft.styles?[k] != nil { Ionicon("sparkles",size:14,color:colors.accent) }
          if lifted==k {
            Text("\(destination+1) / \(draft.blocks.count)").font(.caption.bold()).foregroundStyle(colors.accent)
          } else { Ionicon(dirIcon("chevron-forward"),size:18,color:colors.textSecondary) }
        }.padding(.trailing,16).frame(height:pitch-10).contentShape(Rectangle())
        .simultaneousGesture(rowInteraction(k,width:width))
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { handleRow(k,drag:nil,width:width) }
        .accessibilityAction(named:Text(t("studio.delete"))) { removeRow(k) }
    }.background(colors.surface,in:RoundedRectangle(cornerRadius:16))
  }
  private func blockRow(_ k:String)->some View {
    let base:CGFloat=revealed==k ? revealWidth:0
    let dx=swiping==k && lifted==nil ? swipe.width:0
    return GeometryReader { geo in
      let width=geo.size.width
      let offset=max(0,min(width,base+dx))
      let ready=dx>0 && studioDeleteReady(offset,width:width)
      ZStack(alignment:.leading) {
        if offset>0 {
          Button { removeRow(k) } label:{
            HStack(spacing:5) {
              Ionicon("trash-outline",size:19,color:.white)
              Text(t(ready ? "studio.release" : "studio.delete")).font(.subheadline.bold()).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
            }.frame(width:max(revealWidth,offset)-6,height:pitch-10)
              .background(studioColor(ready ? "922034":"B63242"),in:RoundedRectangle(cornerRadius:16))
          }.buttonStyle(.plain).allowsHitTesting(revealed==k && swiping==nil)
        }
        rowBody(k,width:width).offset(x:offset)
      }.clipShape(RoundedRectangle(cornerRadius:16))
        .sensoryFeedback(.selection,trigger:ready) { _,active in active }
        .overlay { RoundedRectangle(cornerRadius:16).strokeBorder(lifted==k ? colors.accent:.clear,lineWidth:1.5).allowsHitTesting(false) }
        .shadow(color:.black.opacity(lifted==k ? 0.18:0),radius:7,y:4)
    }.frame(height:pitch-10)
  }
  private var reorderList:some View {
    let order=orderedRows
    return ZStack(alignment:.top) {
      if lifted != nil {
        RoundedRectangle(cornerRadius:16).fill(colors.accentTint)
          .frame(height:pitch-10).offset(y:CGFloat(destination)*pitch)
          .animation(.snappy(duration:0.17),value:destination)
      }
      ForEach(draft.blocks,id:\.self) { key in
        let moving=lifted==key
        let index=order.firstIndex(of:key) ?? 0
        blockRow(key)
          .offset(y:moving ? fingerY : CGFloat(index)*pitch)
          .zIndex(moving ? 2:1)
          .animation(moving ? nil : .snappy(duration:0.19),value:index)
      }
    }.frame(height:max(0,pitch*CGFloat(draft.blocks.count)-10),alignment:.top)
  }
  private var blocks:some View {
    VStack(alignment:.leading,spacing:10) {
      HStack {
        Text(t("studio.content")).font(.headline)
        Spacer()
        Text("\(draft.blocks.count) / 6").font(.subheadline.bold()).foregroundStyle(colors.accent)
      }
      if !draft.blocks.isEmpty { reorderList }
      if draft.blocks.count<6 && policy.keys.contains(where:{ !draft.blocks.contains($0) }) {
        Button { open("add") } label:{
          Text("＋  "+t("studio.addContent")).font(.headline).foregroundStyle(colors.accent)
            .frame(maxWidth:.infinity,minHeight:50).background(colors.accentTint,in:RoundedRectangle(cornerRadius:16))
        }
      }
      if !draft.blocks.isEmpty {
        Text(t(Localizer.shared.language.isRTL ? "studio.sortHintRtl" : "studio.sortHint")).font(.footnote).foregroundStyle(colors.textSecondary)
      }
    }
  }
  private func swatch(_ i:Int)->some View {
    let key=studioThemes[i]
    let selected=draft.theme==key && draft.image==nil
    let light=["cream","mint","rose"].contains(key)
    let ink=light ? studioColor("143C34"):Color.white
    let gradient=key=="auto" ? LinearGradient(colors:["104D50","284878","99465B"].map(studioColor),startPoint:.leading,endPoint:.trailing) : studioGradient(key)
    return Button { draft.theme=key;draft.image=nil } label:{
      VStack(alignment:.leading,spacing:8) {
        HStack(spacing:2) {
          if key=="auto" { Ionicon("partly-sunny-outline",size:20,color:ink) }
          else { Text("Aa").font(.system(size:17,weight:.semibold,design:.serif)) }
          Spacer(minLength:0)
          if i>2 { Ionicon("sparkles",size:14,color:studioColor(light ? "825113":"FFDA87")) }
          if selected { Ionicon("checkmark-circle",size:18,color:ink) }
        }
        Text(key=="auto" ? t("studio.autoColors") : studioTitles[i]).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
      }.foregroundStyle(ink).padding(10).background(gradient,in:RoundedRectangle(cornerRadius:15))
        .padding(4).overlay {
          if selected { RoundedRectangle(cornerRadius:19).strokeBorder(colors.accent,lineWidth:2) }
        }
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
  private var looks:some View {
    VStack(alignment:.leading,spacing:10) {
      link("color-palette-outline",t("studio.background"),draft.image==nil ? studioTitles[studioThemes.firstIndex(of:draft.theme) ?? 0] : t("studio.photo"),"theme")
      link("text-outline",t("studio.textIcons"),t(draft.serif ? "studio.classic":"studio.modern")+" · "+studioPercent(draft.scale),"type")
      link("image-outline",t("studio.photo"),draft.image==nil ? t("studio.pickGallery") : t("studio.dimValue",["percent":studioPercent(draft.opacity)]),"photo")
    }
  }
  @ViewBuilder private var themePanel:some View {
      Text(t("studio.palette")).font(.headline)
      LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:3),spacing:6) {
        ForEach(0..<9,id:\.self) { i in swatch(i) }
      }
      swatch(9)
  }
  @ViewBuilder private var typePanel:some View {
      Text(t("studio.alignPlus")).font(.headline)
      let align=["left","center","right"]
      chips([t("studio.left"),t("studio.center"),t("studio.right")],align.firstIndex(of:draft.align) ?? 1) { draft.align=align[$0] }
      Text(t("studio.font")).font(.headline)
      chips([t("studio.modern"),t("studio.classic")],draft.serif ? 1:0) { draft.serif=$0==1 }
      Text(t("studio.textSize")).font(.headline)
      chips([t("studio.small"),t("studio.normal"),t("studio.large")],[85,100,120].firstIndex(of:draft.scale) ?? 1) { draft.scale=[85,100,120][$0] }
      StudioInks(value:draft.ink,automatic:t("studio.automatic")) { draft.ink=$0 }
      PlanChip(label:t("studio.starFirst"),checked:draft.icons) { draft.icons.toggle() }
  }
  private var photoPanel:some View {
    VStack(alignment:.leading,spacing:10) {
      PhotosPicker(selection:$picker,matching:.images) {
        Text(t("studio.pickPhoto")).font(.headline).padding(12)
      }.foregroundStyle(colors.accent).onChange(of:picker) { _,item in
        guard let item else { return }
        Task {
          loading=true
          defer { loading=false;picker=nil }
          guard let bytes=try? await item.loadTransferable(type:Data.self),let image=UIImage(data:bytes),
                let small=await image.byPreparingThumbnail(ofSize:CGSize(width:900,height:900)),
                let jpeg=small.jpegData(compressionQuality:0.78) else { info="studio.photoFailed";return }
          draft.image=jpeg.base64EncodedString()
        }
      }
      if draft.image != nil {
        Text(t("studio.dimming")).font(.headline)
        chips([t("studio.dimLight"),t("studio.dimMedium"),t("studio.dimDark")],[25,45,70].firstIndex(of:draft.opacity) ?? 1) { draft.opacity=[25,45,70][$0] }
        PlanChip(label:t("studio.removePhoto"),checked:false) { draft.image=nil }
      }
    }
  }
  private func blank()->StudioDesign { StudioDesign(blocks:Array(policy.keys.prefix(3))) }
  private var library:some View {
    VStack(alignment:.leading,spacing:10) {
      InputField(label:t("studio.designName"),text:Binding(get:{ draft.name },set:{ name in
        if name != draft.name {
          var base=draft
          base.name=history.past.last?.name ?? draft.name
          if history.past.last != base || !history.future.isEmpty { history.record(draft) }
          draft.name=name
        }
      }),maxLength:36)
      Text(!access && AppControlStore.shared.snapshot.plus?.studioPlusOnly != false ? t("studio.previewFree") : t("studio.lastSaved")).foregroundStyle(colors.textSecondary)
      link("albums-outline",t("studio.templates"),"","templates")
      PlanChip(label:"＋ "+t("studio.newDesign"),checked:false) { history.record(draft);draft=blank();section=0;info="" }
      if !book.items.isEmpty { Text(t("studio.myDesigns")).font(.headline) }
      ForEach(book.items) { item in
        card(item,active:book.items.first?.id==item.id) { history.record(draft);draft=item;section=0;info="" }
      }
      if !draft.id.isEmpty {
        PlanChip(label:t(deleting ? "studio.confirmDelete":"studio.deleteDesign"),checked:false) {
          if deleting { history=StudioHistory();book.items.removeAll { $0.id==draft.id };persist();draft=book.items.first ?? blank();info="" }
          deleting.toggle()
        }
      }
    }
  }
  private var templatePanel:some View {
    VStack(alignment:.leading,spacing:10) {
      let list=policy.templates.map(\.design)+[StudioDesign(name:t("studio.tplFlow")),StudioDesign(name:t("studio.tplInspire"),theme:"cream",blocks:["date","verse"]),StudioDesign(name:t("studio.tplNight"),theme:"night",blocks:["esma","dhikr"])]
      ForEach(list.indices,id:\.self) { i in
        let item=list[i]
        let allowed=item.blocks.filter { policy.keys.contains($0) }
        if !allowed.isEmpty {
          card(item,active:false) { draft=item;draft.blocks=allowed;section=0;finish() }
        }
      }
    }
  }
  private func card(_ item:StudioDesign,active:Bool,action:@escaping ()->Void)->some View {
    let selected = !item.id.isEmpty && item.id==draft.id
    let light=["cream","rose","mint"].contains(item.theme)
    return Button(action:action) {
      HStack(spacing:12) {
        Ionicon(studioIcons[item.blocks.first ?? ""] ?? "grid-outline",size:22,color:studioColor(light ? "133E32":"FFDB93"))
          .frame(width:64,height:48).background(studioGradient(item.theme),in:RoundedRectangle(cornerRadius:12))
        VStack(alignment:.leading,spacing:4) {
          Text(item.name).font(.headline)
          Text((active ? t("studio.activeNow")+" · ":"")+item.blocks.compactMap { studioNames[$0] }.joined(separator:" · "))
            .font(.footnote).foregroundStyle(colors.textSecondary).lineLimit(1)
        }
        Spacer()
        if item.premium { Ionicon("sparkles",size:16,color:studioColor("CF9337")) }
        Ionicon(selected ? "checkmark-circle":dirIcon("chevron-forward"),size:20,color:colors.accent)
      }.padding(12).background(colors.surface,in:RoundedRectangle(cornerRadius:18))
        .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(selected ? colors.accent : colors.line) }
    }.buttonStyle(.plain)
  }
  private var tabs:some View {
    let labels=[t("studio.tabContent"),t("studio.tabLook"),t("studio.tabArchive"),t("studio.tabAi")]
    let icons=["layers-outline","color-palette-outline","albums-outline","sparkles"]
    return HStack(spacing:0) {
      ForEach(0..<(policy.ai ? 4:3),id:\.self) { i in
        let active=i==section
        let tint=active ? studioColor("FCF8E9") : colors.textSecondary
        Button {
          dismissKeyboard();section=i;info=""
        } label:{
          VStack(spacing:3) {
            Ionicon(icons[i],size:19,color:i==3 ? studioColor(active || colors.isDark ? "FFD680":"A06A13") : tint)
            Text(labels[i]).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.75)
          }.frame(maxWidth:.infinity).padding(.vertical,8)
            .background(active ? studioColor("105848") : Color.clear,in:RoundedRectangle(cornerRadius:16))
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
      }
    }.padding(4).background(colors.surface,in:RoundedRectangle(cornerRadius:20))
  }
  private var promptField:some View {
    VStack(spacing:6) {
      TextField(t("studio.promptHint"),
        text:Binding(get:{prompt},set:setPrompt),axis:.vertical)
        .lineLimit(3...5).focused($writing).submitLabel(.done).onSubmit { dismissKeyboard() }
        .font(.body).disabled(loading)
      HStack {
        Text("\(prompt.count) / 350").font(.caption).foregroundStyle(colors.textSecondary)
        Spacer()
        if !prompt.isEmpty && !loading { Button(t("studio.clear")) { setPrompt("") }.foregroundStyle(colors.textSecondary) }
      }.font(.subheadline).frame(minHeight:38)
    }.padding(.horizontal,16).padding(.vertical,12)
      .background(colors.surface,in:RoundedRectangle(cornerRadius:20))
      .overlay { RoundedRectangle(cornerRadius:20).strokeBorder(writing ? colors.accent:colors.line).allowsHitTesting(false) }
  }
  private var aiEditor:some View {
    VStack(alignment:.leading,spacing:10) {
      if !writing {
        Text(t(suggestion==nil ? "studio.aiQuestion" : "studio.reviewIdea")).font(.system(size:21,weight:.bold,design:.serif))
        if let suggestion {
          Text(suggestion.blocks.compactMap { studioNames[$0] }.joined(separator:" · ")).font(.subheadline).foregroundStyle(colors.accent)
        }
      }
      promptField
      if !writing && suggestion==nil {
        Text(t("studio.startExample")).font(.subheadline.bold()).foregroundStyle(colors.textSecondary)
        ForEach(studioExamples.indices,id:\.self) { i in
          let example=studioExamples[i]
          Button { dismissKeyboard();setPrompt(example.1) } label:{
            HStack(spacing:12) {
              Ionicon(example.2,size:21,color:studioColor("FFDF98")).frame(width:40,height:40)
                .background(studioColor(example.3),in:RoundedRectangle(cornerRadius:13))
              VStack(alignment:.leading,spacing:3) {
                Text(example.0).font(.headline)
                Text(example.1).font(.footnote).foregroundStyle(colors.textSecondary)
              }.frame(maxWidth:.infinity,alignment:.leading)
              Ionicon("arrow-up-outline",size:17,color:colors.accent)
            }.multilineTextAlignment(.leading).padding(12).background(colors.surface,in:RoundedRectangle(cornerRadius:17))
          }.buttonStyle(.plain).disabled(loading)
        }
      }
      if !writing {
        Text(t("studio.aiPrivacy")).font(.footnote).foregroundStyle(colors.textSecondary)
      }
    }
  }
  @ViewBuilder private var actions:some View {
    if !panel.isEmpty {
      if panel != "add" && panel != "templates" {
        AppButton(title:t("studio.done"),disabled:loading) { finish() }
      }
    } else if aiTab {
      if let suggestion,!writing,access {
        HStack(spacing:10) {
          AppButton(title:t("studio.renew"),variant:.outline,loading:loading) { Task { await generate() } }.frame(maxWidth:125)
          AppButton(title:t("studio.applyIdea"),disabled:loading) {
            dismissKeyboard();history.record(draft);draft=suggestion;self.suggestion=nil;section=0
            info="studio.ideaApplied"
          }
        }
      } else {
        AppButton(title:t(access ? "studio.create":"plus.explore"),loading:loading,
          disabled:loading || (access && prompt.trimmingCharacters(in:.whitespacesAndNewlines).count<3)) {
          dismissKeyboard(); Task { await generate() }
        }
      }
    } else {
      if !valid {
        Text(t(draft.blocks.isEmpty ? "studio.needContent" : draft.name.trimmingCharacters(in:.whitespaces).isEmpty ? "studio.needName" : draft.blocks.contains(where:policy.disabled.contains) ? "studio.needEnabled" : "studio.needNote"))
          .font(.footnote).foregroundStyle(colors.textSecondary)
      }
      AppButton(title:t(canSave ? "studio.saveApply":"plus.explore"),disabled:loading || !valid) {
        dismissKeyboard();save()
      }
    }
  }
  private var heading:some View {
    HStack(spacing:8) {
      if panel.isEmpty {
        Ionicon("sparkles",size:20,color:studioColor("FFDE95")).frame(width:36,height:36)
          .background(studioGradient("gold"),in:RoundedRectangle(cornerRadius:12))
      }
      else { Button(t("plus.cancel")) { finish(true) }.disabled(loading).foregroundStyle(colors.accent) }
      Text(panelTitle).lineLimit(1).minimumScaleFactor(0.72).font(.system(size:24,weight:.bold,design:.serif))
      Spacer()
      if writing { Button(t("studio.finish")) { dismissKeyboard() }.bold().foregroundStyle(colors.accent) }
      else if !aiTab,panel.isEmpty {
        if !history.past.isEmpty {
          CircleIconButton(icon:"arrow-undo-outline",accessibilityLabel:t("studio.undo")) {
            draft=history.travel(from:draft,redo:false);info=""
          }
        }
        if !history.future.isEmpty {
          CircleIconButton(icon:"arrow-redo-outline",accessibilityLabel:t("studio.redo")) {
            draft=history.travel(from:draft,redo:true);info=""
          }
        }
      }
      if panel.isEmpty { CircleIconButton(icon:"close",accessibilityLabel:t("common.close")) { dismissKeyboard();exit() } }
    }.contentShape(Rectangle()).onTapGesture { dismissKeyboard() }
  }
  @ViewBuilder private var controls:some View {
    switch panel {
    case "add": addPanel
    case "theme": themePanel
    case "type": typePanel
    case "photo": photoPanel
    case "templates": templatePanel
    case "": if section==0 { blocks } else if section==1 { looks } else if section==2 { library } else if policy.ai { aiEditor }
    default: rowPanel
    }
  }
  private func previewPage(_ format:StudioFormat,design:StudioDesign,expanded:Bool)->some View {
    GeometryReader { geo in
      let canvas=format.canvas
      let scale=max(0.01,min((geo.size.width-8)/canvas.width,(geo.size.height-12)/canvas.height))
      let factor=expanded ? min(scale,1.4) : min(scale,1.03)
      let face=StudioFace(design:design,content:.sample,date:Date())
      face.background(face.backdrop)
        .frame(width:canvas.width,height:canvas.height)
        .overlay(alignment:.top) { selection(canvas.height) }
        .overlay { RoundedRectangle(cornerRadius:22).strokeBorder(studioColor("EECA80").opacity(0.5),lineWidth:1) }
        .clipShape(RoundedRectangle(cornerRadius:22))
        .scaleEffect(factor)
        .frame(width:canvas.width*factor,height:canvas.height*factor)
        .shadow(color:.black.opacity(0.14),radius:5,y:2)
        .contentShape(Rectangle())
        .accessibilityLabel(t("studio.previewLabel",["size":format.title]))
        .onTapGesture { point in
          dismissKeyboard()
          guard !expanded,section==0,lifted==nil,
                let key=design.rowAt(point.y/factor,height:canvas.height),key != panel else { return }
          if panel.isEmpty { open(key) }
          else if draft.blocks.contains(panel) { finish();open(key) }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
    }
  }

  private func previewPager(height:CGFloat,expanded:Bool)->some View {
    let design=preview
    return VStack(spacing:4) {
      TabView(selection:$previewFormat) {
        ForEach(StudioFormat.allCases) { format in
          previewPage(format,design:design,expanded:expanded).tag(format)
        }
      }.tabViewStyle(.page(indexDisplayMode:.never))
        .frame(height:max(72,height))
      HStack(spacing:4) {
        HStack(spacing:1) {
          ForEach(StudioFormat.allCases) { format in
            let active=previewFormat==format
            Button {
              withAnimation(.easeInOut(duration:0.22)) { previewFormat=format }
            } label:{
              Text(format.title).font(.system(size:12,weight:active ? .bold:.medium))
                .foregroundStyle(active ? studioColor("FFF0C3"):colors.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.75)
                .frame(maxWidth:.infinity,minHeight:32)
                .background(active ? studioColor("105848"):.clear,in:Capsule())
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected:[])
              .frame(minWidth:format == .extraLarge ? 84:42,maxWidth:.infinity)
          }
        }.padding(3).background(colors.surface,in:Capsule())
        Button { expandedPreview.toggle() } label:{
          Ionicon(expanded ? "contract-outline":"expand-outline",size:19,color:colors.accent)
            .frame(width:40,height:40).background(colors.surface,in:Circle())
        }.buttonStyle(.plain).accessibilityLabel(t(expanded ? "studio.previewSmaller":"studio.previewLarger"))
      }.frame(maxWidth:520)
      if expanded {
        Text(t("studio.sampleNote"))
          .font(.footnote).foregroundStyle(colors.textSecondary)
        Text(t("studio.xlNote")).fixedSize(horizontal:false,vertical:true)
          .font(.caption).foregroundStyle(colors.textSecondary).multilineTextAlignment(.center)
      }
    }
  }

  @ViewBuilder private func selection(_ height:CGFloat)->some View {
    if let i=draft.blocks.firstIndex(of:panel) {
      let weights=draft.blocks.map(draft.weight)
      let unit=(height-24)/weights.reduce(0,+)
      let top=12+unit*weights.prefix(i).reduce(0,+)
      RoundedRectangle(cornerRadius:10).fill(.white.opacity(0.08))
        .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(studioColor("EDB857"),lineWidth:1.5) }
        .padding(.horizontal,6).frame(height:unit*weights[i])
        .offset(y:top).allowsHitTesting(false)
    }
  }
  var body:some View {
    GeometryReader { geo in
      VStack(spacing:10) {
        heading
        if !writing {
          if geo.size.height>535 || aiTab {
            let tall=previewFormat == .large || previewFormat == .extraLarge
            let height:CGFloat=geo.size.height>535 ? min(geo.size.height*0.31,tall ? 255:175) : 90
            previewPager(height:height,expanded:false)
              .animation(.easeInOut(duration:0.2),value:tall)
          }
          if panel.isEmpty { tabs }
          if aiTab && suggestion != nil {
            chips([t("studio.current"),t("studio.idea")],original ? 0:1) { original=$0==0 }
          }
        }
        ScrollView {
          VStack(alignment:.leading,spacing:12) {
            controls
          }.frame(maxWidth:.infinity,alignment:.leading)
        }.id(String(section)+panel).scrollDismissesKeyboard(.immediately)
          .background(Color.clear.contentShape(Rectangle()).onTapGesture { dismissKeyboard() })
        if !info.isEmpty { Text(t(info)).font(.footnote).foregroundStyle(colors.textSecondary) }
        actions
      }.padding(.horizontal,16).padding(.vertical,8).frame(maxHeight:.infinity)
    }.onAppear {
      if !initialized {
        book=StudioSync.book(id);draft=book.items.first ?? blank()
        previewFormat=StudioFormat(rawValue:draft.size) ?? .medium
        initialized=true
      }
    }.fullScreenCover(isPresented:$expandedPreview) {
      GeometryReader { geo in
        VStack(spacing:12) {
          HStack {
            Text(t("studio.previewTitle")).font(.title3.bold())
            Spacer()
            CircleIconButton(icon:"close",accessibilityLabel:t("common.close")) { expandedPreview=false }
          }
          Spacer(minLength:0)
          previewPager(height:geo.size.height-200,expanded:true)
          Spacer(minLength:0)
        }.padding(16).foregroundStyle(colors.textPrimary)
      }.background(colors.canvas.ignoresSafeArea()).environment(\.tokens,colors)
        .environment(\.layoutDirection,Localizer.shared.layoutDirection).environment(\.locale,Localizer.shared.locale)
    }.onChange(of:draft) { _,_ in
      revealed=nil;lifted=nil
      deleting=false;suggestion=nil;original=false
      if info=="studio.savedHintIos" && draft != book.items.first { info="" }
    }.onChange(of:panel) { _,_ in revealed=nil;lifted=nil }
    .onChange(of:section) { _,_ in revealed=nil;lifted=nil }
    .onChange(of:policy) { _,_ in
      suggestion=nil
      if !policy.ai && section==3 { dismissKeyboard();section=0 }
    }
  }
}
