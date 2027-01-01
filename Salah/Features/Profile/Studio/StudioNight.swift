import SwiftUI

// Salah Studio'nun Plus görünümü: gece zümrüdü, altın, giriş sahnesi. Android `StudioNight.kt`.

extension View {
  /// Studio'nun tamamı tema ve uygulama renginden bağımsız gece görünümünde.
  func studioNight()->some View {
    let tokens=Tokens(isDark:true,style:.studio)
    return foregroundStyle(tokens.textPrimary)
      .background { StudioNightSky().ignoresSafeArea() }
      .environment(\.tokens,tokens).environment(\.colorScheme,.dark)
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
        g.fill(Path(ellipseIn:CGRect(x:x-r,y:y-r,width:r*2,height:r*2)),with:.color(PlusInk.ivory.opacity(0.75*(1-y/(size.height*0.58)))))
      }
    }
  }
  var body:some View {
    ZStack {
      LinearGradient(stops:[.init(color:Color(hex:0x0d4a43),location:0),.init(color:Color(hex:0x07302d),location:0.38),.init(color:PlusInk.night,location:0.75)],
        startPoint:.top,endPoint:.bottom)
      LearnPatternTile(color:PlusInk.gold,opacity:0.035)
      stars(7).opacity(blink ? 0.35 : 1)
      stars(91).opacity(blink ? 1 : 0.3)
    }.allowsHitTesting(false).accessibilityHidden(true)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration:2.8).repeatForever(autoreverses:true)) { blink=true }
      }
  }
}

nonisolated private struct StudioWeb:Shape {
  /// Köşe atlama adımı: 3 yıldız, 2 iki kare, 1 sekizgen.
  let skip:Int,radius:CGFloat
  func path(in rect:CGRect)->Path {
    var p=Path()
    let R=min(rect.width,rect.height)/2*radius
    func point(_ i:Int)->CGPoint {
      let a=CGFloat(i)*(.pi/4)-(.pi/2)
      return CGPoint(x:rect.midX+R*cos(a),y:rect.midY+R*sin(a))
    }
    for start in 0..<(skip==2 ? 2 : 1) {
      p.move(to:point(start))
      for i in 1...(skip==2 ? 4 : 8) { p.addLine(to:point(start+i*skip)) }
    }
    return p
  }
}

/// Sekiz köşeli yıldız ağı; `progress` ile kendini çizer.
struct StudioOrnament:View {
  var progress:CGFloat
  var body:some View {
    ZStack {
      StudioWeb(skip:3,radius:0.98).trim(from:0,to:progress).stroke(PlusInk.gold,style:StrokeStyle(lineWidth:1.4,lineJoin:.round))
      StudioWeb(skip:2,radius:0.98).trim(from:0,to:progress).stroke(PlusInk.gold.opacity(0.6),style:StrokeStyle(lineWidth:0.9,lineJoin:.round))
      StudioWeb(skip:1,radius:0.98).trim(from:0,to:progress).stroke(PlusInk.gold.opacity(0.45),style:StrokeStyle(lineWidth:0.8,lineJoin:.round))
      StudioWeb(skip:3,radius:0.53).trim(from:0,to:progress).stroke(PlusInk.gold.opacity(0.5),style:StrokeStyle(lineWidth:0.8,lineJoin:.round))
      ForEach(0..<8,id:\.self) { i in
        GeometryReader { geo in
          let a=CGFloat(i)*(.pi/4)-(.pi/2),R=min(geo.size.width,geo.size.height)/2*0.98
          Circle().fill(PlusInk.gold).frame(width:5,height:5).scaleEffect(progress)
            .position(x:geo.size.width/2+R*cos(a),y:geo.size.height/2+R*sin(a))
        }
      }
    }.accessibilityHidden(true)
  }
}

/// Vitrin: yıldızın önünde üç gerçek tasarım ve ad.
struct StudioHero:View {
  static let height:CGFloat=318
  let designs:[StudioDesign]
  let stage:Int
  let width:CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var turn=false
  @State private var float=false

  private func thumb(_ design:StudioDesign,_ w:CGFloat)->some View {
    let scale=w/StudioCanvas.reference("medium").w
    return StudioThumb(design:StudioLogic.open(design),size:"medium",scale:scale)
      .overlay { RoundedRectangle(cornerRadius:22*scale).strokeBorder(PlusInk.gold.opacity(0.55)) }
      .compositingGroup()
  }
  var body:some View {
    let open=stage>=2,w=min(width*0.6,260)
    VStack(spacing:4) {
      ZStack {
        StudioOrnament(progress:stage>=1 ? 1 : 0).frame(width:226,height:226)
          .rotationEffect(.degrees(turn ? 360 : 0)).opacity(stage==4 ? 0.4 : 0.95)
        ForEach(Array(designs.enumerated().reversed()),id:\.offset) { i,design in
          let side:CGFloat=i==0 ? 0 : i==1 ? 1 : -1
          thumb(design,w*(i==0 ? 1 : 0.84))
            .rotationEffect(.degrees(open ? side*10 : 0))
            .offset(x:open ? side*w*0.3 : 0,y:(open ? (i==0 ? 20 : -34) : 20)+(float ? (i==0 ? -4 : 4) : 0))
            .scaleEffect(open ? 1 : 0.2).opacity(open ? 1 : 0)
            .zIndex(i==0 ? 1 : 0)
        }
      }.frame(height:226)
      Text(t("studio.workshop")).font(.system(size:10,weight:.bold)).tracking(Localizer.shared.language.isRTL ? 0 : 2.4)
        .foregroundStyle(PlusInk.gold).opacity(stage>=3 ? 1 : 0).padding(.top,10)
      Text("Salah Studio").font(.system(size:34,weight:.bold,design:.serif)).foregroundStyle(PlusInk.ivory).lineLimit(1).minimumScaleFactor(0.7)
        .opacity(stage>=3 ? 1 : 0).offset(y:stage>=3 ? 0 : 14).accessibilityAddTraits(.isHeader)
    }.frame(height:Self.height,alignment:.top).padding(.top,26)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(.linear(duration:90).repeatForever(autoreverses:false)) { turn=true }
        withAnimation(.easeInOut(duration:3.2).repeatForever(autoreverses:true)) { float=true }
      }
  }
}

struct StudioGoldButton:View {
  let title:String
  let action:()->Void
  var body:some View {
    Button(action:action) {
      HStack(spacing:8) {
        Ionicon("add",size:20,color:PlusInk.night)
        Text(title).font(.system(size:16,weight:.bold)).foregroundStyle(PlusInk.night)
      }.frame(maxWidth:.infinity,minHeight:52)
        .background(LinearGradient(colors:[Color(hex:0xfff1c1),Color(hex:0xf8c164)],startPoint:.leading,endPoint:.trailing),in:Capsule())
        .contentShape(Capsule())
    }.buttonStyle(PressableStyle())
  }
}
