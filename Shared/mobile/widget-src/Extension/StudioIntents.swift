import AppIntents
import WidgetKit

// Yalnız widget: tasarım seçimi (widget ayarları) ve Studio düğmeleri.
// Ayar metinleri `Config/<dil>.lproj/Localizable.strings` içinde (sistem dili).

private func studioIndex()->[StudioIndexEntry] {
  guard let data=UserDefaults(suiteName:appGroupID)?.data(forKey:StudioStore.indexKey) else { return [] }
  return (try? JSONDecoder().decode([StudioIndexEntry].self,from:data)) ?? []
}

struct StudioDesignEntity: AppEntity {
  static var typeDisplayRepresentation:TypeDisplayRepresentation="studioConfig.design"
  static var defaultQuery=StudioDesignQuery()
  /// Boş: seçim yapılmamış (eski widget); ilk tasarım gösterilir. Listede ayrı satır olarak çıkmaz.
  var id:String
  var name:String
  var displayRepresentation:DisplayRepresentation {
    let first=id.isEmpty ? studioIndex().first : nil,name=first?.name ?? name
    let image=UserDefaults(suiteName:appGroupID)?.data(forKey:StudioStore.thumbKey(first?.id ?? id))
      .map { DisplayRepresentation.Image(data:$0) }
    return name.isEmpty ? DisplayRepresentation(title:"studioConfig.default",image:image) : DisplayRepresentation(title:"\(name)",image:image)
  }
  static var standard:StudioDesignEntity { StudioDesignEntity(id:"",name:"") }
}
struct StudioDesignQuery: EntityQuery {
  private var all:[StudioDesignEntity] { studioIndex().map { StudioDesignEntity(id:$0.id,name:$0.name) } }
  func entities(for identifiers:[String]) async throws->[StudioDesignEntity] { ([.standard]+all).filter { identifiers.contains($0.id) } }
  func suggestedEntities() async throws->[StudioDesignEntity] { all }
  func defaultResult() async->StudioDesignEntity? { all.first ?? .standard }
}
struct StudioConfigurationIntent: WidgetConfigurationIntent {
  static var title:LocalizedStringResource="studioConfig.title"
  static var description=IntentDescription("studioConfig.description")
  @Parameter(title:"studioConfig.design") var design:StudioDesignEntity?
}

/// Zikir widget'ındaki dokunuşun aynısı (tesbihat bittiyse oradaki gibi baştan başlatır).
struct StudioDhikrIntent: AppIntent {
  static var title:LocalizedStringResource="Count dhikr"
  static var isDiscoverable=false

  func perform() async throws -> some IntentResult {
    let state=DhikrShared.load() ?? DhikrShared.State()
    if state.mode != "free" && state.tesbihat.done { _=try await DhikrRestartIntent().perform() }
    else { _=try await DhikrTapIntent().perform() }
    WidgetCenter.shared.reloadTimelines(ofKind:"SalahDhikrWidget")
    WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio")
    return .result()
  }
}
struct StudioCounterIntent: AppIntent {
  static var title:LocalizedStringResource="Count"
  static var isDiscoverable=false
  @Parameter(title:"Element ID") var element:String

  init() {}
  init(element:String) { self.element=element }

  func perform() async throws -> some IntentResult {
    guard let ud=UserDefaults(suiteName:appGroupID) else { return .result() }
    ud.set(StudioStore.increment(ud.dictionary(forKey:StudioStore.countersKey),id:element,today:PrayerZone.dayKey(Date()),
      keep:Set(studioIndex().flatMap(\.counters))),forKey:StudioStore.countersKey)
    // Aynı sayaç başka Studio widget'ında da olabilir.
    WidgetCenter.shared.reloadTimelines(ofKind:"SalahStudio")
    return .result()
  }
}
