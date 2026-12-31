import Foundation
import Combine

@MainActor
public final class LibraryManager: ObservableObject {
    private static var loaded: LibraryManager?
    public static var shared: LibraryManager {
        if let loaded { return loaded }
        let manager = LibraryManager()
        loaded = manager
        return manager
    }
    static func flushIfLoaded() { loaded?.flush() }
    
    @Published public var favorites: [TMDBMedia] = []
    @Published public var history: [TMDBMedia] = []
    
    private let favoritesURL: URL
    private let historyURL: URL
    
    private var unreadable = Set<URL>()
    private let writer = DispatchQueue(label: "com.orivo.library.write")
    func flush() { writer.sync {} }

    private var ignoreCloudHistory: Bool {
        get { UserDefaults.standard.bool(forKey: "ignoreCloudHistoryAfterClear") }
        set { UserDefaults.standard.set(newValue, forKey: "ignoreCloudHistoryAfterClear") }
    }

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Orivo/library")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        
        self.favoritesURL = dir.appendingPathComponent("favorites.json")
        self.historyURL = dir.appendingPathComponent("history.json")
        
        loadAll()
    }
    
    public func loadAll() {
        AppPerfTracker.shared.start("Load Library Local Data")
        defer { AppPerfTracker.shared.stop("Load Library Local Data") }
        
        func load(_ file: URL) -> [TMDBMedia] {
            guard FileManager.default.fileExists(atPath: file.path) else { return [] }
            do { return try JSONDecoder().decode([TMDBMedia].self, from: Data(contentsOf: file)) }
            catch {
                LogManager.shared.log(serviceId: "system", text: "Library decoding failed for " + file.lastPathComponent, isError: true)
                unreadable.insert(file)
                return []
            }
        }
        favorites = load(favoritesURL)
        history = load(historyURL)

        Task {
            await syncWithCUB()
        }
    }
    
    public func syncWithCUB() async {
        let settings = SettingsManager.shared.settings
        guard !settings.cubToken.isEmpty else { return }
        
        AppPerfTracker.shared.start("Library CUB Sync")
        defer { AppPerfTracker.shared.stop("Library CUB Sync") }
        
        LogManager.shared.log(serviceId: "system", text: "LibraryManager: Starting CUB synchronization...")
        do {
            let cubBookmarks = try await CUBClient.shared.fetchBookmarks()
            
            await MainActor.run {
                var updated = false
                for cubItem in cubBookmarks {
                    if !self.favorites.contains(where: { $0.id == cubItem.id && $0.isSeries == (cubItem.type == "tv") }) {
                        let media = TMDBMedia(
                            id: cubItem.id,
                            title: cubItem.title,
                            name: cubItem.title,
                            overview: nil,
                            posterPath: nil,
                            backdropPath: nil,
                            voteAverage: nil,
                            releaseDate: nil,
                            firstAirDate: nil,
                            mediaType: cubItem.type
                        )
                        self.favorites.append(media)
                        updated = true
                    }
                }
                if updated {
                    self.saveFavorites()
                }
            }
            
            guard !ignoreCloudHistory else { return }
            let cubHistory = try await CUBClient.shared.fetchTimeline()
            await MainActor.run {
                var updated = false
                for cubItem in cubHistory where !ignoreCloudHistory && cubItem.time > 0 {
                    if !self.history.contains(where: { $0.id == cubItem.id && $0.isSeries == (cubItem.type == "tv") }) {
                        let media = TMDBMedia(
                            id: cubItem.id,
                            title: "ID \(cubItem.id)",
                            name: nil,
                            overview: nil,
                            posterPath: nil,
                            backdropPath: nil,
                            voteAverage: nil,
                            releaseDate: nil,
                            firstAirDate: nil,
                            mediaType: cubItem.type ?? "movie"
                        )
                        self.history.append(media)
                        updated = true
                    }
                }
                if updated {
                    self.saveHistory()
                }
            }
        } catch {
            LogManager.shared.log(serviceId: "system", text: "LibraryManager: CUB sync failed: \(error.localizedDescription)", isError: true)
        }
    }
    
    private func persist(_ snapshot: [TMDBMedia], at url: URL) {
        guard !unreadable.contains(url) else { return }
        writer.async {
            do { try JSONEncoder().encode(snapshot).write(to: url, options: .atomic) }
            catch { LogManager.shared.log(serviceId: "system", text: "Library save failed: \(error.localizedDescription)", isError: true) }
        }
    }

    public func saveFavorites() { persist(favorites, at: favoritesURL) }
    public func saveHistory() { persist(history, at: historyURL) }

    func restoreCloudHistory() async {
        ignoreCloudHistory = false
        await syncWithCUB()
    }

    public func toggleFavorite(media: TMDBMedia) {
        if favorites.contains(where: { $0 == media }) {
            favorites.removeAll(where: { $0 == media })
        } else {
            favorites.append(media)
        }
        saveFavorites()
    }
    
    public func isFavorite(media: TMDBMedia) -> Bool {
        return favorites.contains(where: { $0 == media })
    }
    
    public func addToHistory(media: TMDBMedia) {
        history.removeAll(where: { $0 == media })
        history.insert(media, at: 0)
        if history.count > 50 {
            history.removeLast()
        }
        saveHistory()
    }
    
    public func clearHistory() {
        ignoreCloudHistory = true
        history.removeAll()
        saveHistory()
    }
}
