import SwiftUI

// Salah Studio'nun Plus görünümü: gece siyahı, şampanya altını, hilalli giriş sahnesi. Android `StudioNight.kt`.

/// Studio'nun kendi renkleri; yeşil yok. Android `StudioInk`.
enum StudioInk {
  static let night=Color(hex:0x08090d)
  static let card=Color(hex:0x14151d)
  static let fill=Color(hex:0x1e1f2a)
  static let chip=Color(hex:0x292a37)
  static let ivory=Color(hex:0xfbf6ea)
  static let quiet=Color(hex:0xa5a3a8)
  static let gold=Color(hex:0xe8c88b)
  /// Altın varak: açık, orta, koyu.
  static let foil=[Color(hex:0xfff4d6),Color(hex:0xe8c88b),Color(hex:0xb98a47)]
}

extension View {
  /// Studio'nun tamamı tema ve uygulama renginden bağımsız gece görünümünde.
  func studioNight()->some View {
    let tokens=Tokens(isDark:true,style:.studio)
    return foregroundStyle(tokens.textPrimary)
      .background { StudioNightSky().ignoresSafeArea() }
      .environment(\.tokens,tokens).environment(\.colorScheme,.dark)
  }
  /// Koyu cam kart: üstten hafif ışık, ışığın geldiği köşede parlayan altın kenar.
  func studioCard(strong:Bool=false)->some View {
    let shape=RoundedRectangle(cornerRadius:22)
    return background(LinearGradient(colors:[StudioInk.fill,StudioInk.card],startPoint:.top,endPoint:.bottom),in:shape)
      .overlay {
        shape.strokeBorder(LinearGradient(colors:[StudioInk.foil[0].opacity(strong ? 0.95 : 0.5),StudioInk.gold.opacity(strong ? 0.55 : 0.12),StudioInk.gold.opacity(strong ? 0.8 : 0.22)],
          startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:strong ? 1.2 : 0.8)
      }
  }
  /// Giriş sahnesinde bölümler sırayla alttan gelir.
  func studioRise(_ stage:Int,_ index:Int)->some View {
    opacity(stage==4 ? 1 : 0).offset(y:stage==4 ? 0 : 60)
      .animation(.spring(response:0.7,dampingFraction:0.86).delay(stage==4 ? 0.42+Double(index)*0.07 : 0),value:stage)
  }
}

private struct StudioNightSky:View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var blink=false
  private func stars(_ seed:Int)->some View {
    Canvas { g,size in
      var s=Double(seed)
      func next()->Double { s=(s*16807).truncatingRemainder(dividingBy:2147483647);return s/2147483647 }
      for _ in 0..<34 {
        let x=next()*size.width,y=next()*size.height*0.55,r=0.5+next()*1.1
        g.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(StudioInk.ivory.opacity(0.75*(1-y/(size.height*0.58)))))
      }
    }
  }
  var body:some View {
    ZStack {
      LinearGradient(stops:[.init(color:Color(hex:0x1b1c2b),location:0),.init(color:Color(hex:0x0e0f17),location:0.4),.init(color:StudioInk.night,location:0.8)],
        startPoint:.top,endPoint:.bottom)
      RadialGradient(colors:[StudioInk.gold.opacity(0.13),.clear],center:.init(x:0.5,y:0.08),startRadius:0,endRadius:380)
      stars(7).opacity(blink ? 0.35 : 1)
      stars(91).opacity(blink ? 1 : 0.3)
    }.allowsHitTesting(false).accessibilityHidden(true)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration:2.8).repeatForever(autoreverses:true)) { blink=true }
      }
  }
}

/// Hilal; `phase` 0'da ince bir çizgi, 1'de dolgun. Uçları büyürken yerinde kalır.
nonisolated private struct CrescentShape:Shape {
  var phase:CGFloat
  var animatableData:CGFloat { get { phase } set { phase=newValue } }
  func path(in rect:CGRect)->Path {
    let R=min(rect.width,rect.height)/2,k=min(1,max(0.03,phase)),r=1-0.14*k,d=0.26*k
    let x=(d*d+1-r*r)/(2*d),y=sqrt(max(0,1-x*x))
    let c=CGPoint(x:rect.midX,y:rect.midY),outer=atan2(y,x),inner=atan2(y,x-d)
    var p=Path()
    p.addArc(center:c,radius:R,startAngle:.radians(outer),endAngle:.radians(2 * .pi-outer),clockwise:false)
    p.addArc(center:CGPoint(x:c.x+d*R,y:c.y),radius:r*R,startAngle:.radians(2 * .pi-inner),endAngle:.radians(inner),clockwise:true)
    p.closeSubpath()
    return p.applying(CGAffineTransform(translationX:c.x,y:c.y).rotated(by:-.pi*0.16).translatedBy(x:-c.x,y:-c.y))
  }
}

/// Yumuşak altın ışık.
struct StudioHalo:View {
  var body:some View {
    GeometryReader { geo in
      RadialGradient(colors:[StudioInk.gold.opacity(0.34),StudioInk.gold.opacity(0.1),.clear],center:.center,startRadius:0,endRadius:min(geo.size.width,geo.size.height)/2)
    }.accessibilityHidden(true)
  }
}

/// Altın hilal: doğar, üzerinden ara ara ışık geçer.
struct StudioHilal:View {
  let phase:CGFloat
  /// Işık şeridi: -1 solda, 1 sağda.
  let shine:CGFloat
  var body:some View {
    let shape=CrescentShape(phase:phase)
    shape.fill(LinearGradient(colors:StudioInk.foil,startPoint:.topLeading,endPoint:.bottomTrailing))
      .overlay {
        GeometryReader { geo in
          LinearGradient(colors:[.clear,.white.opacity(0.85),.clear],startPoint:.leading,endPoint:.trailing)
            .frame(width:geo.size.width*0.4,height:geo.size.height*1.6).rotationEffect(.degrees(24))
            .position(x:geo.size.width*(0.5+shine),y:geo.size.height/2)
        }.mask(shape)
      }
      .overlay { shape.stroke(LinearGradient(colors:[.white.opacity(0.8),StudioInk.foil[2].opacity(0.6)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.8) }
      .accessibilityHidden(true)
  }
}

/// Vitrin: hilal doğar, yükselir; altında üç gerçek tasarım ve ad açılır.
struct StudioHero:View {
  static let height:CGFloat=352
  let designs:[StudioDesign]
  let stage:Int
  let width:CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var float=false
  @State private var shine:CGFloat = -1

  private func thumb(_ design:StudioDesign,_ w:CGFloat)->some View {
    let scale=w/StudioCanvas.reference("medium").w
    return StudioThumb(design:StudioLogic.open(design),size:"medium",scale:scale)
      .overlay { RoundedRectangle(cornerRadius:22*scale).strokeBorder(LinearGradient(colors:StudioInk.foil,startPoint:.topLeading,endPoint:.bottomTrailing).opacity(0.7)) }
      .compositingGroup()
  }
  var body:some View {
    let open=stage>=2,w=min(width*0.6,260)
    VStack(spacing:4) {
      ZStack {
        ZStack {
          StudioHalo().frame(width:300,height:300).scaleEffect(float ? 1.08 : 0.94)
          StudioHilal(phase:stage>=1 ? 1 : 0,shine:shine).frame(width:108,height:108)
        }.opacity(stage>=1 ? 1 : 0)
          .scaleEffect(open ? 1 : 1.55).offset(y:open ? -76+(float ? -3 : 3) : 0)
        ForEach(Array(designs.enumerated().reversed()),id:\.offset) { i,design in
          let side:CGFloat=i==0 ? 0 : i==1 ? 1 : -1
          thumb(design,w*(i==0 ? 1 : 0.84))
            .rotationEffect(.degrees(open ? side*9 : 0))
            .offset(x:open ? side*w*0.31 : 0,y:(open ? (i==0 ? 68 : 26) : 90)+(float ? (i==0 ? -4 : 4) : 0))
            .scaleEffect(open ? 1 : 0.5).opacity(open ? 1 : 0)
            .zIndex(i==0 ? 1 : 0)
        }
      }.frame(height:260)
      Text(t("studio.workshop")).font(.system(size:10,weight:.bold)).tracking(Localizer.shared.language.isRTL ? 0 : 2.4)
        .foregroundStyle(StudioInk.gold).opacity(stage>=3 ? 1 : 0).padding(.top,10)
      Text("Salah Studio").font(.system(size:34,weight:.bold,design:.serif)).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(LinearGradient(colors:[StudioInk.ivory,StudioInk.foil[0],StudioInk.gold],startPoint:.top,endPoint:.bottom))
        .opacity(stage>=3 ? 1 : 0).offset(y:stage>=3 ? 0 : 14).accessibilityAddTraits(.isHeader)
    }.frame(height:Self.height,alignment:.top).padding(.top,26)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration:3.2).repeatForever(autoreverses:true)) { float=true }
      }
      .task {
        guard !reduceMotion else { return }
        try? await Task.sleep(for:.seconds(0.9))
        while !Task.isCancelled {
          shine = -1
          withAnimation(.easeInOut(duration:1.3)) { shine=1 }
          try? await Task.sleep(for:.seconds(6))
        }
      }
  }
}

struct StudioGoldButton:View {
  let title:String
  let action:()->Void
  var body:some View {
    Button(action:action) {
      HStack(spacing:8) {
        Ionicon("add",size:20,color:StudioInk.night)
        Text(title).font(.system(size:16,weight:.bold)).foregroundStyle(StudioInk.night)
      }.frame(maxWidth:.infinity,minHeight:52)
        .background(LinearGradient(colors:[Color(hex:0xfff4d6),Color(hex:0xe8c88b),Color(hex:0xd3a65f)],startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
        .contentShape(Capsule())
    }.buttonStyle(PressableStyle())
  }
}
