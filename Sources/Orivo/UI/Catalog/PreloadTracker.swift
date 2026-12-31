import SwiftUI

public final class PreloadTracker: @unchecked Sendable {
    public static let shared = PreloadTracker()
    private var clickTimes: [String: Date] = [:]
    private var preloadingTasks: [String: Task<TMDBMediaDetail, any Error>] = [:]
    private var preloadingTorrentTasks: [String: Task<[JackettResult], any Error>] = [:]
    private let lock = NSLock()

    public func start(for mediaId: String) {
        lock.lock()
        clickTimes[mediaId] = Date()
        lock.unlock()
    }

    public func pop(for mediaId: String) -> Date? {
        lock.lock()
        let time = clickTimes.removeValue(forKey: mediaId)
        lock.unlock()
        return time
    }

    public func startPreload(media: TMDBMedia) {
        lock.lock()
        clickTimes[media.libraryKey] = Date()

        // 1. Movie details preload
        if preloadingTasks[media.libraryKey] == nil {
            let task = Task<TMDBMediaDetail, any Error> {
                let isTV = media.isSeries
                let fetchedDetails: TMDBMediaDetail
                if isTV {
                    fetchedDetails = try await TMDBClient.shared.fetchTVShowDetails(id: media.id)
                } else {
                    fetchedDetails = try await TMDBClient.shared.fetchMovieDetails(id: media.id)
                }

                // Prefetch the poster in background immediately
                if let posterURL = fetchedDetails.posterURL {
                    Task {
                        _ = try? await PreloadTracker.preloadImage(url: posterURL)
                    }
                }

                return fetchedDetails
            }
            preloadingTasks[media.libraryKey] = task
        }

        // 2. Movie torrent search preload (only for Movies, TV shows search per-episode later)
        let isTV = media.isSeries
        if !isTV && preloadingTorrentTasks[media.libraryKey] == nil {
            let torrentTask = Task<[JackettResult], any Error> {
                return try await JackettClient.shared.search(query: media.computedTitle)
            }
            preloadingTorrentTasks[media.libraryKey] = torrentTask
        }

        lock.unlock()
    }

    public func getPreloadedTask(for mediaId: String) -> Task<TMDBMediaDetail, any Error>? {
        lock.lock()
        let task = preloadingTasks.removeValue(forKey: mediaId)
        lock.unlock()
        return task
    }

    public func getPreloadedTorrentTask(for mediaId: String) -> Task<[JackettResult], any Error>? {
        lock.lock()
        let task = preloadingTorrentTasks.removeValue(forKey: mediaId)
        lock.unlock()
        return task
    }

    public static func preloadImage(url: URL) async throws -> NSImage {
        if let cached = ImageCache.shared.get(for: url) {
            return cached
        }
        let (data, _) = try await MovieDetailView.prefetchSession.data(from: url)
        guard let nsImage = NSImage(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        ImageCache.shared.set(nsImage, for: url)
        return nsImage
    }
}
