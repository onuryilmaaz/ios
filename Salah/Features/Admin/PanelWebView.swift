import SwiftUI
import WebKit

struct PanelWebScreen: View {
  let organizationId: String?
  var community = false
  var archive = false

  var body: some View {
    let user = AuthStore.shared.user
    let allowedMember = OrganizationStore.shared.memberships.contains {
      (community || $0.role == "owner") && $0.isActive && $0.id == organizationId
    }
    let admin = user?.roles?.contains("admin") == true
    if let user, AuthStore.shared.isAuthenticated, (organizationId == nil ? admin : allowedMember) {
      PanelWebContent(account: user.id, organizationId: organizationId, community: community, archive: archive)
        .id(user.id)
    } else {
      AdminScreen(title: t("orgs.adminWebPanel")) {
        EmptyState(icon: "lock-closed-outline", title: t("common.error"), message: t("orgs.error.forbidden")) {
          EmptyView()
        }
      }
    }
  }
}

private struct PanelWebContent: View {
  @Environment(\.tokens) private var tokens
  @Environment(\.dismiss) private var dismiss
  @State private var browser = PanelBrowser()
  let account: String
  let organizationId: String?
  var community = false
  var archive = false
  @State private var entry: URL?
  @State private var handoffFailed = false
  @State private var confirmClose = false
  @State private var attempt = 0

  var body: some View {
    let title = community ? t("orgs.memberArea") : t(organizationId != nil ? "orgs.webPanel" : "orgs.adminWebPanel")
    VStack(spacing: 0) {
      StandardHeader(title: title, onBack: {
        if !browser.goBack() {
          browser.checkDrafts { dirty in
            if dirty { confirmClose = true } else { dismiss() }
          }
        }
      }) {
        if browser.hasPopup {
          CircleIconButton(icon: "print-outline", accessibilityLabel: t("orgs.webPanelPrint")) {
            browser.printPopup(title: title)
          }
        }
      }
      ZStack {
        if let entry {
          PanelWebSurface(browser: browser, account: account, entry: entry)
            .id(ObjectIdentifier(browser))
        }
        if handoffFailed || browser.failed {
          tokens.canvas
          VStack(spacing: 14) {
            Text(t("orgs.webPanelError")).foregroundStyle(tokens.textPrimary)
            AppButton(title: t("common.retry")) { attempt += 1 }.frame(width: 180)
          }
        } else if entry == nil || (browser.loading && !browser.hasPopup) {
          ProgressView().tint(tokens.accent)
        }
      }
    }
    .background(tokens.canvas)
    .alert(t("orgs.webPanelUnsaved"), isPresented: $confirmClose) {
      Button(t("common.cancel"), role: .cancel) {}
      Button(t("common.close"), role: .destructive) { dismiss() }
    }
    .toolbar(.hidden, for: .navigationBar)
    .toolbar(.hidden, for: .tabBar)
    .task(id: attempt) {
      entry = nil
      handoffFailed = false
      do {
        let url = try await panelEntry(organizationId: organizationId)
        if !Task.isCancelled {
          browser = PanelBrowser()
          entry = url
        }
      } catch {
        if !Task.isCancelled { handoffFailed = true }
      }
    }
  }

  private func panelEntry(organizationId: String?) async throws -> URL {
    struct Ticket: Decodable { let ticket: String }
    let mode = organizationId == nil ? "admin" : "org"
    var url = URLComponents()
    url.scheme = "https"
    url.host = "salah-app.com"
    url.path = "/admin/"
    url.queryItems = [URLQueryItem(name: "login", value: mode)]
    var body: [String: JSONValue] = ["kind": .string(mode)]
    if let organizationId {
      url.queryItems?.append(URLQueryItem(name: "org", value: organizationId))
      body["organizationId"] = .string(organizationId)
    }
    if community, let organizationId {
      struct Response: Decodable { let data: Ticket }
      let data = try await APIClient.shared.send("POST", "/organizations/\(organizationId)/community/ticket", body: .object([:]))
      let ticket = try JSONDecoder().decode(Response.self, from: data).data.ticket
      url.queryItems = [URLQueryItem(name: "community", value: organizationId)]
      if archive { url.queryItems?.append(URLQueryItem(name: "tab", value: "archive")) }
      url.fragment = "community_ticket=\(ticket)"
      guard let result = url.url else { throw URLError(.badURL) }
      return result
    }
    do {
      let data = try await APIClient.shared.send("POST", "/auth/panel-handoff", body: .object(body))
      let ticket = try JSONDecoder().decode(Ticket.self, from: data).ticket
      guard ticket.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else { throw URLError(.badServerResponse) }
      url.fragment = "panel_ticket=\(ticket)"
    } catch let error as APIError where error.status == 404 {
      // Eski sunucu sürümleri mevcut panel girişini kullanır.
    }
    guard let result = url.url else { throw URLError(.badURL) }
    return result
  }
}

private struct PanelWebSurface: UIViewRepresentable {
  let browser: PanelBrowser
  let account: String
  let entry: URL

  func makeCoordinator() -> PanelBrowser { browser }

  func makeUIView(context: Context) -> UIView {
    browser.attach(account: account, entry: entry)
  }

  func updateUIView(_ uiView: UIView, context: Context) {}

  static func dismantleUIView(_ uiView: UIView, coordinator: PanelBrowser) {
    coordinator.release()
  }
}

@Observable
private final class PanelBrowser: NSObject, WKNavigationDelegate, WKUIDelegate {
  private(set) var loading = true
  private(set) var failed = false
  private(set) var hasPopup = false
  private var host: UIView?
  private var main: WKWebView?
  private var popup: WKWebView?
  private var entry: URL?

  func attach(account: String, entry: URL) -> UIView {
    let storefront = UIView()
    host = storefront
    let config = WKWebViewConfiguration()
    // Web oturumu Safari'den ve başka bir Salah hesabının panel oturumundan ayrıdır.
    if let id = UUID(uuidString: account) {
      config.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
    } else {
      config.websiteDataStore = .nonPersistent()
    }
    main = addView(configuration: config, to: storefront)
    self.entry = entry
    open()
    return storefront
  }

  private func addView(configuration: WKWebViewConfiguration, to parent: UIView) -> WKWebView {
    let view = WKWebView(frame: .zero, configuration: configuration)
    view.navigationDelegate = self
    view.uiDelegate = self
    view.allowsLinkPreview = false
    view.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(view)
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
      view.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
      view.topAnchor.constraint(equalTo: parent.topAnchor),
      view.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
    ])
    return view
  }

  func open() {
    guard let entry else { return }
    loading = true
    failed = false
    // Güncel giriş sayfasını yükle; eski panel sürümü tek kullanımlık bileti tanımayabilir.
    main?.load(URLRequest(url: entry, cachePolicy: .reloadIgnoringLocalCacheData))
  }

  private func allowed(_ url: URL?) -> Bool {
    guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    return parts.scheme == "https" && parts.host == "salah-app.com" &&
      parts.user == nil && parts.password == nil && (parts.port == nil || parts.port == 443)
  }

  func webView(
    _ view: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    let url = action.request.url
    let blankPopup = url?.absoluteString == "about:blank" && (view === popup || action.targetFrame == nil)
    if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
       let url, url.scheme == "https", !allowed(url), allowed(view.url) {
      UIApplication.shared.open(url)
    }
    decisionHandler(allowed(url) || blankPopup ? .allow : .cancel)
  }

  func webView(
    _ view: WKWebView, decidePolicyFor response: WKNavigationResponse,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
  ) {
    guard response.isForMainFrame else { decisionHandler(.allow); return }
    let url = response.response.url
    let blankPopup = view === popup && url?.absoluteString == "about:blank"
    let failedResponse = (response.response as? HTTPURLResponse).map { $0.statusCode >= 400 } ?? false
    if !(allowed(url) || blankPopup) || failedResponse {
      if view === main { fail() }
      decisionHandler(.cancel)
    } else {
      decisionHandler(.allow)
    }
  }

  func webView(
    _ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for action: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    guard action.sourceFrame.isMainFrame, allowed(view.url), let url = action.request.url else { return nil }
    if allowed(url) {
      view.load(action.request)
      return nil
    }
    guard url.absoluteString == "about:blank", popup == nil, let host else { return nil }
    let child = addView(configuration: configuration, to: host)
    popup = child
    hasPopup = true
    return child
  }

  func webViewDidClose(_ webView: WKWebView) {
    if webView === popup { closePopup() }
  }

  func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    if view === main { loading = true; failed = false }
  }

  func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
    if view === main { loading = false }
  }

  func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    if view === main, (error as NSError).code != NSURLErrorCancelled { fail() }
  }

  func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    if view === main, (error as NSError).code != NSURLErrorCancelled { fail() }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if webView === main { fail() } else if webView === popup { closePopup() }
  }

  private func fail() {
    loading = false
    failed = true
  }

  func printPopup(title: String) {
    guard let view = popup, UIPrintInteractionController.isPrintingAvailable else { return }
    let printer = UIPrintInteractionController.shared
    let info = UIPrintInfo(dictionary: nil)
    info.jobName = title
    printer.printInfo = info
    printer.printFormatter = view.viewPrintFormatter()
    let anchor = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    printer.present(from: anchor, in: view, animated: true)
  }

  func goBack() -> Bool {
    if hasPopup { closePopup(); return true }
    guard let view = main, view.canGoBack else { return false }
    view.goBack()
    return true
  }

  func checkDrafts(_ complete: @escaping (Bool) -> Void) {
    guard let view = main else { complete(false); return }
    view.evaluateJavaScript("Boolean(window.salahPanelHasDrafts?.())") { result, _ in
      complete(result as? Bool == true)
    }
  }

  private func closePopup() {
    popup?.stopLoading()
    popup?.removeFromSuperview()
    popup = nil
    hasPopup = false
  }

  func release() {
    closePopup()
    main?.stopLoading()
    main?.removeFromSuperview()
    main = nil
    host = nil
  }
}
