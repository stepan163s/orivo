import Foundation

enum TorrentBuffer {
    @MainActor static func wait(hash: String, onStatus: (TorrServerStatusResponse) -> Void) async throws {
        let deadline = ContinuousClock.now + .seconds(90)
        var failures = 0
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            do {
                let status = try await TorrServerClient.shared.getTorrentStatus(hash: hash)
                try Task.checkCancellation()
                failures = 0
                onStatus(status)
                if status.status == 3 || status.bufferingProgress >= 1 { return }
            } catch {
                try Task.checkCancellation()
                failures += 1
                if failures >= 3 { throw error }
            }
            try await Task.sleep(for: .milliseconds(750))
        }
        throw URLError(.timedOut)
    }
}
