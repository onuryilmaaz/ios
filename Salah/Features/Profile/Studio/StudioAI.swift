import Foundation

// Yapay zekâ sekmesinin saf kısmı: istek gövdesi, yanıt çözme, eski uca düşüş ve önerinin uygulanması.
// Uç: `.orkestra/studio-prototip/SOZLESME.md` (adım 4).

enum StudioAI {
  /// Ağ dışarıdan verilir: testte ve ekran görüntüsünde sahte.
  typealias Send = @MainActor (_ path:String,_ body:JSONValue) async throws -> Data

  struct Result {
    var designs:[StudioDesign]
    var missing:[String]=[]
    /// `current` gönderildi: önce/sonra gösterilir.
    var change=false
  }

  static let live:Send={ path,body in try await APIClient.shared.send("POST",path,body:body,timeout:30) }

  /// Uygulamanın dini takviminden bugün ve sonrasındaki en çok 12 gün (adlar seçili dilde).
  static func days(_ calendar:ReligiousCalendar = ReligiousCalendarService.cached(),now:Date = Date())->[(name:String,date:String)] {
    let today=calendar.calendar.startOfDay(for:now)
    return calendar.religiousDays(now:now).filter { $0.date>=today }.prefix(12).map { ($0.name,localDateString($0.date)) }
  }

  /// Fotoğraf, hesap, konum ve not yazısı gövdeye girmez; `current` yalnız zemin ve seçili boyun yerleşimidir.
  static func body(prompt:String,size:String,today:String,days:[(name:String,date:String)],current:StudioCanvas?)->JSONValue {
    var body:[String:JSONValue]=["prompt":.string(prompt),"size":.string(size),"today":.string(today),
      "days":.array(days.map { .object(["name":.string($0.name),"date":.string($0.date)]) })]
    var current=current
    let list=current?.layouts[size]?.map { e in
      var copy=e
      if e.data=="note" { copy.text=nil }
      return copy
    }
    current?.layouts[size]=list
    if let current,let data=try? JSONEncoder().encode(current),let json=try? JSONDecoder().decode(JSONValue.self,from:data),
       let bg=json["bg"] {
      var layouts:[String:JSONValue]=[:]
      layouts[size]=json["layouts"]?[size] ?? .array([])
      body["current"] = .object(["bg":bg,"layouts":.object(layouts)])
    }
    return .object(body)
  }

  /// Her tasarım temizlenir; yalnız istenen boy alınır. Kullanılabilir tasarım yoksa hata.
  static func decode(_ data:Data,size:String,limit:Int,disabled:[String])throws->(canvases:[StudioCanvas],missing:[String]) {
    let json=try JSONDecoder().decode(StudioJSON.self,from:data)
    guard json["success"]?.bool != false,case .array(let designs)?=json["data"]?["designs"] else { throw URLError(.badServerResponse) }
    let canvases=designs.compactMap { raw->StudioCanvas? in
      var canvas=StudioCanvas.sanitize(raw)
      let list=(canvas.layouts[size] ?? []).filter { !disabled.contains($0.data) }
      guard !list.isEmpty else { return nil }
      canvas.layouts=[size:list]
      return canvas
    }
    guard !canvases.isEmpty else { throw URLError(.badServerResponse) }
    var missing=[String]()
    if case .array(let list)?=json["data"]?["missing"] { missing=list.compactMap(\.string) }
    return (Array(canvases.prefix(limit)),missing)
  }

  /// Toplam 30 saniye: istemcinin zaman aşımı tekrarı beklemeyi uzatmasın.
  private static func timed(_ send:@escaping Send,_ path:String,_ body:JSONValue,seconds:Double = 30) async throws -> Data {
    try await withThrowingTaskGroup(of:Data.self) { group in
      group.addTask { try await send(path,body) }
      group.addTask {
        try await Task.sleep(for:.seconds(seconds))
        throw APIError.network(URLError(.timedOut))
      }
      defer { group.cancelAll() }
      return try await group.next()!
    }
  }

  static func request(prompt:String,base:StudioDesign,size:String,change:Bool,policy:StudioPolicy,
                      days:[(name:String,date:String)],today:String,send:@escaping Send) async throws -> Result {
    let current=change ? visible(base,size:size,disabled:policy.disabled) : nil
    let body=body(prompt:prompt,size:size,today:today,days:days,current:current)
    do {
      let raw=try await timed(send,"/premium/studio/canvas",body)
      let found=try decode(raw,size:size,limit:change ? 1 : 2,disabled:policy.disabled)
      return Result(designs:found.canvases.map { apply($0,to:base,size:size,change:change,disabled:policy.disabled) },
        missing:found.missing,change:change)
    } catch let error as APIError where error.status==404 {
      // Sunucu eski: satır tarifi alınır ve tuvale çevrilir; bütün tasarımın yerine geçer.
      struct Response:Decodable { let data:StudioTemplate }
      let raw=try await timed(send,"/premium/studio/design",.object(["prompt":.string(prompt)]))
      var next=try studioSuggestion(base,JSONDecoder().decode(Response.self,from:raw).data,policy)
      next.canvas=StudioLogic.renewIDs(StudioCanvas.migrate(next))
      return Result(designs:[next])
    }
  }

  /// Etkin boyun gösterilen hali (uyarlanmışsa uyarlanmış yerleşim).
  static func visible(_ design:StudioDesign,size:String,disabled:[String])->StudioCanvas {
    let canvas=design.canvas ?? StudioCanvas()
    return StudioCanvas(bg:canvas.bg,layouts:[size:canvas.layout(size).filter { !disabled.contains($0.data) }])
  }

  /// `change` yoksa tasarımın tuvali yenilenir ve fotoğraf kalkar. Varsa diğer boyların yerleşimi ve fotoğraf korunur;
  /// ortak alanlar (not, ad, tarih, hedef) aynı kimlikli parçalarda bütün boylara yazılır.
  static func apply(_ result:StudioCanvas,to base:StudioDesign,size:String,change:Bool,disabled:[String])->StudioDesign {
    var next=base
    guard change,var canvas=base.canvas else {
      next.canvas=StudioLogic.renewIDs(result)
      next.image=nil;next.theme=result.bg.palette
      return next
    }
    let current=canvas.layout(size)
    let known=Set(canvas.layouts.values.joined().map(\.id)+current.map(\.id))
    var list=(result.layouts[size] ?? []).map { e in
      var copy=e
      // Sunucunun uydurduğu kimlik başka bir parçanın sayacını devralmasın.
      if !known.contains(e.id) { copy.id=UUID().uuidString }
      // Gönderilmeyen not yazısı geri konur.
      else if e.data=="note",(e.text ?? "").isEmpty {
        copy.text=(current+canvas.layouts.values.joined()).first { $0.id==e.id && $0.data=="note" }?.text
      }
      return copy
    }
    // Panelin kapattığı parçalar gönderilmedi; tasarımdan da silinmez.
    list+=current.filter { disabled.contains($0.data) }
    list=Array(list.prefix(StudioCanvas.maxElements))
    let dim=canvas.bg.dim
    canvas.bg=result.bg
    if base.image != nil { canvas.bg.dim=dim }
    canvas.layouts[size]=list
    for (name,var other) in canvas.layouts where name != size {
      for i in other.indices {
        guard let e=list.first(where:{ $0.id==other[i].id && $0.data==other[i].data }) else { continue }
        other[i].text=e.text;other[i].date=e.date;other[i].goal=e.goal
      }
      canvas.layouts[name]=other
    }
    next.canvas=canvas;next.theme=canvas.bg.palette
    return next
  }
}
