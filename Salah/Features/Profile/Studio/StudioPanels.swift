import SwiftUI
import PhotosUI

/// Parça ekleme listesi.
struct StudioAddPanel:View {
  @Environment(\.tokens) private var colors
  @Binding var session:StudioSession
  let policy:StudioPolicy
  /// Eklenince parçanın ayarı açılsın.
  let added:()->Void

  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      StudioArrangeSection(session:$session)
      let full=session.elements.count>=StudioCanvas.maxElements
      if full { Text(t("studio.pieceLimit")).font(.footnote).foregroundStyle(colors.textSecondary) }
      ForEach(StudioPieces.groups.indices,id:\.self) { i in
        let group=StudioPieces.groups[i]
        let items=group.items.filter { !policy.disabled.contains($0) }
        if !items.isEmpty {
          Text(group.title).font(.headline)
          LazyVGrid(columns:[GridItem(.adaptive(minimum:104),spacing:8)],spacing:8) {
            ForEach(items,id:\.self) { data in
              Button { add(data) } label:{ StudioPieceTile(element:element(data),title:StudioPieces.name(data),checked:false) }
                .buttonStyle(PressableStyle()).disabled(full)
            }
          }
        }
      }
    }
  }
  private func element(_ data:String)->StudioElement {
    var e=StudioElement(id:data,data:data,view:StudioCanvas.views[data]?.first ?? "text")
    if data=="times" { e.view="list" }
    if data=="event" { e.date=StudioPieces.nextRamadan() }
    if data=="note" { e.text=t("studio.yourNote") }
    return e
  }
  private func add(_ data:String) {
    let event=data=="event"
    if session.add(data,text:event ? studioText("ramadan") : nil,date:event ? StudioPieces.nextRamadan() : nil) {
      Haptics.impact(.light)
      added()
    }
  }
}

struct StudioPieceTile:View {
  @Environment(\.tokens) private var colors
  let element:StudioElement
  let title:String
  let checked:Bool
  var body:some View {
    VStack(spacing:6) {
      let design=StudioPieces.sample(element)
      let face=StudioFace(design:design,content:.sample,date:Date(),size:"small")
      face.background(face.backdrop).frame(width:96,height:64).clipShape(RoundedRectangle(cornerRadius:12))
        .environment(\.layoutDirection,.leftToRight).accessibilityHidden(true)
      Text(title).font(.footnote.weight(checked ? .bold : .medium)).foregroundStyle(checked ? colors.accent : colors.textPrimary)
        .lineLimit(2).multilineTextAlignment(.center)
    }.padding(6).frame(maxWidth:.infinity,minHeight:104)
      .background(checked ? colors.accentTint : colors.surface,in:RoundedRectangle(cornerRadius:16))
  }
}

/// Seçim yongaları; dar alanda yana kayar.
struct StudioChips<T:Equatable>:View {
  let values:[T]
  let names:[String]
  let current:T?
  let pick:(T)->Void
  var body:some View {
    ScrollView(.horizontal,showsIndicators:false) {
      HStack(spacing:6) {
        ForEach(values.indices,id:\.self) { i in
          PlanChip(label:names[i],checked:current==values[i]) { Haptics.selection();pick(values[i]) }
        }
      }
    }
  }
}

private func studioHex(_ color:Color)->String {
  var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
  UIColor(color).getRed(&r,green:&g,blue:&b,alpha:&a)
  func byte(_ v:CGFloat)->Int { Int((min(1,max(0,v))*255).rounded()) }
  return String(format:"%02X%02X%02X",byte(r),byte(g),byte(b))
}

/// Seçili parçanın ayarları; yalnız o parçada anlamı olanlar görünür.
struct StudioStylePanel:View {
  @Environment(\.tokens) private var colors
  @Binding var session:StudioSession
  let disabled:[String]

  static func hasText(_ e:StudioElement)->Bool {
    if e.data=="ornament" { return false }
    return !["ring","button","leaf","day","badge","row","list","line","boxes"].contains(e.view)
  }

  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      if let e=session.element,!disabled.contains(e.data) { settings(e) }
      else {
        Text(t("studio.selectHint")).font(.footnote).foregroundStyle(colors.textSecondary)
        ForEach(session.elements.filter { !disabled.contains($0.data) },id:\.id) { e in
          Button { Haptics.selection();session.selected=e.id } label:{
            HStack(spacing:12) {
              Ionicon(StudioPieces.icons[e.data] ?? "grid-outline",size:19,color:colors.accent)
              Text(StudioPieces.name(e.data)).font(.body.weight(.semibold))
              Spacer()
              Ionicon(dirIcon("chevron-forward"),size:18,color:colors.textSecondary)
            }.padding(.horizontal,14).frame(minHeight:48).background(colors.surface,in:RoundedRectangle(cornerRadius:16))
          }.buttonStyle(PressableStyle())
        }
      }
    }
  }

  private func title(_ s:String)->some View { Text(s).font(.headline) }
  private func field(_ e:StudioElement,_ key:String,_ get:@escaping (StudioElement)->String,
                     _ set:@escaping (inout StudioElement,String)->Void)->Binding<String> {
    Binding(get:{ get(session.element ?? e) },set:{ value in
      session.content(e.id,key+e.id) { set(&$0,String(value.prefix(80))) }
    })
  }

  @ViewBuilder private func settings(_ e:StudioElement)->some View {
    title(StudioPieces.name(e.data)).foregroundStyle(colors.accent)
    if ["note","event","counter"].contains(e.data) {
      InputField(label:t(e.data=="note" ? "studio.yourNote" : "studio.name"),
        text:field(e,"text",{ $0.text ?? "" },{ $0.text=$1.isEmpty ? nil : $1 }),maxLength:80)
    }
    if e.data=="event" {
      DatePicker(t("studio.date"),selection:Binding(
        get:{ studioDay(session.element?.date) },
        set:{ date in session.content(e.id,"date"+e.id) { $0.date=localDateString(date) } }),displayedComponents:.date)
        .tint(colors.accent).frame(minHeight:48)
    }
    if e.data=="counter" {
      Stepper(value:Binding(get:{ session.element?.goal ?? 8 },set:{ goal in session.content(e.id,"goal"+e.id) { $0.goal=goal } }),in:1...999) {
        Text(t("studio.goal")+": \(session.element?.goal ?? 8)").monospacedDigit()
      }.frame(minHeight:48)
    }
    let views=StudioCanvas.views[e.data] ?? []
    if views.count>1 {
      title(t("studio.viewTitle"))
      LazyVGrid(columns:[GridItem(.adaptive(minimum:104),spacing:8)],spacing:8) {
        ForEach(views,id:\.self) { view in
          var copy=e
          copy.view=view;copy.color=nil;copy.opacity=nil
          return Button { Haptics.selection();session.update(e.id) { $0.view=view } } label:{
            StudioPieceTile(element:copy,title:StudioPieces.view(view,of:e.data),checked:e.view==view)
          }.buttonStyle(PressableStyle()).accessibilityAddTraits(e.view==view ? .isSelected : [])
        }
      }
    }
    title(t("studio.inkColor"))
    let custom=e.color.map { !["accent","ink"].contains($0) } ?? false
    StudioChips(values:["","accent","ink"],names:[t("studio.automatic"),t("studio.accent"),t("studio.inkTone")],
      current:custom ? nil : e.color ?? "") { value in session.update(e.id) { $0.color=value.isEmpty ? nil : value } }
    ColorPicker(t("studio.custom"),selection:Binding(
      get:{ studioColor(custom ? session.element?.color ?? "FFDA87" : "FFDA87") },
      set:{ color in session.update(e.id,"color"+e.id) { $0.color=studioHex(color) } }),supportsOpacity:false).frame(minHeight:48)
    if e.data != "ornament" {
      // Kûfi yalnız dışarıdan gelen tariflerde çizilir; düzenleyicide sunulmaz.
      let fonts=StudioCanvas.fonts.filter { $0 != "kufi" }
      title(t("studio.font"))
      StudioChips(values:fonts,names:fonts.map { t("studio.font"+$0.prefix(1).uppercased()+$0.dropFirst()) },
        current:e.font ?? "sans") { value in session.update(e.id) { $0.font=value=="sans" ? nil : value } }
    }
    if Self.hasText(e) {
      PlanChip(label:t("studio.bold"),checked:e.bold==true) { Haptics.selection();session.update(e.id) { $0.bold=e.bold==true ? nil : true } }
      title(t("studio.align"))
      StudioChips(values:["left","center","right"],names:[t("studio.left"),t("studio.center"),t("studio.right")],
        current:e.align ?? "center") { value in session.update(e.id) { $0.align=value } }
    }
    title(t("studio.opacity"))
    StudioChips(values:[1,0.6,0.25],names:[t("studio.opacityFull"),t("studio.opacityHalf"),t("studio.opacityFaint")],
      current:e.opacity ?? 1) { value in session.update(e.id) { $0.opacity=value==1 ? nil : value } }
    title(t("studio.piece"))
    HStack(spacing:8) {
      arrow("arrow-back-outline","studio.moveLeft") { $0.nudge(dx:-4) }
      arrow("arrow-up-outline","studio.moveUp") { $0.nudge(dy:-4) }
      arrow("arrow-down-outline","studio.moveDown") { $0.nudge(dy:4) }
      arrow("arrow-forward-outline","studio.moveRight") { $0.nudge(dx:4) }
      Spacer(minLength:0)
      arrow("remove-outline","studio.shrink") { $0.nudge(grow:-0.1) }
      arrow("add-outline","studio.grow") { $0.nudge(grow:0.1) }
    }.environment(\.layoutDirection,.leftToRight)
    LazyVGrid(columns:[GridItem(.adaptive(minimum:104),spacing:6)],spacing:6) {
      action("studio.duplicate") { $0.duplicate() }
      action("studio.front") { $0.reorder(front:true) }
      action("studio.back") { $0.reorder(front:false) }
      action("studio.middle") { $0.center() }
    }
    AppButton(title:t("studio.delete"),variant:.danger) { Haptics.impact(.medium);session.remove() }
  }
  private func arrow(_ icon:String,_ key:String,_ apply:@escaping (inout StudioSession)->Void)->some View {
    CircleIconButton(icon:icon,size:44,accessibilityLabel:t(key)) { Haptics.selection();apply(&session) }
  }
  private func action(_ key:String,_ apply:@escaping (inout StudioSession)->Void)->some View {
    Button { Haptics.selection();apply(&session) } label:{
      Text(t(key)).font(.subheadline.weight(.medium)).foregroundStyle(colors.accent).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth:.infinity,minHeight:48).background(colors.surface,in:Capsule())
    }.buttonStyle(PressableStyle())
  }
}

private func studioDay(_ s:String?)->Date {
  let p=(s ?? "").split(separator:"-").compactMap { Int($0) }
  guard p.count==3 else { return Date() }
  return Calendar(identifier:.gregorian).date(from:DateComponents(year:p[0],month:p[1],day:p[2],hour:12)) ?? Date()
}

/// Zemin: paletler, kendi iki rengin, desen ve fotoğraf.
struct StudioBackgroundPanel:View {
  @Environment(\.tokens) private var colors
  @Binding var session:StudioSession
  let failed:()->Void
  @State private var picker:PhotosPickerItem?

  private var bg:StudioBackground { session.canvas.bg }

  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      Text(t("studio.palette")).font(.headline)
      LazyVGrid(columns:[GridItem(.adaptive(minimum:96),spacing:6)],spacing:6) {
        ForEach(StudioCanvas.palettes,id:\.self) { swatch($0) }
      }
      Text(t("studio.customColors")).font(.headline)
      color("studio.top",\.top)
      color("studio.bottom",\.bottom)
      Text(t("studio.pattern")).font(.headline)
      StudioChips(values:StudioCanvas.patterns,names:[t("studio.patNone"),t("studio.vStar"),t("studio.patRosette"),t("studio.vMosque")],
        current:bg.pattern) { value in session.change { $0.canvas?.bg.pattern=value } }
      Text(t("studio.photo")).font(.headline)
      photoButton
      if session.draft.image != nil {
        Text(t("studio.dimming")).font(.headline)
        Slider(value:Binding(get:{ Double(bg.dim) },set:{ value in session.change("dim") { $0.canvas?.bg.dim=Int(value) } }),in:0...90,step:5)
          .tint(colors.accent).accessibilityLabel(t("studio.dimming"))
        PlanChip(label:t("studio.removePhoto"),checked:false) { Haptics.selection();session.change { $0.image=nil } }
      }
    }
  }
  private var photoButton:some View {
    let title=t("studio.choosePhoto"),tint=colors.accentTint
    return PhotosPicker(selection:$picker,matching:.images) {
      Text(title).font(.headline).padding(.horizontal,18).frame(minHeight:48).background(tint,in:Capsule())
    }
      .foregroundStyle(colors.accent).onChange(of:picker) { _,item in
        guard let item else { return }
        Task {
          defer { picker=nil }
          guard let bytes=try? await item.loadTransferable(type:Data.self),let image=UIImage(data:bytes),
                let small=await image.byPreparingThumbnail(ofSize:CGSize(width:900,height:900)),
                let jpeg=small.jpegData(compressionQuality:0.78) else { failed();return }
          session.change { $0.image=jpeg.base64EncodedString() }
        }
      }
  }
  private func swatch(_ key:String)->some View {
    let selected=bg.top==nil && bg.palette==key && session.draft.image==nil
    var plain=StudioBackground()
    plain.palette=key
    let pair=StudioCanvasColors(plain,phase:"emerald",photo:false)
    let auto=key=="auto"
    return Button {
      Haptics.selection()
      session.change { d in
        d.canvas?.bg.palette=key;d.canvas?.bg.top=nil;d.canvas?.bg.bottom=nil
        d.theme=key;d.image=nil
      }
    } label:{
      Text(StudioPieces.palette(key)).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.75)
        .multilineTextAlignment(.center).foregroundStyle(auto ? studioColor("FFFAE9") : pair.ink)
        .padding(6).frame(maxWidth:.infinity,minHeight:52)
        .background(LinearGradient(colors:(auto ? ["104D50","284878","99465B"] : [pair.top,pair.bottom]).map(studioColor),
          startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:15))
        .padding(3).overlay { RoundedRectangle(cornerRadius:18).strokeBorder(selected ? colors.accent : colors.line,lineWidth:selected ? 2 : 1) }
    }.buttonStyle(PressableStyle()).accessibilityAddTraits(selected ? .isSelected : [])
  }
  private func color(_ key:String,_ path:WritableKeyPath<StudioBackground,String?>)->some View {
    let current=StudioCanvasColors(bg,phase:"emerald",photo:false)
    return ColorPicker(t(key),selection:Binding(
      get:{ studioColor(bg[keyPath:path] ?? (path == \.top ? current.top : current.bottom)) },
      set:{ color in
        session.change("bg"+key) { d in
          var next=d.canvas?.bg ?? StudioBackground()
          next.top=next.top ?? current.top
          next.bottom=next.bottom ?? current.bottom
          next[keyPath:path]=studioHex(color)
          d.canvas?.bg=next
          d.image=nil
        }
      }),supportsOpacity:false).frame(minHeight:48)
  }
}

/// Üç hazır dizilim ve boyu otomatiğe döndürme.
struct StudioArrangeSection:View {
  @Environment(\.tokens) private var colors
  @Binding var session:StudioSession
  var body:some View {
    let many=session.elements.count>1
    if many || session.canAuto {
      VStack(alignment:.leading,spacing:8) {
        if many {
          Text(t("studio.arrange")).font(.headline)
          StudioChips(values:[0,1,2],names:[t("studio.arrangeStack"),t("studio.arrangeLead"),t("studio.arrangeAlt")],current:nil) {
            session.arrange($0)
          }
        }
        if session.canAuto {
          PlanChip(label:t("studio.autoLayout"),checked:false) { Haptics.selection();session.autoLayout() }
        }
      }
    }
  }
}
