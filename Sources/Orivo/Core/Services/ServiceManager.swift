import Foundation
import Combine

@MainActor
public final class ServiceManager: ObservableObject {
    public static let shared = ServiceManager()
    
    @Published var services: [Service] = []
    @Published var statuses: [String: ServiceStatus] = [:]
    
    @Published public var resolvedTorrServerPort: Int = 8090
    @Published public var resolvedJackettPort: Int = 9117
    @Published public var resolvedConfigServerPort: Int = 8098
    @Published public var resolvedFlareSolverrPort: Int = 8191
    
    private let appSupportDir: URL
    private let configURL: URL
    public let servicesDir: URL

    
    private init() {
        AppPerfTracker.shared.start("ServiceManager Init")
        defer { AppPerfTracker.shared.stop("ServiceManager Init") }
        
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.appSupportDir = appSupport.appendingPathComponent("Orivo", isDirectory: true)
        self.configURL = appSupportDir.appendingPathComponent("config/services.json")
        self.servicesDir = appSupportDir.appendingPathComponent("services", isDirectory: true)
        
        setupDirectories()
        resolveDynamicPorts()
        loadServices()

    }
    
    private func isPortBusy(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return true }
        defer {
            close(fd)
        }
        
        var addr = sockaddr_in()
        addr.sin_len = __uint8_t(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = CFSwapInt16HostToBig(UInt16(port))
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        
        return rc < 0
    }
    
    private func resolveDynamicPorts() {
        AppPerfTracker.shared.start("Port Resolution")
        defer { AppPerfTracker.shared.stop("Port Resolution") }
        
        let rawTorr = SettingsManager.shared.settings.localPort("torrserver")
        let rawJackett = SettingsManager.shared.settings.localPort("jackett")
        let rawConfig = 8098
        let rawSolver = 8191
        
        var assigned = Set<Int>()
        func reserve(_ preferred: Int, fallback: Int) -> Int {
            var port = preferred
            if assigned.contains(port) || isPortBusy(port) {
                port = fallback
                while port < 65535 && (assigned.contains(port) || isPortBusy(port)) { port += 1 }
            }
            assigned.insert(port)
            return port
        }
        resolvedTorrServerPort = reserve(rawTorr, fallback: 8091)
        resolvedJackettPort = reserve(rawJackett, fallback: 9118)
        resolvedConfigServerPort = reserve(rawConfig, fallback: 8099)
        resolvedFlareSolverrPort = reserve(rawSolver, fallback: 8192)

        LogManager.shared.log(serviceId: "system", text: "Port resolution: TorrServer=\(resolvedTorrServerPort), Jackett=\(resolvedJackettPort), ConfigServer=\(resolvedConfigServerPort), FlareSolverr=\(resolvedFlareSolverrPort)")
    }
    
    private func setupDirectories() {
        try? FileManager.default.createDirectory(at: appSupportDir.appendingPathComponent("config"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: servicesDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: appSupportDir.appendingPathComponent("cache"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: appSupportDir.appendingPathComponent("logs"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: appSupportDir.appendingPathComponent("updates"), withIntermediateDirectories: true)
    }
    
    public func loadServices() {
        AppPerfTracker.shared.start("Load Services Config")
        defer { AppPerfTracker.shared.stop("Load Services Config") }
        
        if FileManager.default.fileExists(atPath: configURL.path) {
            do {
                let data = try Data(contentsOf: configURL)
                var decoded = try JSONDecoder().decode([Service].self, from: data)
                
                // Dynamically update port configuration for loaded services if collision detected
                for i in 0..<decoded.count {
                    if decoded[i].id == "torrserver" {
                        let torrDbPath = self.servicesDir.appendingPathComponent("torrserver").path
                        decoded[i].arguments = ["-p", String(resolvedTorrServerPort), "-d", torrDbPath]
                        decoded[i].healthEndpoint = "http://127.0.0.1:\(resolvedTorrServerPort)/echo"
                    } else if decoded[i].id == "jackett" {
                        decoded[i].arguments = ["--Port", String(resolvedJackettPort), "--NoUpdates"]
                        decoded[i].healthEndpoint = "http://127.0.0.1:\(resolvedJackettPort)/UI/Dashboard"
                    }
                }
                
                self.services = decoded
                saveServices()
            } catch {
                LogManager.shared.log(serviceId: "system", text: "Failed to load services.json: \(error.localizedDescription). Reverting to default.", isError: true)
                loadDefaultServices()
            }
        } else {
            loadDefaultServices()
        }
        
        for service in services {
            if statuses[service.id] == nil {
                statuses[service.id] = isBinaryInstalled(service: service) ? .stopped : .failed
            }
        }
    }
    
    private func loadDefaultServices() {
        let torrDbPath = servicesDir.appendingPathComponent("torrserver").path
        let torrserver = Service(
            id: "torrserver",
            name: "TorrServer",
            binaryName: "TorrServer",
            arguments: ["-p", String(resolvedTorrServerPort), "-d", torrDbPath],
            workingDirectory: nil,
            environment: nil,
            healthEndpoint: "http://127.0.0.1:\(resolvedTorrServerPort)/echo",
            restartPolicy: .onCrash,
            autoStart: true
        )
        
        let jackett = Service(
            id: "jackett",
            name: "Jackett",
            binaryName: "jackett",
            arguments: ["--Port", String(resolvedJackettPort), "--NoUpdates"],
            workingDirectory: nil,
            environment: nil,
            healthEndpoint: "http://127.0.0.1:\(resolvedJackettPort)/UI/Dashboard",
            restartPolicy: .onCrash,
            autoStart: true
        )
        
        self.services = [torrserver, jackett]
        saveServices()
    }
    
    public func saveServices() {
        do {
            let data = try JSONEncoder().encode(services)
            try data.write(to: configURL)
        } catch {
            LogManager.shared.log(serviceId: "system", text: "Failed to save services.json: \(error.localizedDescription)", isError: true)
        }
    }
    
    public func isBinaryInstalled(service: Service) -> Bool {
        let path = getBinaryPath(for: service)
        return FileManager.default.fileExists(atPath: path)
    }
    
    public func getBinaryPath(for service: Service) -> String {
        let folder = servicesDir.appendingPathComponent(service.id, isDirectory: true)
        return folder.appendingPathComponent(service.binaryName).path
    }
    
    public func setStatus(serviceId: String, status: ServiceStatus) {
        let old = statuses[serviceId] ?? .stopped
        guard old != status else { return }
        
        statuses[serviceId] = status
        if status == .healthy { awaitingProbe.remove(serviceId) }
        LogManager.shared.log(serviceId: serviceId, text: "Status changed from \(old.rawValue) to \(status.rawValue)")
        EventBus.shared.post(.serviceStatusChanged(serviceId: serviceId, oldStatus: old, newStatus: status))
    }
    
    private var awaitingProbe = Set<String>()

    @discardableResult
    func rollbackIfNeeded(_ id: String) -> Bool {
        guard awaitingProbe.remove(id) != nil, let service = service(id: id) else { return false }
        Task {
            guard await stopAndWait(id) else { return }
            do {
                try ComponentInstall.restore(target: servicesDir.appendingPathComponent(id),
                    backup: servicesDir.appendingPathComponent(".previous-" + id), name: service.binaryName)
                LogManager.shared.log(serviceId: id, text: "Restored previous component after failed startup")
                start(serviceId: id)
            } catch {
                setStatus(serviceId: id, status: .failed)
                LogManager.shared.log(serviceId: id, text: "Rollback failed: " + error.localizedDescription, isError: true)
            }
        }
        return true
    }

    private var stopping: [String: Task<Bool, Never>] = [:]
    private var generation: [String: UUID] = [:]
    func currentRun(_ id: String) -> UUID? { generation[id] }

    public func start(serviceId: String) {
        guard stopping[serviceId] == nil, ![.installing, .repairing].contains(statuses[serviceId] ?? .stopped),
              SettingsManager.shared.settings.enabled(serviceId) else { return }
        let run = UUID()
        generation[serviceId] = run
        guard !SettingsManager.shared.settings.useExternalServers else {
            LogManager.shared.log(serviceId: serviceId, text: "Cannot start local service: External servers mode is enabled.")
            return
        }
        guard let service = services.first(where: { $0.id == serviceId }) else { return }
        
        let path = getBinaryPath(for: service)
        guard FileManager.default.fileExists(atPath: path) else {
            setStatus(serviceId: serviceId, status: .failed)
            LogManager.shared.log(serviceId: serviceId, text: "Binary not found. Please run installation or repair.", isError: true)
            return
        }
        
        if serviceId == "jackett" {
            configureJackettFlareSolverr()
        }
        
        setStatus(serviceId: serviceId, status: .starting)
        
        // Asynchronously check if the port is already active (adopting a running system/brew copy)
        checkIfPortActive(endpoint: service.healthEndpoint) { [weak self] isActive in
            DispatchQueue.main.async {
                guard let self, self.generation[serviceId] == run else { return }
                if isActive {
                    LogManager.shared.log(serviceId: serviceId, text: "Detected active external instance already running on the target port. Adopting it.")
                    self.setStatus(serviceId: serviceId, status: .healthy)
                } else {
                    // Try to launch Orivo's own child process copy
                    do {
                        try ProcessSupervisor.shared.launch(service: service, binaryPath: path)
                    } catch {
                        self.setStatus(serviceId: serviceId, status: .failed)
                        self.rollbackIfNeeded(serviceId)
                        LogManager.shared.log(serviceId: serviceId, text: "Failed to launch service: \(error.localizedDescription)", isError: true)
                    }
                }
            }
        }
    }
    
    public func repairAndStart(serviceId: String) {
        guard statuses[serviceId] != .installing, statuses[serviceId] != .repairing else { return }
        Task {
            guard await stopAndWait(serviceId) else { return }
            installStopped(serviceId: serviceId)
        }
    }

    private func installStopped(serviceId: String) {
        guard let release = UpdateManager.shared.getOnboardingRelease(for: serviceId) else { return }
        let installed = service(id: serviceId).map { isBinaryInstalled(service: $0) } ?? false
        UpdateManager.shared.startInstallation(serviceId: serviceId, urlString: release.url, sha256: release.sha256) { success in
            if success {
                if installed { self.awaitingProbe.insert(serviceId) }
                self.start(serviceId: serviceId)
            }
        }
    }
    
    private func checkIfPortActive(endpoint: String, completion: @escaping @Sendable (Bool) -> Void) {
        guard let url = URL(string: endpoint) else {
            completion(false)
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 1.0
        
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if error != nil {
                completion(false)
                return
            }
            if let httpResponse = response as? HTTPURLResponse {
                completion(ServiceProbe.accepts(url: url, status: httpResponse.statusCode, data: data))
            } else {
                completion(false)
            }
        }
        task.resume()
    }
    
    func stopAndWait(_ id: String) async -> Bool {
        if let task = stopping[id] { return await task.value }
        generation[id] = nil
        setStatus(serviceId: id, status: .stopping)
        let task = Task {
            let ok = await ProcessSupervisor.shared.terminateOwned(id)
            stopping[id] = nil
            setStatus(serviceId: id, status: ok ? .stopped : .failed)
            return ok
        }
        stopping[id] = task
        return await task.value
    }

    public func stop(serviceId: String) {
        Task { _ = await stopAndWait(serviceId) }
    }

    public func restart(serviceId: String) {
        Task {
            if await stopAndWait(serviceId) { start(serviceId: serviceId) }
        }
    }

    public func startAllAutoStartServices() {
        guard !SettingsManager.shared.settings.useExternalServers else {
            LogManager.shared.log(serviceId: "system", text: "External servers mode enabled. Local services auto-start skipped.")
            return
        }
        
        for service in services where service.autoStart {
            if isBinaryInstalled(service: service) {
                start(serviceId: service.id)
            } else {
                LogManager.shared.log(serviceId: service.id, text: "AutoStart skipped: binary not installed.")
            }
        }
    }
    
    public func stopAllServices() {
        for service in services {
            if statuses[service.id]?.isRunning ?? false {
                stop(serviceId: service.id)
            }
        }
    }
    
    public func service(id: String) -> Service? {
        return services.first(where: { $0.id == id })
    }
    
    private func configureJackettFlareSolverr() {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        let configPath = home.appendingPathComponent("Library/Application Support/Jackett/ServerConfig.json")
        
        guard fileManager.fileExists(atPath: configPath.path) else { return }
        
        do {
            let data = try Data(contentsOf: configPath)
            if var json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                json["FlareSolverrUrl"] = "http://127.0.0.1:\(resolvedFlareSolverrPort)/"
                let updatedData = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
                try updatedData.write(to: configPath)
                LogManager.shared.log(serviceId: "system", text: "Jackett FlareSolverr URL auto-configured to http://127.0.0.1:\(resolvedFlareSolverrPort)/")
            }
        } catch {
            LogManager.shared.log(serviceId: "system", text: "Failed to auto-configure Jackett FlareSolverr: \(error.localizedDescription)", isError: true)
        }
    }
}

extension AppSettings {
    func enabled(_ id: String) -> Bool { id == "jackett" ? useJackett : useTorrServer }
    func localPort(_ id: String) -> Int {
        let jackett = id == "jackett"
        let url = URLComponents(string: jackett ? jackettHost : torrserverHost)
        let raw = jackett ? jackettHost : torrserverHost
        if let port = Int(raw) ?? url?.port, (1024...65535).contains(port) { return port }
        return jackett ? 9117 : 8090
    }
}

enum ServiceProbe {
    static func accepts(url: URL, status: Int, data: Data?) -> Bool {
        guard status == 200, let data else { return false }
        let body = String(decoding: data.prefix(32768), as: UTF8.self).lowercased()
        if url.path == "/echo" { return body.hasPrefix("matrix.") || body.hasPrefix("torrserver") }
        return body.contains("jackett")
    }
}
