import SwiftUI

@main
struct SalahWatchApp: App {
  @State private var model = WatchModel()

  var body: some Scene {
    WindowGroup {
      RootView(model: model)
    }
  }
}

/// Dikey sayfalar: 0) gün çemberi, 1) tesbihat, 2) kıble, 3) ayarlar.
struct RootView: View {
  let model: WatchModel
  @State private var page = 0
  @Environment(\.scenePhase) private var scenePhase

  init(model: WatchModel) {
    self.model = model
    #if DEBUG
    switch UserDefaults.standard.string(forKey: "SalahWatchPage") {
    case "tasbih": _page = State(initialValue: 1)
    case "qibla": _page = State(initialValue: 2)
    case "settings": _page = State(initialValue: 3)
    default: break
    }
    #endif
  }

  var body: some View {
    Group {
      #if DEBUG
      if UserDefaults.standard.bool(forKey: "SalahWatchComplications") {
        ComplicationGallery(model: model)
      } else {
        pages
      }
      #else
      pages
      #endif
    }
    .environment(\.layoutDirection, model.isRTL ? .rightToLeft : .leftToRight)
    .background(Color.black)
    .preferredColorScheme(.dark)
    // Arkaya geçerken bekleyen tesbihat sayımı telefona gider.
    .onChange(of: scenePhase) { _, phase in if phase != .active { model.tasbih.flush() } }
  }

  private var pages: some View {
    TabView(selection: $page) {
      MainView(model: model, onOpen: { page = $0 }).tag(0)
      TasbihView(model: model).tag(1)
      QiblaView(model: model).tag(2)
      SettingsView(model: model, theme: model.theme).tag(3)
    }
    .tabViewStyle(.verticalPage)
  }
}
