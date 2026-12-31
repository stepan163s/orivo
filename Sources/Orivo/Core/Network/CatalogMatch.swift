import Foundation

enum CatalogMatch {
    enum Failure: LocalizedError {
        case ambiguous
        var errorDescription: String? { "Не удалось однозначно сопоставить фильм с TMDB" }
    }

    static func match(_ item: KinoriumWatchItem, in results: [TMDBMedia]) throws -> TMDBMedia {
        func normalized(_ s: String) -> String {
            s.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let names = Set([item.title, item.originalTitle ?? ""].map(normalized).filter { !$0.isEmpty })
        guard let year = item.year?.prefix(4), year.count == 4 else { throw Failure.ambiguous }
        let candidates = Set(results.filter { media in
            media.computedReleaseYear == year &&
            (names.contains(normalized(media.computedTitle)) || names.contains(normalized(media.computedOriginalTitle)))
        })
        guard candidates.count == 1, var media = candidates.first else { throw Failure.ambiguous }
        media.kinoriumID = item.kinoriumID
        return media
    }

    static func resolve(_ item: KinoriumWatchItem) async throws -> TMDBMedia {
        var results = [TMDBMedia]()
        for query in Set([item.title, item.originalTitle ?? ""]) where !query.isEmpty {
            try Task.checkCancellation()
            results += try await TMDBClient.shared.searchMulti(query: query)
        }
        return try match(item, in: results)
    }
}
