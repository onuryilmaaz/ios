import SwiftUI

/// Tasarımlarım ve hazır tasarımlar.
struct StudioLibrary:View {
  enum Action {
    case new,open(StudioDesign),template(StudioDesign),rename(StudioDesign,String),duplicate(StudioDesign),makeDefault(StudioDesign),delete(StudioDesign)
  }
  @Environment(\.tokens) private var colors
  let items:[StudioDesign]
  let policy:StudioPolicy
  let exit:()->Void
  let act:(Action)->Void
  @State private var renaming:String?
  @State private var name=""

  var body:some View {
    VStack(spacing:10) {
      HStack {
        Text("Salah Studio").font(.system(size:24,weight:.bold,design:.serif))
        Spacer()
        CircleIconButton(icon:"close",size:44,accessibilityLabel:t("common.close")) { exit() }
      }
      ScrollView {
        VStack(alignment:.leading,spacing:12) {
          Text(t("studio.myDesigns")).font(.headline)
          if items.isEmpty { Text(t("studio.noDesigns")).font(.subheadline).foregroundStyle(colors.textSecondary) }
          LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:10,alignment:.top)],spacing:10) {
            ForEach(Array(items.enumerated()),id:\.element.id) { i,item in card(item,first:i==0) }
          }
          AppButton(title:t("studio.newDesign")) { Haptics.impact(.light);act(.new) }
          Text(t("studio.templates")).font(.headline).padding(.top,6)
          StudioTemplateGrid(policy:policy) { Haptics.selection();act(.template($0)) }
          Text(t("studio.previewNote")).font(.footnote).foregroundStyle(colors.textSecondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
      }.scrollDismissesKeyboard(.interactively)
    }.padding(.horizontal,16).padding(.vertical,8)
  }

  private func commit(_ item:StudioDesign) {
    act(.rename(item,name));renaming=nil
  }
  private func card(_ item:StudioDesign,first:Bool)->some View {
    VStack(spacing:6) {
      Button { Haptics.selection();act(.open(item)) } label:{
        StudioFrame(design:item.removing(disabled:policy.disabled))
      }.buttonStyle(PressableStyle()).accessibilityLabel(item.name+(first ? ", "+t("studio.defaultBadge") : ""))
      if renaming==item.id {
        InputField(label:t("studio.designName"),text:$name,maxLength:36,autofocus:true)
          .onSubmit { commit(item) }
        AppButton(title:t("common.save")) { Haptics.impact(.medium);commit(item) }
      } else {
        HStack(spacing:4) {
          VStack(alignment:.leading,spacing:2) {
            Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if first { Text(t("studio.defaultBadge")).font(.caption.weight(.bold)).foregroundStyle(colors.gold) }
          }
          Spacer(minLength:0)
          Menu {
            Button(t("studio.edit")) { act(.open(item)) }
            Button(t("studio.rename")) { name=item.name;renaming=item.id }
            Button(t("studio.duplicate")) { act(.duplicate(item)) }
            if !first { Button(t("studio.makeDefault")) { act(.makeDefault(item)) } }
            Button(t("studio.delete"),role:.destructive) { act(.delete(item)) }
          } label:{
            Ionicon("ellipsis-horizontal",size:20,color:colors.accent).frame(width:44,height:44).contentShape(Rectangle())
          }.accessibilityLabel(t("studio.options")+", "+item.name)
        }
      }
    }.padding(8).background(colors.surface,in:RoundedRectangle(cornerRadius:22))
      .overlay { RoundedRectangle(cornerRadius:22).strokeBorder(first ? colors.gold : colors.line) }
  }
}

/// Sabit yükseklikte ortalanmış gerçek çizim.
struct StudioFrame:View {
  let design:StudioDesign
  var height:CGFloat=104
  /// nil: tasarımın kendi boyu.
  var size:String?
  var body:some View {
    GeometryReader { geo in
      let opened=StudioLogic.open(design),size=size ?? StudioLogic.mainSize(opened),c=StudioCanvas.reference(size)
      StudioThumb(design:opened,size:size,scale:max(0.01,min(geo.size.width/c.w,geo.size.height/c.h)))
        .frame(width:geo.size.width,height:geo.size.height)
    }.frame(height:height).contentShape(Rectangle()).allowsHitTesting(true)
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
            StudioFrame(design:list[i].design)
            Text(list[i].name).font(.footnote.weight(.semibold)).lineLimit(1)
          }.padding(8).frame(maxWidth:.infinity).background(colors.surface,in:RoundedRectangle(cornerRadius:22))
        }.buttonStyle(PressableStyle())
      }
    }
  }
}
