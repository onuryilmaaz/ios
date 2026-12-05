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

/// Dikey sayfalar: 1) gün çemberi, 2) zikirmatik, 3) ayarlar.
struct RootView: View {
  let model: WatchModel
  @State private var tasbih = TasbihStore()
  @State private var page = 0

  init(model: WatchModel) {
    self.model = model
    #if DEBUG
    switch UserDefaults.standard.string(forKey: "SalahWatchPage") {
    case "tasbih": _page = State(initialValue: 1)
    case "settings": _page = State(initialValue: 2)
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
  }

  private var pages: some View {
    TabView(selection: $page) {
      MainView(model: model).tag(0)
      TasbihView(store: tasbih, theme: model.theme).tag(1)
      SettingsView(model: model, theme: model.theme).tag(2)
    }
    .tabViewStyle(.verticalPage)
  }
}
