import Foundation

struct WatchlistPages {
    private(set) var items: [KinoriumWatchItem] = []
    private var ids = Set<String>()

    mutating func append(_ batch: [KinoriumWatchItem], pageSize: Int, count: Int?, more: Bool?) throws -> Bool {
        let fresh = batch.filter { ids.insert($0.id).inserted }
        items += fresh
        if more == false || batch.isEmpty { return true }
        if more == nil {
            if let count, count > 0, items.count >= count { return true }
            if (count ?? 0) <= 0 && batch.count < pageSize { return true }
        }
        guard !fresh.isEmpty else { throw URLError(.cannotParseResponse) }
        return false
    }
}
