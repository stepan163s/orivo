import Foundation

enum EpisodeMatcher {
    static func matches(_ path: String, season: Int?, episode: Int?) -> Bool {
        guard let season, let episode else { return false }
        let name = (path as NSString).lastPathComponent.lowercased()
        for pattern in [#"(?:^|[^a-z0-9])s(\d{1,3})[._ -]?e(\d{1,4})(?!\d)"#,
                        #"(?:^|[^a-z0-9])(\d{1,3})x(\d{1,4})(?!\d)"#,
                        #"(?:^|[^a-z0-9])s(\d{1,3})[._-](\d{1,4})(?!\d)"#] {
            guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
                  let a = Range(match.range(at: 1), in: name), let b = Range(match.range(at: 2), in: name) else { continue }
            return Int(name[a]) == season && Int(name[b]) == episode
        }
        return false
    }
}
