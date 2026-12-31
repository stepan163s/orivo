// From the project root after ./build.sh:
// swiftc Sources/Orivo/UI/Library/LampaResources.swift Tests/LampaSmoke.swift -o .build/check-lampa
// .build/check-lampa Orivo.app
import AppKit
import WebKit

// Load the packaged files in WebKit without starting Orivo, its servers or a user session.
@main
struct LampaSmoke {
    @MainActor static func main() async {
        guard CommandLine.arguments.count == 2,
              let app = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1])),
              let index = LampaResources.indexURL(in: app),
              index == app.resourceURL?.appendingPathComponent("Lampa/index.html") else {
            print("Missing app or incomplete Lampa resources")
            exit(1)
        }
        do {
            NSApplication.shared.setActivationPolicy(.prohibited)
            if try await loadsOffline(index) {
                print("Loaded Lampa, jQuery and CSS offline from \(index.path)")
                return
            }
            print("Timed out loading Lampa offline")
        } catch {
            print("WebKit check failed: \(error)")
        }
        exit(1)
    }

    @MainActor private static func loadsOffline(_ index: URL) async throws -> Bool {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let rules = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#
        guard let store = WKContentRuleListStore(url: temp),
              let offline = try await store.compileContentRuleList(forIdentifier: "offline", encodedContentRuleList: rules)
        else { throw URLError(.cannotLoadFromNetwork) }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(offline)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 600), configuration: config)
        view.loadFileURL(index, allowingReadAccessTo: index.deletingLastPathComponent())
        let loaded = """
            document.readyState === 'complete' &&
            typeof window.Lampa === 'object' && typeof window.jQuery === 'function' &&
            Array.from(document.styleSheets).some(s => s.href?.includes('/css/app.css'))
            """
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100))
            if let ready = try? await view.evaluateJavaScript(loaded) as? Bool, ready { return true }
        }
        return false
    }
}
