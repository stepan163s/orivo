import Foundation
import ServiceManagement
import Combine

@MainActor
public final class SettingsManager: ObservableObject {
    public static let shared = SettingsManager()
    
    @Published public var settings: AppSettings = .defaultSettings
    
    private let configURL: URL
    
    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.configURL = appSupport.appendingPathComponent("Orivo/config/settings.json")
        loadSettings()
    }
    
    private var persisted: [String:String]?
    private var pendingSave: Task<Void, Never>?
    private var lastLaunch: Bool?
    private let writer = DispatchQueue(label: "com.orivo.settings.write")
    @Published private(set) var storageError: String?
    private let fields: [String: WritableKeyPath<AppSettings,String>] = [
        "externalJackettApiKey": \.externalJackettApiKey,
        "cubToken": \.cubToken,
        "tmdbApiKey": \.tmdbApiKey,
        "traktToken": \.traktToken,
        "traktClientSecret": \.traktClientSecret,
        "kinoriumToken": \.kinoriumToken,
    ]

    public func loadSettings() {
        let dir = configURL.deletingLastPathComponent()
        let legacy = dir.appendingPathComponent(".secrets.dat")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let exists = FileManager.default.fileExists(atPath: configURL.path)
            let data = exists ? try Data(contentsOf: configURL) : Data("{}".utf8)
            if exists { settings = try JSONDecoder().decode(AppSettings.self, from: data) }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let stored = try KeychainHelper.read()
            var values: [String:String] = [:]
            if let stored { values = stored }
            else {
                values = try KeychainHelper.legacy(legacy)
                for key in fields.keys where values[key] == nil { values[key] = json?[key] as? String }
                values = values.filter { !$0.value.isEmpty }
                if !values.isEmpty { try KeychainHelper.write(values) }
            }
            for (key, field) in fields { settings[keyPath: field] = values[key] ?? "" }
            if !exists || fields.keys.contains(where: { json?[$0] != nil }) {
                try JSONEncoder().encode(settings).write(to: configURL, options: .atomic)
            }
            if FileManager.default.fileExists(atPath: legacy.path) { try FileManager.default.removeItem(at: legacy) }
            persisted = values
            storageError = nil
        } catch { failed(error) }
    }

    private func failed(_ error: Error) {
        storageError = "Не удалось загрузить или сохранить настройки. Проверьте доступ к связке ключей и диску."
        LogManager.shared.log(serviceId: "system", text: "Settings storage error \((error as NSError).code)", isError: true)
    }

    public func saveSettings() {
        pendingSave?.cancel()
        pendingSave = nil
        guard let persisted else { return } // never overwrite unreadable credentials
        let set = settings
        let values = fields.mapValues { set[keyPath: $0] }.filter { !$0.value.isEmpty }
        do {
            if values != persisted {
                try KeychainHelper.write(values)
                self.persisted = values
            }
            storageError = nil
        } catch { failed(error); return }
        let url = configURL
        writer.async {
            do { try JSONEncoder().encode(set).write(to: url, options: .atomic) }
            catch { Task { @MainActor in self.failed(error) } }
        }
        if lastLaunch != set.launchAtLogin {
            lastLaunch = set.launchAtLogin
            updateLaunchAtLogin()
        }
    }

    public func flush() {
        if pendingSave != nil { saveSettings() }
        writer.sync {}
    }

    public func updateSetting<T>(_ keyPath: WritableKeyPath<AppSettings, T>, value: T) {
        self.settings[keyPath: keyPath] = value
        if let text = value as? String, !text.isEmpty {
            pendingSave?.cancel()
            pendingSave = Task {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                saveSettings()
            }
        } else {
            saveSettings()
        }
        if keyPath == \AppSettings.useJackett || keyPath == \AppSettings.useTorrServer {
            let id = keyPath == \AppSettings.useJackett ? "jackett" : "torrserver"
            if settings.enabled(id) { ServiceManager.shared.start(serviceId: id) }
            else { ServiceManager.shared.stop(serviceId: id) }
        }
    }

    private func updateLaunchAtLogin() {
        let enabled = settings.launchAtLogin
        let appService = SMAppService.mainApp
        
        do {
            if enabled {
                switch appService.status {
                case .enabled:
                    break
                default:
                    try appService.register()
                    LogManager.shared.log(serviceId: "system", text: "Successfully registered Orivo for Launch at Login.")
                }
            } else {
                switch appService.status {
                case .notRegistered:
                    break
                default:
                    try appService.unregister()
                    LogManager.shared.log(serviceId: "system", text: "Successfully unregistered Orivo for Launch at Login.")
                }
            }
        } catch {
            LogManager.shared.log(serviceId: "system", text: "SMAppService registration warning: \(error.localizedDescription). This is expected if the binary is run standalone rather than inside an installed Orivo.app package.", isError: false)
        }
    }
}
