import SwiftUI

/// Tuvalin düzenlenebilir hali: gerçek çizim, üstünde dokunma kutuları. Arayüz yönünden bağımsızdır (aynalanmaz).
struct StudioCanvasStage:View {
  @Environment(\.tokens) private var colors
  @Binding var session:StudioSession
  let disabled:[String]
  @State private var guides=StudioGuides()
  @State private var start:StudioBox?
  @State private var moved=false
  @State private var date=Date()

  private var shown:[StudioElement] { session.elements.filter { !disabled.contains($0.data) } }

  var body:some View {
    GeometryReader { geo in
      let c=StudioCanvas.reference(session.size)
      let scale=max(0.01,min(geo.size.width/c.w,geo.size.height/c.h,1.5))
      let width=c.w*scale,height=c.h*scale
      ZStack(alignment:.topLeading) {
        StudioThumb(design:preview,size:session.size,scale:scale,date:date)
          .accessibilityHidden(true)
          .contentShape(Rectangle())
          .onTapGesture { session.selected=nil }
        ForEach(shown,id:\.id) { e in target(e,scale:scale) }
        if let e=session.element,!disabled.contains(e.data) { outline(e,scale:scale) }
        if let x=guides.x {
          Rectangle().fill(colors.gold).frame(width:1,height:height).offset(x:x*scale).allowsHitTesting(false)
        }
        if let y=guides.y {
          Rectangle().fill(colors.gold).frame(width:width,height:1).offset(y:y*scale).allowsHitTesting(false)
        }
      }
      .frame(width:width,height:height,alignment:.topLeading)
      .frame(width:geo.size.width,height:geo.size.height)
    }
    .environment(\.layoutDirection,.leftToRight)
    .accessibilityElement(children:.contain)
    .accessibilityLabel(t("studio.canvasLabel"))
  }

  private var preview:StudioDesign {
    var copy=session.draft
    copy.canvas?.layouts=[session.size:shown]
    return copy
  }

  private func others(_ id:String)->[StudioElement] { shown.filter { $0.id != id } }

  private func drag(_ id:String,scale:CGFloat,resizing:Bool)->some Gesture {
    DragGesture(minimumDistance:0,coordinateSpace:.global)
      .onChanged { value in
        if start==nil {
          guard let e=session.elements.first(where:{ $0.id==id }) else { return }
          session.selected=id
          start=StudioLogic.box(e,session.size)
          moved=false
          Haptics.selection()
        }
        guard let start else { return }
        let dx=value.translation.width/scale,dy=value.translation.height/scale
        if !moved && hypot(value.translation.width,value.translation.height)<3 { return }
        moved=true
        session.beginDrag()
        let result=resizing ? StudioLogic.resize(start,dx:dx,dy:dy,size:session.size,others:others(id))
          : StudioLogic.move(start,dx:dx,dy:dy,size:session.size,others:others(id))
        if result.guides != guides && (result.guides.x != nil || result.guides.y != nil) { Haptics.selection() }
        guides=result.guides
        session.drag(id,to:result.box)
      }
      .onEnded { _ in finish() }
  }
  private func finish() {
    session.endDrag()
    start=nil;guides=StudioGuides()
  }

  private func target(_ e:StudioElement,scale:CGFloat)->some View {
    let b=StudioLogic.box(e,session.size)
    // Küçük parçada da dokunma hedefi 44 nokta.
    let w=max(44,b.w*scale),h=max(44,b.h*scale)
    return Color.clear.frame(width:w,height:h).contentShape(Rectangle())
      .gesture(drag(e.id,scale:scale,resizing:false))
      .offset(x:(b.x+b.w/2)*scale-w/2,y:(b.y+b.h/2)*scale-h/2)
      .accessibilityElement()
      .accessibilityLabel(StudioPieces.name(e.data))
      .accessibilityAddTraits(session.selected==e.id ? [.isButton,.isSelected] : .isButton)
      .accessibilityAction { session.selected=e.id }
      .accessibilityAction(named:Text(t("studio.moveLeft"))) { act(e.id) { $0.nudge(dx:-4) } }
      .accessibilityAction(named:Text(t("studio.moveRight"))) { act(e.id) { $0.nudge(dx:4) } }
      .accessibilityAction(named:Text(t("studio.moveUp"))) { act(e.id) { $0.nudge(dy:-4) } }
      .accessibilityAction(named:Text(t("studio.moveDown"))) { act(e.id) { $0.nudge(dy:4) } }
      .accessibilityAction(named:Text(t("studio.grow"))) { act(e.id) { $0.nudge(grow:0.1) } }
      .accessibilityAction(named:Text(t("studio.shrink"))) { act(e.id) { $0.nudge(grow:-0.1) } }
      .accessibilityAction(named:Text(t("studio.delete"))) { act(e.id) { $0.remove() } }
  }
  private func act(_ id:String,_ apply:(inout StudioSession)->Void) {
    session.selected=id
    apply(&session)
    Haptics.selection()
  }

  @ViewBuilder private func outline(_ e:StudioElement,scale:CGFloat)->some View {
    let b=StudioLogic.box(e,session.size)
    RoundedRectangle(cornerRadius:6).strokeBorder(colors.gold,lineWidth:1.5)
      .frame(width:b.w*scale,height:b.h*scale).offset(x:b.x*scale,y:b.y*scale).allowsHitTesting(false)
    Circle().fill(colors.gold).frame(width:16,height:16)
      .frame(width:44,height:44).contentShape(Circle())
      .gesture(drag(e.id,scale:scale,resizing:true))
      .offset(x:(b.x+b.w)*scale-22,y:(b.y+b.h)*scale-22)
      .accessibilityHidden(true)
  }
}

/// Tasarımın bir boyunun örnek verili çizimi (kütüphane, tuval, şablon).
struct StudioThumb:View {
  let design:StudioDesign
  let size:String
  let scale:CGFloat
  var date=Date()
  var body:some View {
    let c=StudioCanvas.reference(size)
    let face=StudioFace(design:design,content:.sample,date:date,size:size)
    face.background(face.backdrop)
      .frame(width:c.w,height:c.h)
      .clipShape(RoundedRectangle(cornerRadius:22))
      .scaleEffect(scale,anchor:.topLeading)
      .frame(width:c.w*scale,height:c.h*scale,alignment:.topLeading)
      .environment(\.layoutDirection,.leftToRight)
  }
}
