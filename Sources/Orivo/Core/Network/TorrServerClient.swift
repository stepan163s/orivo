import Foundation

public struct TorrServerRequest: Codable {
    public let action: String
    public let link: String?
    public let hash: String?
    public let title: String?
    public let save_to_db: Bool?
    
    public init(action: String, link: String? = nil, hash: String? = nil, title: String? = nil, saveToDB: Bool? = nil) {
        self.action = action
        self.link = link
        self.hash = hash
        self.title = title
        self.save_to_db = saveToDB
    }
}

public struct TorrServerAddResponse: Codable {
    public let hash: String
    public let title: String?
    public let files: [TorrServerFile]?
    
    enum CodingKeys: String, CodingKey {
        case hash
        case title
        case files = "file_stats"
    }
}

public struct TorrServerFile: Codable, Identifiable, Hashable {
    public var id: Int { index }
    public let index: Int
    public let path: String
    public let size: Int64
    
    public var formattedSize: String {
        let gb = Double(size) / (1024 * 1024 * 1024)
        if gb >= 1.0 {
            return String(format: "%.2f ГБ", gb)
        } else {
            let mb = Double(size) / (1024 * 1024)
            return String(format: "%.1f МБ", mb)
        }
    }
    
    public var filename: String {
        return (path as NSString).lastPathComponent
    }
    
    public func hash(into hasher: inout Hasher) {
        hasher.combine(index)
        hasher.combine(path)
    }
    
    enum CodingKeys: String, CodingKey {
        case index = "id"
        case path = "path"
        case size = "length"
    }
}

public struct TorrServerStatusResponse: Codable {
    public let hash: String
    public let title: String?
    public let status: Int? // 0: Idle, 1: Getting Info, 2: Preloading, 3: Downloading/Working
    public let stat_string: String?
    public let preload_size: Int64?
    public let loaded_size: Int64?
    public let download_speed: Double?
    public let active_peers: Int?
    public let total_peers: Int?
    public let files: [TorrServerFile]?
    
    public var bufferingProgress: Double {
        if let statString = stat_string, !statString.isEmpty {
            let pattern = "(\\d+)%"
            if let regex = try? NSRegularExpression(pattern: pattern, options: []),
               let match = regex.firstMatch(in: statString, options: [], range: NSRange(statString.startIndex..., in: statString)) {
                if let range = Range(match.range(at: 1), in: statString),
                   let percent = Double(statString[range]) {
                    return percent / 100.0
                }
            }
        }
        guard let loaded = loaded_size, let preload = preload_size, preload > 0 else { return 0 }
        return min(Double(loaded) / Double(preload), 1.0)
    }
    
    public var formattedSpeed: String {
        guard let speed = download_speed else { return "0 КБ/с" }
        let mb = speed / (1024 * 1024)
        if mb >= 1.0 {
            return String(format: "%.1f МБ/с", mb)
        } else {
            let kb = speed / 1024
            return String(format: "%.0f КБ/с", kb)
        }
    }
    
    enum CodingKeys: String, CodingKey {
        case hash, title
        case status = "stat"
        case stat_string = "stat_string"
        case preload_size = "preload_size"
        case loaded_size = "loaded_size"
        case download_speed = "download_speed"
        case active_peers = "active_peers"
        case total_peers = "total_peers"
        case files = "file_stats"
    }
}

public final class TorrServerClient: Sendable {
    public static let shared = TorrServerClient()
    
    private func getBaseURL() async -> String {
        return await MainActor.run {
            let settings = SettingsManager.shared.settings
            if settings.useExternalServers && !settings.externalTorrServerHost.isEmpty {
                return settings.externalTorrServerHost
            } else {
                let port = ServiceManager.shared.resolvedTorrServerPort
                return "http://127.0.0.1:\(port)"
            }
        }
    }
    
    private func post<T: Codable>(endpoint: String, request: TorrServerRequest) async throws -> T {
        guard await MainActor.run(body: { SettingsManager.shared.settings.useExternalServers || SettingsManager.shared.settings.useTorrServer }) else { throw URLError(.notConnectedToInternet) }
        let base = await getBaseURL()
        guard let url = URL(string: "\(base)\(endpoint)") else {
            throw URLError(.badURL)
        }
        
        var urlRequest = URLRequest(url: url)
        urlRequest.timeoutInterval = 10
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("close", forHTTPHeaderField: "Connection") // Bypasses idle socket keep-alive timeout race condition
        
        let encoder = JSONEncoder()
        urlRequest.httpBody = try encoder.encode(request)
        
        var lastError: Error?
        let attempts = request.action == "add" ? 1 : 2
        for attempt in 1...attempts {
            try Task.checkCancellation()
            do {
                let (data, response) = try await URLSession.shared.data(for: urlRequest)
                if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode != 200 {
                    LogManager.shared.log(serviceId: "system", text: "TorrServer returned status \(httpResponse.statusCode) for \(endpoint)", isError: true)
                    throw URLError(.badServerResponse)
                }
                guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                let decoder = JSONDecoder()
                return try decoder.decode(T.self, from: data)
            } catch {
                lastError = error
                LogManager.shared.log(serviceId: "system", text: "TorrServer API POST failed (attempt \(attempt)/\(attempts)): \(error.localizedDescription)", isError: true)
                if attempt < attempts {
                    // Quick sleep before retrying on a fresh TCP socket
                    try await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
        throw lastError ?? URLError(.unknown)
    }
    
    public func addTorrent(link: String, title: String) async throws -> TorrServerAddResponse {
        let req = TorrServerRequest(action: "add", link: link, title: title, saveToDB: true)
        return try await post(endpoint: "/torrents", request: req)
    }
    
    public func getTorrentStatus(hash: String) async throws -> TorrServerStatusResponse {
        let req = TorrServerRequest(action: "get", hash: hash)
        return try await post(endpoint: "/torrents", request: req)
    }
    
    @MainActor
    public func getPlayURL(hash: String, fileIndex: Int, filename: String) -> String {
        let settings = SettingsManager.shared.settings
        let base: String
        if settings.useExternalServers && !settings.externalTorrServerHost.isEmpty {
            base = settings.externalTorrServerHost
        } else {
            let port = ServiceManager.shared.resolvedTorrServerPort
            base = "http://127.0.0.1:\(port)"
        }
            
        guard let escapedFilename = filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return "\(base)/stream/?link=\(hash)&index=\(fileIndex)&play"
        }
        return "\(base)/stream/\(escapedFilename)?link=\(hash)&index=\(fileIndex)&play"
    }
}
