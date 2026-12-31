import SwiftUI
import WebKit

public enum KinoriumLoginResult: Sendable {
    case cookie(cookieString: String, cookies: [HTTPCookie])
    case deepLink(rawURL: String, parameters: [String: String])
}

public struct KinoriumLoginSheet: View {
    let url: URL
    let onComplete: (KinoriumLoginResult) -> Void
    let onCancel: () -> Void
    
    public init(url: URL, onComplete: @escaping (KinoriumLoginResult) -> Void, onCancel: @escaping () -> Void) {
        self.url = url
        self.onComplete = onComplete
        self.onCancel = onCancel
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Авторизация через Кинориум")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Button("Отмена") {
                    onCancel()
                }
                .buttonStyle(BorderedButtonStyle())
            }
            .padding(12)
            .background(Color.white.opacity(0.02))
            
            Divider()
                .background(Color.white.opacity(0.1))
            
            KinoriumWebView(url: url, onComplete: onComplete)
        }
        .frame(width: 600, height: 750)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(.dark)
    }
}

struct KinoriumWebView: NSViewRepresentable {
    let url: URL
    let onComplete: (KinoriumLoginResult) -> Void
    
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        
        
        // Set standard macOS Safari User Agent to prevent Google OAuth block
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        
        let request = URLRequest(url: url)
        webView.load(request)
        return webView
    }
    
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: KinoriumWebView
        
        init(_ parent: KinoriumWebView) {
            self.parent = parent
        }
        
        // Handle target="_blank" and window.open by forcing the link to load in the current web view
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let dummyWebView = WKWebView(frame: .zero, configuration: configuration)
            return dummyWebView
        }
        
        private func checkForCookies(in webView: WKWebView) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                let profileCookies = cookies.filter {
                    let domain = $0.domain.lowercased()
                    return domain == "kinorium.com" || domain.hasSuffix(".kinorium.com")
                }
                let cookieString = profileCookies
                    .filter { $0.name == "auth" || $0.name == "PHPSESSID" }
                    .map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                if KinoriumClient.hasSessionCookies(cookieString) {
                    LogManager.shared.log(serviceId: "system", text: "KinoriumWebView: Login cookies intercepted successfully!")
                    DispatchQueue.main.async {
                        self.parent.onComplete(.cookie(cookieString: cookieString, cookies: profileCookies))
                    }
                }
            }
        }
        
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url {
                
                // Bypass Google's regional SetSID domain synchronization hangs on .ru domains
                if url.path.contains("/accounts/SetSID"),
                   let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
                   let continueItem = components.queryItems?.first(where: { $0.name == "continue" }),
                   let continueVal = continueItem.value,
                   let continueURL = URL(string: continueVal) {
                    
                    
                    DispatchQueue.main.async {
                        webView.load(URLRequest(url: continueURL))
                    }
                    decisionHandler(.cancel)
                    return
                }
                
                if url.scheme == "kinorium" {
                    
                    if let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
                       let queryItems = components.queryItems {
                        let itemsMap = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })
                        
                        DispatchQueue.main.async {
                            self.parent.onComplete(.deepLink(rawURL: url.absoluteString, parameters: itemsMap))
                        }
                    }
                    
                    decisionHandler(.cancel)
                    return
                }
            }
            checkForCookies(in: webView)
            decisionHandler(.allow)
        }
        
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            checkForCookies(in: webView)
        }
        
        func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
            checkForCookies(in: webView)
        }
        
        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            checkForCookies(in: webView)
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkForCookies(in: webView)
        }
        
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            LogManager.shared.log(serviceId: "system", text: "KinoriumWebView: Web content process terminated (crashed)!", isError: true)
            webView.reload()
        }
    }
}
