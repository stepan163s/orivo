import Foundation

enum LampaResources {
    static func indexURL(in bundle: Bundle = .main) -> URL? {
        // SwiftPM's generated Bundle.module can trap if the build tree is gone.
        // A packaged app must only read its own signed resources.
        let resources: URL
        if bundle.bundleURL.pathExtension == "app" {
            guard let url = bundle.resourceURL else { return nil }
            resources = url
        } else {
            // `swift run` places the resource bundle beside the executable.
            let package = bundle.bundleURL.appendingPathComponent("Orivo_Orivo.bundle", isDirectory: true)
            guard let url = Bundle(url: package)?.resourceURL else { return nil }
            resources = url
        }

        let directory = resources.appendingPathComponent("Lampa", isDirectory: true)
        for asset in ["index.html", "app.min.js", "css/app.css", "vender/jquery/jquery.js"] {
            let file = directory.appendingPathComponent(asset)
            guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isReadableKey]),
                  info.isRegularFile == true, info.isReadable == true, (info.fileSize ?? 0) > 0 else {
                return nil
            }
        }
        return directory.appendingPathComponent("index.html")
    }
}
