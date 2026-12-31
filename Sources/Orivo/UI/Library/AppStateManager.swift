import SwiftUI

public struct KinoriumRatingTarget: Identifiable, Sendable {
    public var id: String { kinoriumID }
    public let kinoriumID: String
    public let title: String
}

@MainActor
public class AppStateManager: ObservableObject {
    public static let shared = AppStateManager()
    
    @Published public var activePlayer: MpvPlayer? = nil
    @Published public var activePlayerTitle: String = ""
    @Published public var activePlayerURL: String = ""
    @Published public var activePlayerMediaId: Int? = nil
    @Published public var activePlayerKinoriumID: String? = nil
    @Published public var kinoriumRatingTarget: KinoriumRatingTarget? = nil
    
    @Published public var hudMessage: String? = nil
    @Published public var hudIsSuccess: Bool = true
    
    public var onPlayerProgress: (@MainActor @Sendable (Double, Double) -> Void)? = nil
    public var onPlayerStateChanged: (@MainActor @Sendable (Bool) -> Void)? = nil
    public var onClosePlayerRequested: (@MainActor @Sendable () -> Void)? = nil
    
    private init() {}
    
    private var progress = WatchProgress()
    private var episodeID: Int?
    private var isSeries = false
    private var pendingHistory: TMDBMedia?
    private var kinoriumSession = ""
    private var lastSyncTime = Date.distantPast
    private var hudDismissTask: Task<Void, Never>? = nil
    
    public func showHUD(message: String, isSuccess: Bool) {
        hudDismissTask?.cancel()
        self.hudMessage = message
        self.hudIsSuccess = isSuccess
        
        hudDismissTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000) // 3 seconds
            guard !Task.isCancelled else { return }
            self.hudMessage = nil
        }
    }
    
    public func play(url: String, title: String, media: TMDBMedia? = nil) {
        let mediaId = media?.id
        let kinoriumID = media?.kinoriumID
        LogManager.shared.log(serviceId: "system", text: "AppStateManager: play called, URL: \(url), Title: \(title), mediaId: \(mediaId ?? -1), kinoriumID: \(kinoriumID ?? "nil")")
        // Destroy the old player instance if any
        if let player = activePlayer {
            player.destroy()
        }
        
        let player = MpvPlayer()
        self.activePlayerTitle = title
        self.activePlayerURL = url
        self.activePlayerMediaId = mediaId
        self.activePlayerKinoriumID = kinoriumID
        progress = WatchProgress()
        isSeries = media?.isSeries ?? false
        episodeID = media?.episodeID
        self.pendingHistory = media
        self.activePlayer = player
        self.kinoriumSession = SettingsManager.shared.settings.kinoriumToken
        self.lastSyncTime = Date.distantPast
        
        // Resolve Kinorium ID dynamically in the background if not provided
        if kinoriumID == nil, !isSeries, media?.computedReleaseYear.count == 4, !kinoriumSession.isEmpty {
            Task { [weak player] in
                let cleanTitle = media?.computedTitle ?? String(title.prefix { $0 != "[" })
                let resolved = try? await KinoriumClient.shared.resolveMovieID(
                    title: cleanTitle, year: media?.computedReleaseYear, originalTitle: media?.computedOriginalTitle
                )
                guard let player, activePlayer === player else { return }
                activePlayerKinoriumID = resolved
            }
        }
        
        player.onPlaybackProgress = { [weak self, weak player] current, total in
            DispatchQueue.main.async {
                guard let player else { return }
                self?.updateProgress(from: player, current: current, total: total)
            }
        }
        
        player.onPlaybackStateChanged = { [weak self] playing in
            DispatchQueue.main.async {
                self?.onPlayerStateChanged?(playing)
            }
        }
        
        player.play(url: url)
    }
    
    func updateProgress(from player: MpvPlayer, current: Double, total: Double) {
        guard activePlayer === player else { return }
        self.onPlayerProgress?(current, total)
        // mpv also reports duration and position zero while opening a stream.
        guard current.isFinite, current > 0 else { return }
        progress.record(current)
        guard progress.watched > 0 else { return }
        if let media = pendingHistory {
            pendingHistory = nil
            LibraryManager.shared.addToHistory(media: media)
        }
        
        if let mediaId = self.activePlayerMediaId {
            let now = Date()
            if now.timeIntervalSince(lastSyncTime) >= 10.0 {
                lastSyncTime = now
                
                if !isSeries {
                    Task {
                        do { try await CUBClient.shared.updateTimeline(mediaId: mediaId, time: current, duration: total) }
                        catch { LogManager.shared.log(serviceId: "system", text: "CUB timeline sync failed", isError: true) }
                    }
                }
                let progressPct = total > 0 ? min(Double(progress.watched) / total * 100, 100) : 0
                guard !isSeries || episodeID != nil else { return }
                let episode = episodeID
                Task {
                    await TraktClient.shared.scrobbleProgress(mediaId: mediaId, episodeID: episode, progress: progressPct)
                }
            }
        }
    }
    
    public func closePlayer() {
        if let player = activePlayer {
            let current = player.currentTime
            let duration = player.duration
            let progressPct = duration > 0 ? (current / duration) : 0.0
            
            // If they watched 90% or more of the movie, and it is a Kinorium movie
            if let kinoriumID = activePlayerKinoriumID, !isSeries, progress.completed(duration),
               !kinoriumSession.isEmpty, kinoriumSession == SettingsManager.shared.settings.kinoriumToken {
                let title = activePlayerTitle
                
                // Automatically mark as watched on Kinorium
                Task {
                    do {
                        try await KinoriumClient.shared.setMovieStatus(movieID: kinoriumID, status: .watched)
                        LogManager.shared.log(serviceId: "system", text: "Kinorium: Automatically set status to 'watched' for movie \(kinoriumID)")
                        await MainActor.run {
                            self.showHUD(message: "Кинориум: Просмотрено", isSuccess: true)
                        }
                    } catch {
                        LogManager.shared.log(serviceId: "system", text: "Kinorium: Failed to set status to 'watched' for movie \(kinoriumID): \(error.localizedDescription)", isError: true)
                        await MainActor.run {
                            self.showHUD(message: "Кинориум: Ошибка статуса 'Просмотрено'", isSuccess: false)
                        }
                    }
                }
                
                // Trigger the rating & comment dialog!
                self.kinoriumRatingTarget = KinoriumRatingTarget(kinoriumID: kinoriumID, title: title)
            }
            
            if let mediaId = activePlayerMediaId, pendingHistory == nil, progressPct.isFinite, progressPct > 0, !isSeries || episodeID != nil {
                let episode = episodeID
                let percent = min(Double(progress.watched) / duration * 100, 100)
                Task {
                    await TraktClient.shared.scrobbleStop(mediaId: mediaId, episodeID: episode, progress: percent)
                }
            }
            player.destroy()
            kinoriumSession = ""
            self.pendingHistory = nil
            self.activePlayer = nil
            self.activePlayerMediaId = nil
            self.activePlayerKinoriumID = nil
            self.onClosePlayerRequested?()
        }
    }
}
