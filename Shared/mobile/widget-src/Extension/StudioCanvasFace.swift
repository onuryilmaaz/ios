import SwiftUI
import UIKit
#if SALAH_WIDGET
import AppIntents
#endif

// Studio 2 tuval çizimi (prototipteki `draw1`). Uygulama önizlemesi ve widget aynı kodu kullanır.
// Yerleşim fizikseldir: sağdan sola dillerde aynalanmaz.

private let studioCanvasPalette:[String:String]=Dictionary(uniqueKeysWithValues:zip(studioThemes,studioPalette))
  .merging(["dawn":"473A6A 2A1E4A","mihrab":"67303F 3F1420","white":"FFFFFF EDF1EE","sea":"2E8A8A 12404F"]) { a,_ in a }

struct StudioCanvasColors {
  let top,bottom:String
  let light:Bool
  init(_ bg:StudioBackground,phase:String,photo:Bool) {
    let key=bg.palette=="auto" ? phase : bg.palette
    if let t=bg.top,let b=bg.bottom {
      top=t;bottom=b
      let n=Int(t,radix:16) ?? 0
      let luma=Double(n>>16)*0.3+Double((n>>8)&255)*0.59+Double(n&255)*0.11
      light=luma>150 && !photo
    } else {
      let pair=(studioCanvasPalette[key] ?? studioPalette[0]).split(separator:" ").map(String.init)
      top=pair[0];bottom=pair[1]
      light=["cream","mint","rose","white"].contains(key) && !photo
    }
  }
  var ink:Color { studioColor(light ? "15382F":"FFFAE9") }
  var accent:Color { studioColor(light ? "805825":"FFDA87") }
}

// MARK: - Şekiller

nonisolated private struct StudioMosque:Shape {
  func path(in r:CGRect)->Path {
    var p=Path()
    func pt(_ x:Double,_ y:Double)->CGPoint { CGPoint(x:r.minX+r.width*x/100,y:r.minY+r.height*y/60) }
    p.move(to:pt(0,60))
    for (x,y) in [(0.0,46.0),(8,46),(8,16),(11,5),(14,16),(14,46),(24,46),(24,40)] { p.addLine(to:pt(x,y)) }
    p.addQuadCurve(to:pt(49,13),control:pt(25,21))
    p.addLine(to:pt(50,6));p.addLine(to:pt(51,13))
    p.addQuadCurve(to:pt(76,40),control:pt(75,21))
    for (x,y) in [(76.0,46.0),(86,46),(86,16),(89,5),(92,16),(92,46),(100,46),(100,60)] { p.addLine(to:pt(x,y)) }
    p.closeSubpath()
    return p
  }
}
/// Üst üste iki kare: sekiz köşeli yıldız. `z` kutunun kısa kenarı.
nonisolated private struct StudioStar:Shape {
  func path(in r:CGRect)->Path {
    let side=min(r.width,r.height)*0.75
    let square=Path(CGRect(x:-side/2,y:-side/2,width:side,height:side))
    let center=CGAffineTransform(translationX:r.midX,y:r.midY)
    var p=square.applying(center)
    p.addPath(square.applying(CGAffineTransform(rotationAngle:.pi/4).concatenating(center)))
    return p
  }
}
nonisolated private struct StudioCrescent:Shape {
  func path(in r:CGRect)->Path {
    let z=min(r.width,r.height),c=CGPoint(x:r.midX,y:r.midY)
    let outer=Path(ellipseIn:CGRect(x:c.x-z*0.47,y:c.y-z*0.45,width:z*0.9,height:z*0.9))
    let inner=Path(ellipseIn:CGRect(x:c.x-z*0.22,y:c.y-z*0.42,width:z*0.72,height:z*0.84))
    return Path(outer.cgPath.subtracting(inner.cgPath))
  }
}

// MARK: - Zemin

struct StudioCanvasBackdrop:View {
  let canvas:StudioCanvas
  let phase:String
  let image:String?
  var body:some View {
    // Fotoğraf yerleşim her ölçüldüğünde yeniden çözülmesin.
    let photo=image.flatMap { Data(base64Encoded:$0) }.flatMap { UIImage(data:$0) }
    let colors=StudioCanvasColors(canvas.bg,phase:phase,photo:photo != nil)
    GeometryReader { g in
      ZStack {
        LinearGradient(colors:[studioColor(colors.top),studioColor(colors.bottom)],startPoint:.topLeading,endPoint:.bottomTrailing)
        if let photo {
          Image(uiImage:photo).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height)
          Color.black.opacity(Double(canvas.bg.dim)/100)
        }
        pattern(g.size,colors.accent)
      }.frame(width:g.size.width,height:g.size.height).clipped()
    }.environment(\.layoutDirection,.leftToRight)
  }
  @ViewBuilder private func pattern(_ size:CGSize,_ accent:Color)->some View {
    switch canvas.bg.pattern {
    case "star":
      Path { p in
        for x in stride(from:0,through:size.width+22,by:44) {
          for y in stride(from:0,through:size.height+22,by:44) {
            p.addPath(StudioStar().path(in:CGRect(x:x-19,y:y-19,width:38,height:38)))
          }
        }
      }.stroke(accent.opacity(0.13),lineWidth:0.9)
    case "rosette":
      ForEach(0..<12,id:\.self) { i in
        Ellipse().stroke(accent.opacity(0.3),lineWidth:0.8).frame(width:48,height:200)
          .rotationEffect(.degrees(Double(i)*15)).position(x:size.width,y:size.height*0.1)
      }
    case "mosque":
      StudioMosque().fill(accent.opacity(0.13)).frame(width:size.width,height:size.width*0.3)
        .position(x:size.width/2,y:size.height-size.width*0.15)
    default:
      EmptyView()
    }
  }
}

// MARK: - Yazı ölçüsü

private func studioArabic(_ s:String)->Bool { s.unicodeScalars.contains { (0x600...0x6FF).contains($0.value) } }

private func studioFont(_ size:CGFloat,_ name:String?,bold:Bool,arabic:Bool)->UIFont {
  // Hafs yalnız Arapça yazıda: rakamlarını ayet numarası olarak çizer.
  if arabic,name=="naskh" || name=="kufi",let f=UIFont(name:"KFGQPCHAFSUthmanicScript-Regula",size:size) { return f }
  var d=UIFont.systemFont(ofSize:size,weight:bold ? .bold : .medium).fontDescriptor
  let design:UIFontDescriptor.SystemDesign = name=="rounded" ? .rounded : name=="serif" ? .serif : name=="mono" ? .monospaced : .default
  d=d.withDesign(design) ?? d
  d=d.addingAttributes([.featureSettings:[[UIFontDescriptor.FeatureKey.type:6,UIFontDescriptor.FeatureKey.selector:0]]])
  return UIFont(descriptor:d,size:size)
}
private func studioWidth(_ s:String,_ font:String?,bold:Bool)->CGFloat {
  let f=studioFont(100,font,bold:bold,arabic:studioArabic(s))
  return max(1,(s as NSString).size(withAttributes:[.font:f]).width*1.04)
}
/// Sözcükten kırılmış, kutuya sığan en büyük punto; 8'de de sığmıyorsa son satır "…".
private func studioWrap(_ text:String,_ font:String?,bold:Bool,width:CGFloat,height:CGFloat,max limit:CGFloat)->(size:CGFloat,line:CGFloat,lines:[String]) {
  let ratio:CGFloat=studioArabic(text) ? 1.75 : 1.28
  let words=text.split(whereSeparator:\.isWhitespace).map(String.init)
  var z=Swift.max(8,Swift.min(limit,height*0.8))
  while true {
    var lines=[""]
    for word in words {
      let next=lines[lines.count-1].isEmpty ? word : lines[lines.count-1]+" "+word
      if studioWidth(next,font,bold:bold)*z/100>width && !lines[lines.count-1].isEmpty { lines.append(word) }
      else { lines[lines.count-1]=next }
    }
    if CGFloat(lines.count)*z*ratio<=height && lines.allSatisfy({ studioWidth($0,font,bold:bold)*z/100<=width+1 }) { return (z,z*ratio,lines) }
    if z<=8 {
      let fit=Swift.max(1,Int(height/(z*ratio)))
      if lines.count>fit {
        lines=Array(lines.prefix(fit))
        var last=lines[fit-1]
        while !last.isEmpty && studioWidth(last+"…",font,bold:bold)*z/100>width { last.removeLast() }
        lines[fit-1]=last+"…"
      }
      return (z,z*ratio,lines)
    }
    z=Swift.max(8,z-0.5)
  }
}

private extension View {
  func studioBox(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ alignment:Alignment = .center)->some View {
    frame(width:max(0,w),height:max(0,h),alignment:alignment).offset(x:x,y:y)
  }
}

// MARK: - Okunabilirlik (düzenleyici uyarıları; çizimi değiştirmez)

/// `tiny`: bir yazı 8,5 puntonun altında kalıyor. `cut`: ayet, dua ya da not kutuya sığmayıp kesiliyor.
/// `data` en uzun metinlerle verilir; kutular boyun referans ölçüsündedir.
func studioCanvasWarnings(_ elements:[StudioElement],size:String,data:StudioCanvasData,at date:Date)->(tiny:Bool,cut:Bool) {
  let c=StudioCanvas.reference(size)
  var tiny=false,cut=false
  func line(_ s:String,_ w:CGFloat,_ h:CGFloat,_ font:String?,max limit:CGFloat = 99) {
    let z=min(h*(studioArabic(s) ? 0.58 : 0.84),w*100/studioWidth(s,font,bold:false),limit)
    if z<8.5 { tiny=true }
  }
  func block(_ s:String,_ w:CGFloat,_ h:CGFloat,_ font:String?,bold:Bool,max limit:CGFloat) {
    let wrap=studioWrap(s,font,bold:bold,width:w,height:h,max:limit)
    if wrap.size<8.5 || CGFloat(wrap.lines.count)*wrap.line>h+1 { tiny=true }
    if wrap.lines.last?.hasSuffix("…")==true && !s.hasSuffix("…") { cut=true }
  }
  for e in elements where e.data != "ornament" {
    let w=c.w*e.w,h=c.h*e.h,bold=e.bold==true
    let face=["naskh","kufi"].contains(e.font ?? "") ? e.font : "naskh"
    let whole=(data.verseSource ?? "").isEmpty
    switch (e.data,e.view) {
    case ("verse",_):
      let meaning=data.verseText ?? "",arabic=data.verseArabic ?? ""
      guard !meaning.isEmpty else { continue }
      if e.view=="arabic" && !arabic.isEmpty { block(arabic,w,whole ? h : h*0.8,face,bold:bold,max:44) }
      else if e.view=="both" && !arabic.isEmpty && arabic != meaning {
        block(arabic,w,h*0.44,face,bold:bold,max:34);block(meaning,w,whole ? h*0.55 : h*0.36,e.font,bold:bold,max:20)
      } else { block(meaning,w,whole ? h : h*0.76,e.font,bold:bold,max:26) }
      if !whole { line(data.verseSource ?? "",w,h*(e.view=="both" ? 0.15 : 0.18),e.font,max:12) }
    case ("dua",_),("note",_): block(studioCanvasLine(e,data,at:date),w,h,e.font,bold:bold,max:26)
    case (_,"ring"):
      let r=max(1,min(w,h)/2-5)
      if r*0.3*0.84<8.5 { tiny=true }
    case ("times","row"): line("00:00",w/6-4,h*0.45,e.font,max:min(h*0.34,13))
    case ("times","list"): line("00:00",w*0.45-8,h/6*0.86,e.font,max:h/6*0.66)
    case ("times","line"): line("00:00",min(34,w/3),h*0.28,e.font,max:min(11,w/17))
    case ("tracker","boxes"): line(WL.prayer("ikindi"),w/5-2,h-max(1,min(w/5-6,h*0.7)),e.font,max:11)
    case (_,"button"): line(studioText(e.data=="dhikr" ? "dhikr" : "tracker"),w-16,h*0.22,e.font)
    case (_,"leaf"): line("2027",w-8,h*0.18,e.font)
    case (_,"day"),(_,"big"): line("2027",w,h*0.28,e.font)
    case (_,"badge"): line(studioCanvasLine(e,data,at:date),w-min(h,w*0.3)-8,h*0.9,e.font,max:h*0.6)
    case (_,"bar"): line(studioCanvasLine(e,data,at:date),w,h*0.6,e.font)
    case ("timer","clock"): line("0:00:00",w,h,e.font)
    default: line(studioCanvasLine(e,data,at:date),w,h,e.font)
    }
  }
  return (tiny,cut)
}

// MARK: - Veri metni

private let studioTrackerKeys=["sabah","ogle","ikindi","aksam","yatsi"]
private func studioCount(_ data:StudioCanvasData)->Int { data.done.filter { $0 }.count }

private func studioEventName(_ e:StudioElement)->String { e.text.flatMap { $0.isEmpty ? nil : $0 } ?? studioText("ramadan") }

/// Parçanın tek satırlık metni (yazı görünümleri ve kilit ekranı). Veri yoksa "—".
func studioCanvasLine(_ e:StudioElement,_ data:StudioCanvasData,at date:Date)->String {
  let next=data.next.map { WL.prayer($0) }
  var value:String?
  switch e.data {
  case "prayer": value=next.map { $0+" "+WL.clock(data.nextTime) }
  case "timer": value=next.map { $0+" "+WL.clock(data.nextTime) }
  case "times":
    if data.times.count==6 { value=data.times.map { WL.clock($0,marker:false) }.joined(separator:"  ") }
  case "tracker": value=studioText("tracker")+" \(studioCount(data))/5"
  case "date": value=studioDate("dMMMMy",date,data.zone)
  case "hijri": value=data.hijriText
  case "city": value=data.city
  case "verse": value=data.verseText
  case "dua": value=data.dua
  case "esma": value=data.esmaName
  case "dhikr": value=studioText("dhikrToday",[("count",String(data.dhikrToday))])
  case "streak": value=data.streak
  case "reading": value=data.reading
  case "goals":
    let left=5-studioCount(data)
    value=left==0 ? studioText("allDone") : studioText("leftToday",[("count",String(left))])
  case "ramadan": value=data.ramadan
  case "event": value=studioDaysLeft(e.date,today:data.today).map { studioEventName(e)+": "+WL.t("calendar.daysLeft",String($0)) }
  case "counter": value="\(e.text ?? "") \(data.counters[e.id] ?? 0)/\(e.goal ?? 8)".trimmingCharacters(in:.whitespaces)
  case "note": value=e.text
  default: break
  }
  guard let value,!value.isEmpty else { return "—" }
  return value
}

// MARK: - Parça

private struct StudioPiece:View {
  let e:StudioElement
  let w,h:CGFloat
  let data:StudioCanvasData
  let colors:StudioCanvasColors
  let date:Date
  let rtl:Bool

  /// Parçanın iç sırası (vakitler, kutular, rozet) arayüz yönünü izler; parçanın kendi yeri aynalanmaz.
  private func mx(_ at:CGFloat,_ item:CGFloat)->CGFloat { rtl ? w-at-item : at }
  private var custom:Color? {
    switch e.color {
    case nil: nil
    case "accent": colors.accent
    case "ink": colors.ink
    case let hex?: studioColor(hex)
    }
  }
  private var ink:Color { custom ?? colors.ink }
  private var accent:Color { custom ?? colors.accent }
  private var base:Color { colors.ink }
  private var bold:Bool { e.bold==true }
  private var align:String { e.align ?? "center" }
  private var end:Date? { data.target.flatMap { $0>date ? $0 : nil } }

  private func alignment(_ a:String)->Alignment { a=="left" ? .leading : a=="right" ? .trailing : .center }
  private func size(_ sample:String,_ w:CGFloat,_ h:CGFloat,bold:Bool,max limit:CGFloat,font:String?)->CGFloat {
    max(8,min(h*(studioArabic(sample) ? 0.58 : 0.84),w*100/studioWidth(sample,font,bold:bold),limit))
  }
  private func styled(_ content:Text,_ sample:String,_ w:CGFloat,_ h:CGFloat,bold:Bool?,color:Color?,align:String?,max limit:CGFloat,font:String?,shrink:CGFloat = 0.7)->some View {
    let heavy=bold ?? self.bold,face=font ?? e.font,a=align ?? self.align
    let z=size(sample,w,h,bold:heavy,max:limit,font:face)
    return content.font(Font(studioFont(z,face,bold:heavy,arabic:studioArabic(sample)) as CTFont))
      .monospacedDigit().foregroundStyle(color ?? ink)
      .multilineTextAlignment(a=="left" ? .leading : a=="right" ? .trailing : .center)
      .lineLimit(1).minimumScaleFactor(shrink)
  }
  /// Tek satır yazı. `align` nil: parçanın hizası.
  private func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,bold:Bool? = nil,color:Color? = nil,
                    align:String? = nil,max limit:CGFloat = 99,opacity:Double = 1,font:String? = nil)->some View {
    styled(Text(verbatim:s),s,w,h,bold:bold,color:color,align:align,max:limit,font:font)
      .opacity(opacity).studioBox(x,y,w,h,alignment(align ?? self.align))
  }
  private var countdownSample:String {
    guard let end else { return "—" }
    let left=end.timeIntervalSince(date)
    return left>=36000 ? "00:00:00" : left>=3600 ? "0:00:00" : "00:00"
  }
  /// Canlı sayaç; `prefix` verilirse önünde vakit adı.
  @ViewBuilder private func countdown(_ prefix:String?,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,bold:Bool? = nil,color:Color? = nil,align:String? = nil)->some View {
    if let end {
      let timer=Text(timerInterval:date...end,countsDown:true)
      let content=prefix.map { Text("\(Text(verbatim:$0)) \(timer)") } ?? timer
      // Dar kutuda sayaç "…" almasın, küçülsün.
      styled(content,(prefix.map { $0+" " } ?? "")+countdownSample,w,h,bold:bold,color:color,align:align,max:99,font:nil,shrink:0.5)
        .studioBox(x,y,w,h,alignment(align ?? self.align))
    } else {
      text("—",x,y,w,h,bold:bold,color:color,align:align)
    }
  }
  private func paragraph(_ s:String,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,max limit:CGFloat,font:String? = nil)->some View {
    let face=font ?? e.font
    let wrap=studioWrap(s,face,bold:bold,width:w,height:h,max:limit)
    return VStack(spacing:0) {
      ForEach(wrap.lines.indices,id:\.self) { i in
        Text(verbatim:wrap.lines[i]).font(Font(studioFont(wrap.size,face,bold:bold,arabic:studioArabic(s)) as CTFont))
          .foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.7)
          .frame(width:max(1,w),height:wrap.line,alignment:alignment(align))
      }
    }.studioBox(x,y,w,h)
  }
  private func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ radius:CGFloat,_ color:Color,_ opacity:Double = 1)->some View {
    RoundedRectangle(cornerRadius:max(0,radius),style:.circular).fill(color.opacity(opacity)).studioBox(x,y,w,h)
  }
  /// Alt çubuk: sayaç ve sayaç parçasının `bar` görünümü.
  @ViewBuilder private func bar(_ p:Double)->some View {
    rect(0,h*0.72,w,h*0.2,h*0.1,base,0.16)
    if p>0 { rect(mx(0,w*min(1,p)),h*0.72,w*min(1,p),h*0.2,h*0.1,accent) }
  }
  @ViewBuilder private func ring<Value:View>(_ p:Double,_ label:String,@ViewBuilder value:(CGRect)->Value)->some View {
    let r=max(1,min(w,h)/2-5),k=max(4,r*0.15)
    let mid=CGRect(x:w/2-r*0.7,y:h/2-r*0.5,width:r*1.4,height:r)
    Circle().stroke(base.opacity(0.16),lineWidth:k).studioBox(w/2-r,h/2-r,r*2,r*2)
    Circle().trim(from:0,to:max(0.001,min(1,p))).stroke(accent,style:StrokeStyle(lineWidth:k,lineCap:.round))
      .rotationEffect(.degrees(-90)).studioBox(w/2-r,h/2-r,r*2,r*2)
    value(CGRect(x:mid.minX,y:mid.minY,width:mid.width,height:mid.height*0.66))
    text(label,mid.minX,mid.minY+mid.height*0.64,mid.width,mid.height*0.3,bold:false,color:base,align:"center",opacity:0.8)
  }
  private func ring(_ p:Double,_ value:String,_ label:String)->some View {
    ring(p,label) { r in text(value,r.minX,r.minY,r.width,r.height,bold:true,color:base,align:"center") }
  }
  @ViewBuilder private func button(_ title:String,_ subtitle:String)->some View {
    rect(0,0,w,h,min(w,h)*0.24,accent,0.2)
    text(title,6,h*0.1,w-12,h*0.52,bold:true,color:base,align:"center")
    text(subtitle,8,h*0.64,w-16,h*0.22,color:accent,align:"center")
  }
  @ViewBuilder private func number(_ value:String,_ label:String)->some View {
    text(value,0,0,w,h*0.7,bold:true,color:accent)
    text(label,0,h*0.7,w,h*0.28,color:base)
  }
  @ViewBuilder private func leaf(_ parts:[String])->some View {
    let radius=min(w,h)*0.14
    rect(0,0,w,h,radius,base,0.12)
    rect(0,0,w,h*0.27,radius,accent)
    text(parts[1],5,0,w-10,h*0.27,bold:true,color:studioColor(colors.top),align:"center")
    text(parts[0],4,h*0.27,w-8,h*0.5,bold:true,color:base,align:"center")
    text(parts[2],4,h*0.76,w-8,h*0.18,color:base,align:"center",opacity:0.8)
  }
  private func icon(_ key:String,_ size:CGFloat,_ color:Color)->some View {
    #if SALAH_WIDGET
    Image("prayer-"+key).font(.system(size:size*0.9)).foregroundStyle(color)
    #else
    Ionicon("prayer-"+key,size:size,color:color)
    #endif
  }

  private var view:String { e.view }

  @ViewBuilder private var timer:some View {
    let name=data.next.map { WL.prayer($0) }
    switch view {
    case "ring":
      ring(data.progress(at:date),name ?? "—") { r in countdown(nil,r.minX,r.minY,r.width,r.height,bold:true,color:base,align:"center") }
    case "bar":
      countdown(data.title,0,0,w,h*0.6)
      bar(data.progress(at:date))
    case "text": countdown(data.title,0,0,w,h)
    default: countdown(nil,0,0,w,h,bold:true)
    }
  }
  @ViewBuilder private var prayer:some View {
    if view=="badge",data.next != nil {
      let z=min(h,w*0.3)
      let badge=mx(0,z)
      Circle().fill(accent.opacity(0.2)).studioBox(badge,(h-z)/2,z,z)
      icon(data.nextKey,z*0.6,accent).studioBox(badge+z*0.2,(h-z)/2+z*0.2,z*0.6,z*0.6)
      text(studioCanvasLine(e,data,at:date),mx(z+8,w-z-8),0,w-z-8,h*0.9,bold:true,align:rtl ? "right":"left",max:h*0.6)
    } else if view=="time",data.next != nil {
      text(WL.clock(data.nextTime),0,0,w,h,bold:true)
    } else {
      text(studioCanvasLine(e,data,at:date),0,0,w,h)
    }
  }
  @ViewBuilder private var times:some View {
    if data.times.count != 6 {
      text("—",0,0,w,h)
    } else {
      let keys=["imsak","gunes","ogle","ikindi","aksam","yatsi"]
      // Türkçe dışında İmsak vakti sabah namazının adıyla yazılır.
      let names=keys.map { WL.prayer($0) }
      let clocks=data.times.map { WL.clock($0,marker:false) }
      let current=keys.firstIndex(of:data.nextKey=="sabah" ? "imsak" : data.nextKey) ?? -1
      switch view {
      case "list":
        let k=h/6
        ForEach(0..<6,id:\.self) { i in
          if i==current { rect(0,CGFloat(i)*k,w,k,k*0.3,accent,0.2) }
          // Dar kutuda ad saate değmesin.
          text(names[i],mx(8,w*0.55-14),CGFloat(i)*k,w*0.55-14,k*0.86,bold:i==current,align:rtl ? "right":"left",max:k*0.66)
          text(clocks[i],mx(w*0.55,w*0.45-8),CGFloat(i)*k,w*0.45-8,k*0.86,bold:i==current,align:rtl ? "left":"right",max:k*0.66)
        }
      case "line": dayLine(clocks,current)
      case "row":
        let k=w/6
        ForEach(0..<6,id:\.self) { i in
          text(names[i],mx(CGFloat(i)*k,k)+2,0,k-4,h*0.45,color:i==current ? accent : ink,align:"center",max:min(h*0.34,13))
          text(clocks[i],mx(CGFloat(i)*k,k)+2,h*0.45,k-4,h*0.5,bold:true,color:i==current ? accent : ink,align:"center",max:h*0.42)
        }
      default: text(studioCanvasLine(e,data,at:date),0,0,w,h)
      }
    }
  }
  @ViewBuilder private func dayLine(_ clocks:[String],_ current:Int)->some View {
    let minutes=data.times.map { t -> Double in
      let p=t.split(separator:":").compactMap { Double($0) }
      return p.count==2 ? p[0]*60+p[1] : 0
    }
    let a=minutes[0]-30,b=minutes[5]+50,now=Double(data.minutes),y=h*0.3
    let position:(Double)->CGFloat={ m in mx(8+(w-16)*CGFloat(min(1,max(0,(m-a)/max(1,b-a)))),0) }
    let label=min(34,w/3)
    Path { p in p.move(to:CGPoint(x:position(a),y:y));p.addLine(to:CGPoint(x:position(b),y:y)) }
      .stroke(base.opacity(0.25),style:StrokeStyle(lineWidth:3,lineCap:.round)).studioBox(0,0,w,h)
    Path { p in p.move(to:CGPoint(x:position(a),y:y));p.addLine(to:CGPoint(x:position(now),y:y)) }
      .stroke(accent,style:StrokeStyle(lineWidth:3,lineCap:.round)).studioBox(0,0,w,h)
    ForEach(0..<6,id:\.self) { i in
      let r:CGFloat=i==current ? 5 : 3,x=position(minutes[i])
      Circle().fill(now>minutes[i] || i==current ? accent : base).studioBox(x-r,y-r,r*2,r*2)
      text(clocks[i],min(w-label,max(0,x-label/2)),h*(i%2==1 ? 0.72 : 0.48),label,h*0.28,bold:i==current,align:"center",max:min(11,w/17))
    }
  }
  @ViewBuilder private var tracker:some View {
    let count=studioCount(data)
    switch view {
    case "ring": ring(Double(count)/5,"\(count)/5",WL.t("window.prayed"))
    case "boxes":
      let k=w/5,z=max(1,min(k-6,h*0.7))
      ForEach(0..<5,id:\.self) { i in
        let key=studioTrackerKeys[i],cell=mx(CGFloat(i)*k,k),x=cell+(k-z)/2,done=data.done.indices.contains(i) && data.done[i]
        rect(x,0,z,z,z*0.3,done ? accent : base,done ? 1 : 0.14)
        if done {
          Path { p in
            p.move(to:CGPoint(x:z*0.28,y:z*0.52));p.addLine(to:CGPoint(x:z*0.44,y:z*0.68));p.addLine(to:CGPoint(x:z*0.74,y:z*0.34))
          }.stroke(studioColor(colors.top),style:StrokeStyle(lineWidth:z*0.1,lineCap:.round,lineJoin:.round)).studioBox(x,0,z,z)
        } else {
          icon(key,z*0.56,base).studioBox(x+z*0.22,z*0.22,z*0.56,z*0.56)
        }
        text(WL.prayer(key),cell+1,z,k-2,h-z,color:base,align:"center",max:11)
      }
    default: text(studioCanvasLine(e,data,at:date),0,0,w,h)
    }
  }
  @ViewBuilder private var dhikr:some View {
    switch view {
    case "ring": ring(Double(data.dhikrToday%99)/99,"\(data.dhikrToday)",studioText("dhikr"))
    case "button": button("\(data.dhikrToday)",studioText("dhikr"))
    default: text(studioCanvasLine(e,data,at:date),0,0,w,h)
    }
  }
  /// `parts`: gün, ay adı, yıl. Yoksa hazır metin yazılır.
  @ViewBuilder private func calendar(_ parts:[String]?)->some View {
    if view=="leaf",let parts { leaf(parts) }
    else if view=="day",let parts { number(parts[0],parts[1]+" "+parts[2]) }
    else { text(studioCanvasLine(e,data,at:date),0,0,w,h) }
  }
  @ViewBuilder private var verse:some View {
    let meaning=data.verseText ?? ""
    let arabic=data.verseArabic ?? ""
    let source=data.verseSource ?? ""
    let face=["naskh","kufi"].contains(e.font ?? "") ? e.font : "naskh"
    let whole=source.isEmpty
    // Arapçası yoksa meal; meal zaten Arapça metnin kendisiyse iki kez yazılmaz.
    let shown=arabic.isEmpty ? "meaning" : view=="both" && arabic==meaning ? "arabic" : view
    if meaning.isEmpty {
      text("—",0,0,w,h)
    } else if shown=="arabic" {
      paragraph(arabic,0,0,w,whole ? h : h*0.8,max:44,font:face)
      if !whole { text(source,0,h*0.82,w,h*0.16,color:accent,max:12) }
    } else if shown=="both" {
      paragraph(arabic,0,0,w,h*0.44,max:34,font:face)
      paragraph(meaning,0,h*0.45,w,whole ? h*0.55 : h*0.36,max:20)
      if !whole { text(source,0,h*0.84,w,h*0.15,color:accent,max:12) }
    } else {
      paragraph(meaning,0,0,w,whole ? h : h*0.76,max:26)
      if !whole { text(source,0,h*0.78,w,h*0.2,color:accent,max:12) }
    }
  }
  @ViewBuilder private var esma:some View {
    if view=="arabic",let arabic=data.esmaArabic,!arabic.isEmpty {
      text(arabic,0,0,w,h,color:accent,font:["naskh","kufi"].contains(e.font ?? "") ? e.font : "naskh")
    } else {
      text(studioCanvasLine(e,data,at:date),0,0,w,h)
    }
  }
  @ViewBuilder private var event:some View {
    let days=studioDaysLeft(e.date,today:data.today),name=studioEventName(e)
    if let days,view=="ring" { ring(1-min(1,Double(days)/100),"\(days)",name) }
    else if let days,view=="big" { number("\(days)",name+" · "+WL.t("calendar.daysLeftShort")) }
    else { text(studioCanvasLine(e,data,at:date),0,0,w,h) }
  }
  @ViewBuilder private var counter:some View {
    let count=data.counters[e.id] ?? 0,goal=max(1,e.goal ?? 8),name=e.text ?? ""
    switch view {
    case "ring": ring(Double(count)/Double(goal),"\(count)/\(goal)",name)
    case "bar":
      text(studioCanvasLine(e,data,at:date),0,0,w,h*0.6)
      bar(Double(count)/Double(goal))
    default: button("\(count)/\(goal)",name)
    }
  }
  @ViewBuilder private var ornament:some View {
    let z=min(w,h)
    switch view {
    case "mosque": StudioMosque().fill(accent).studioBox(0,0,w,h)
    case "crescent": StudioCrescent().fill(accent).studioBox(0,0,w,h)
    case "circle": Ellipse().fill(accent).studioBox(0,0,w,h)
    case "box": rect(0,0,w,h,min(14,z/2),accent)
    case "line": rect(0,h/2-1,w,2,1,accent)
    default: StudioStar().fill(accent).studioBox(0,0,w,h)
    }
  }
  @ViewBuilder private var content:some View {
    switch e.data {
    case "timer": timer
    case "prayer": prayer
    case "times": times
    case "tracker": tracker
    case "dhikr": dhikr
    case "hijri": calendar(data.hijri)
    case "date": calendar(["d","MMMM","y"].map { studioDate($0,date,data.zone) })
    case "verse": verse
    case "dua": paragraph(studioCanvasLine(e,data,at:date),0,0,w,h,max:26)
    case "note": paragraph(studioCanvasLine(e,data,at:date),0,0,w,h,max:26)
    case "esma": esma
    case "event": event
    case "streak" where view=="big" && data.streakCount != nil: number(data.streakCount ?? "",studioText("streak"))
    case "counter": counter
    case "ornament": ornament
    default: text(studioCanvasLine(e,data,at:date),0,0,w,h)
    }
  }
  // MARK: - Düğmeler (yalnız widget; uygulama önizlemesinde dokunma yoktur)
  #if SALAH_WIDGET
  private var tappable:Bool { (e.data=="dhikr" && ["button","ring"].contains(view)) || (e.data=="counter" && ["button","ring","bar"].contains(view)) }
  private func tap(_ intent:some AppIntent,_ x:CGFloat,_ width:CGFloat,_ label:String)->some View {
    Button(intent:intent) { Color.clear.frame(width:max(0,width),height:max(0,h)).contentShape(Rectangle()) }
      .buttonStyle(.plain).accessibilityLabel(label).offset(x:x)
  }
  @ViewBuilder private var buttons:some View {
    switch e.data {
    case "dhikr" where tappable:
      tap(StudioDhikrIntent(),0,w,studioText("dhikr")+" \(data.dhikrToday)")
    case "counter" where tappable:
      tap(StudioCounterIntent(element:e.id),0,w,"\(e.text ?? "") \(data.counters[e.id] ?? 0)/\(e.goal ?? 8)")
    case "tracker" where view=="boxes":
      let k=w/5
      ForEach(0..<5,id:\.self) { i in
        if data.markable.indices.contains(i) && data.markable[i] {
          let key=studioTrackerKeys[i]
          tap(MarkPrayerIntent(prayerId:key),mx(CGFloat(i)*k,k),k,WL.prayer(key)+", "+WL.t("tracker.notDone"))
        }
      }
    default: EmptyView()
    }
  }
  #else
  private var tappable:Bool { false }
  private var buttons:some View { EmptyView() }
  #endif

  var body:some View {
    ZStack(alignment:.topLeading) {
      // Düğmeli parçada okunan ad düğmenin adıdır.
      ZStack(alignment:.topLeading) { content }.frame(width:w,height:h,alignment:.topLeading).accessibilityHidden(tappable)
      buttons
    }
    .frame(width:w,height:h,alignment:.topLeading)
    .opacity(e.opacity ?? 1)
  }
}

// MARK: - Tuval

struct StudioCanvasFace:View {
  let canvas:StudioCanvas
  let data:StudioCanvasData
  let phase:String
  let photo:Bool
  let date:Date
  /// Widget ailesinin boyu; nil (uygulama önizlemesi): tuval ölçüsünden.
  var family:String?
  var rtl=["ar","ur"].contains(studioLanguage)
  static func size(_ s:CGSize)->String {
    s.height>420 ? "tall" : s.height>255 ? "large" : s.width>s.height*1.5 ? "medium" : "small"
  }
  var body:some View {
    let colors=StudioCanvasColors(canvas.bg,phase:phase,photo:photo)
    GeometryReader { g in
      ZStack(alignment:.topLeading) {
        ForEach(canvas.layout(family ?? Self.size(g.size)),id:\.id) { e in
          let w=g.size.width*e.w,h=g.size.height*e.h
          StudioPiece(e:e,w:w,h:h,data:data,colors:colors,date:date,rtl:rtl)
            .offset(x:g.size.width*e.x,y:g.size.height*e.y)
        }
      }.frame(width:g.size.width,height:g.size.height,alignment:.topLeading)
    }.environment(\.layoutDirection,.leftToRight)
  }
}

extension StudioCanvasData {
  /// Uygulama önizlemesi ve widget galerisi için örnek veri.
  static func sample(at date:Date)->StudioCanvasData {
    let zone=TimeZone(secondsFromGMT:0)!
    let lang=studioLanguage,tr=lang=="tr",rtl=lang=="ar" || lang=="ur"
    let hijriDate=Date(timeIntervalSince1970:1_736_942_400)
    var d=StudioCanvasData()
    d.zone=zone
    d.today="2027-01-01"
    d.next="İkindi";d.nextKey="ikindi";d.nextTime="16:42"
    d.title=WL.t("window.until",WL.prayer("İkindi"))
    d.start=date.addingTimeInterval(-7000);d.target=date.addingTimeInterval(5076)
    d.times=["05:12","06:40","13:08","16:42","19:31","21:00"]
    d.minutes=15*60+17
    d.done=[true,true,false,false,false]
    d.dhikrToday=33
    d.hijri=["d","MMMM","y"].map { studioDate($0,hijriDate,zone,hijri:true) }
    d.hijriText=d.hijri?.joined(separator:" ")
    d.verseText=studioText("sampleVerse");d.verseArabic="بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ"
    d.dua=studioText("sampleDua")
    d.esmaName=tr ? "Er-Rahmân" : rtl ? "الرحمن" : "Ar-Rahman";d.esmaArabic="الرَّحْمٰنُ"
    d.city=tr ? "İstanbul" : "Istanbul"
    d.streak=studioText("streakDays",[("count","12")])
    d.streakCount="12"
    d.reading=studioText("readingVerse",[("surah",tr ? "Bakara" : rtl ? "البقرة" : "Al-Baqarah"),("verse","35")])
    d.ramadan=studioText("sampleIftar",[("time",WL.clock("19:31"))])
    return d
  }
}
