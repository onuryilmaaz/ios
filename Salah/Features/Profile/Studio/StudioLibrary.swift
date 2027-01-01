import SwiftUI

/// Tasarımlarım ve hazır tasarımlar.
struct StudioLibrary:View {
  enum Action {
    case new,open(StudioDesign),template(StudioDesign),rename(StudioDesign,String),duplicate(StudioDesign),makeDefault(StudioDesign),delete(StudioDesign)
  }
  @Environment(\.tokens) private var colors
  #if DEBUG
  /// `plus-studio:menu`: ekran görüntüsü için ikinci tasarımın seçenekleri açılır.
  static var debugMenu=false
  #endif
  let items:[StudioDesign]
  let policy:StudioPolicy
  /// Kayıtlı tasarımlar okundu; sahne onlarla başlar.
  let ready:Bool
  @Binding var entered:Bool
  let exit:()->Void
  let act:(Action)->Void
  /// Seçenek sayfası; seçilen iş sayfa kapanınca yapılır (onay penceresi ve ad sayfası üst üste binmesin).
  @State private var menu:StudioDesign?
  @State private var picked:(()->Void)?
  @State private var renaming:StudioDesign?

  /// 0 boş, 1 yıldız çizilir, 2 tasarımlar açılır, 3 başlık, 4 yerine oturdu.
  @State private var stage=0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Sahnenin tamamı uygulama açılışı başına bir kez; sonra kısası.
  private static var played=false

  /// Kayıtlılar; üçten azsa renkleri farklı hazır tasarımlarla tamamlanır.
  private var showcase:[StudioDesign] {
    var list=items.prefix(3).map { $0.removing(disabled:policy.disabled) }
    func palette(_ d:StudioDesign)->String { d.canvas?.bg.palette ?? d.theme }
    for design in StudioPieces.templates(policy).map(\.design) where list.count<3 && !list.contains(where:{ palette($0)==palette(design) }) { list.append(design) }
    return list
  }
  private func step(_ value:Int,_ animation:Animation?) { if stage<value { withAnimation(animation) { stage=value } } }
  private func enter() async {
    guard ready,stage<4 else { return }
    if entered || reduceMotion { stage=4;entered=true;return }
    let full = !Self.played
    Self.played=true
    func wait(_ seconds:Double) async->Bool { (try? await Task.sleep(for:.seconds(full ? seconds : seconds*0.35))) != nil && stage<4 }
    guard await wait(0.25) else { return }
    step(1,.easeInOut(duration:full ? 1.1 : 0.5))
    guard await wait(0.6) else { return }
    Haptics.impact(.light)
    step(2,.spring(response:0.75,dampingFraction:0.72))
    guard await wait(0.5) else { return }
    step(3,.easeOut(duration:0.5))
    guard await wait(1) else { return }
    settle()
  }
  private func settle() {
    step(4,.spring(response:0.8,dampingFraction:0.88));entered=true
  }

  var body:some View {
    GeometryReader { geo in
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          StudioHero(designs:showcase,stage:stage,width:min(geo.size.width,440))
            .frame(maxWidth:.infinity)
            .scaleEffect(stage<4 ? 1.08 : 1)
            .offset(y:stage<4 ? max(0,(geo.size.height-StudioHero.height)/2-20) : 0)
            .zIndex(1)
          Group {
            StudioGoldButton(title:t("studio.newDesign")) { Haptics.impact(.light);act(.new) }.studioRise(stage,0)
            section(t("studio.myDesigns")).studioRise(stage,1)
            Text(t(items.isEmpty ? "studio.noDesigns" : "studio.pickHint")).font(.footnote).foregroundStyle(colors.textSecondary)
              .fixedSize(horizontal:false,vertical:true).studioRise(stage,1)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:10,alignment:.top)],spacing:10) {
              ForEach(Array(items.enumerated()),id:\.element.id) { i,item in card(item,first:i==0) }
            }.studioRise(stage,2)
            section(t("studio.templates")).padding(.top,8).studioRise(stage,3)
            StudioTemplateGrid(policy:policy) { Haptics.selection();act(.template($0)) }.studioRise(stage,4)
          }.allowsHitTesting(stage==4)
        }.padding(.horizontal,16).padding(.bottom,16)
      }.scrollIndicators(.hidden).scrollDisabled(stage<4)
        .overlay {
          if stage<4 { Color.clear.contentShape(Rectangle()).onTapGesture { settle() }.accessibilityHidden(true) }
        }
        .overlay(alignment:.topTrailing) {
          CircleIconButton(icon:"close",size:44,accessibilityLabel:t("common.close")) { exit() }.padding(.trailing,16).padding(.top,8)
        }
    }.task(id:ready) { await enter() }
      .sheet(item:$menu,onDismiss:{ let run=picked;picked=nil;run?() }) { item in
        let options=options(item)
        AppOptionSheet(title:item.name,options:options) { id in picked={ choose(id,item) } }
          .environment(\.tokens,colors)
          .presentationDetents([.height(CGFloat(options.count)*58+90)]).presentationDragIndicator(.visible)
      }
      #if DEBUG
      .task(id:items.count) { try? await Task.sleep(for:.seconds(1));if Self.debugMenu { menu=items.last } }
      #endif
      .sheet(item:$renaming) { item in
        StudioRenameSheet(name:item.name) { act(.rename(item,$0)) }
          .environment(\.tokens,colors)
          .presentationDetents([.height(240)]).presentationDragIndicator(.visible)
      }
  }

  private func section(_ title:String)->some View {
    HStack(spacing:10) {
      Text(title).font(.system(size:19,weight:.semibold,design:.serif)).foregroundStyle(colors.textPrimary).accessibilityAddTraits(.isHeader)
      Rectangle().fill(colors.gold.opacity(0.3)).frame(height:1)
    }.padding(.top,6)
  }
  private func options(_ item:StudioDesign)->[AppOption<String>] {
    var list=[AppOption(id:"edit",title:t("studio.edit"),icon:"create-outline"),
      AppOption(id:"rename",title:t("studio.rename"),icon:"text-outline"),
      AppOption(id:"duplicate",title:t("studio.duplicate"),icon:"copy-outline")]
    if item.id != items.first?.id { list.append(AppOption(id:"default",title:t("studio.makeDefault"),icon:"star-outline")) }
    return list+[AppOption(id:"delete",title:t("studio.delete"),icon:"trash-outline",destructive:true)]
  }
  private func choose(_ id:String,_ item:StudioDesign) {
    switch id {
    case "edit": act(.open(item))
    case "rename": renaming=item
    case "duplicate": act(.duplicate(item))
    case "default": act(.makeDefault(item))
    default: act(.delete(item))
    }
  }
  private func card(_ item:StudioDesign,first:Bool)->some View {
    VStack(spacing:6) {
      Button { Haptics.selection();act(.open(item)) } label:{
        StudioFrame(design:item.removing(disabled:policy.disabled),height:nil,size:"medium")
      }.buttonStyle(PressableStyle()).accessibilityLabel(item.name+(first ? ", "+t("studio.defaultBadge") : ""))
      HStack(spacing:4) {
        VStack(alignment:.leading,spacing:2) {
          Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
          if first { Text(t("studio.defaultBadge")).font(.caption.weight(.bold)).foregroundStyle(colors.gold) }
        }
        Spacer(minLength:0)
        Button { Haptics.impact(.light);menu=item } label:{
          Ionicon("ellipsis-horizontal",size:20,color:colors.accent).frame(width:44,height:44).contentShape(Rectangle())
        }.buttonStyle(PressableStyle()).accessibilityLabel(t("studio.options")+", "+item.name)
      }
    }.padding(8).background(colors.surface,in:RoundedRectangle(cornerRadius:22))
      .overlay { RoundedRectangle(cornerRadius:22).strokeBorder(first ? colors.gold : colors.line) }
  }
}

private struct StudioRenameSheet:View {
  @Environment(\.tokens) private var colors
  @Environment(\.dismiss) private var dismiss
  @State var name:String
  let save:(String)->Void
  private var valid:Bool { !name.trimmingCharacters(in:.whitespaces).isEmpty }
  private func commit() { guard valid else { return };Haptics.impact(.medium);save(name);dismiss() }
  var body:some View {
    VStack(spacing:14) {
      Text(t("studio.rename")).font(.system(size:17,weight:.semibold)).foregroundStyle(colors.textPrimary).accessibilityAddTraits(.isHeader)
      InputField(label:t("studio.designName"),text:$name,maxLength:36,autofocus:true).onSubmit(commit)
      AppButton(title:t("common.save")) { commit() }.disabled(!valid).opacity(valid ? 1 : 0.5)
      Spacer(minLength:0)
    }.padding(.horizontal,16).padding(.top,24).background(colors.canvas.ignoresSafeArea()).presentationBackground(colors.canvas)
  }
}

/// Ortalanmış gerçek çizim. Listelerde bütün tasarımlar orta boyda gösterilir ki kartlar aynı ölçüde dursun.
struct StudioFrame:View {
  let design:StudioDesign
  /// nil: genişliğe göre, boyun en boy oranında.
  var height:CGFloat?=104
  /// nil: tasarımın kendi boyu.
  var size:String?
  private var ratio:CGFloat {
    let c=StudioCanvas.reference(size ?? StudioLogic.mainSize(StudioLogic.open(design)))
    return c.w/c.h
  }
  var body:some View {
    if let height { picture.frame(height:height) } else { picture.aspectRatio(ratio,contentMode:.fit) }
  }
  private var picture:some View {
    GeometryReader { geo in
      let opened=StudioLogic.open(design),size=size ?? StudioLogic.mainSize(opened),c=StudioCanvas.reference(size)
      StudioThumb(design:opened,size:size,scale:max(0.01,min(geo.size.width/c.w,geo.size.height/c.h)))
        .frame(width:geo.size.width,height:geo.size.height)
    }.contentShape(Rectangle()).allowsHitTesting(true)
  }
}

struct StudioTemplateGrid:View {
  @Environment(\.tokens) private var colors
  let policy:StudioPolicy
  let pick:(StudioDesign)->Void
  var body:some View {
    let list=StudioPieces.templates(policy)
    LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:10,alignment:.top)],spacing:10) {
      ForEach(list.indices,id:\.self) { i in
        Button { pick(list[i].design) } label:{
          VStack(spacing:6) {
            StudioFrame(design:list[i].design,height:nil,size:"medium")
            Text(list[i].name).font(.footnote.weight(.semibold)).lineLimit(1)
          }.padding(8).frame(maxWidth:.infinity).background(colors.surface,in:RoundedRectangle(cornerRadius:22))
            .overlay { RoundedRectangle(cornerRadius:22).strokeBorder(colors.line) }
        }.buttonStyle(PressableStyle())
      }
    }
  }
}
