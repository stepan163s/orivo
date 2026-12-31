import Foundation
import Testing
@testable import Orivo

@Test func replaceOnlyExecutable() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let service = root.appendingPathComponent("torrserver")
    let backup = root.appendingPathComponent("backup")
    let stage = root.appendingPathComponent("stage")
    for folder in [stage, service] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
    let files = ["config.db", "settings.json", "viewed.json"]
    for file in files + ["TorrServer"] { try Data(file.utf8).write(to: service.appendingPathComponent(file)) }
    func install() throws { try ComponentInstall.commit(stage: stage, target: service, backup: backup, name: "TorrServer") }
    #expect(throws: (any Error).self) { try install() }
    let bin = stage.appendingPathComponent("TorrServer")
    try Data().write(to: bin)
    #expect(throws: (any Error).self) { try install() }
    try Data("new".utf8).write(to: bin)
    try install()
    for file in files { #expect(try Data(contentsOf: service.appendingPathComponent(file)) == Data(file.utf8)) }
    #expect(try Data(contentsOf: backup) == Data("TorrServer".utf8))
    #expect(try Data(contentsOf: service.appendingPathComponent("TorrServer")) == Data("new".utf8))
}

@Test func episodeSelection() {
    #expect(!EpisodeMatcher.matches("Show.S01E03.mkv", season: 2, episode: 3))
    #expect(EpisodeMatcher.matches("Show.S02E03.mkv", season: 2, episode: 3))
    #expect(EpisodeMatcher.matches("2x03.avi", season: 2, episode: 3))
    #expect(!EpisodeMatcher.matches("EP03.mkv", season: 2, episode: 3))
}

@Test func seekingDoesNotCount() {
    var p = WatchProgress()
    p.record(0, at: 0)
    p.record(99, at: 1)
    #expect(!p.completed(100))
    for i in 0...90 { p.record(Double(i), at: Double(i+2)) }
    #expect(p.completed(100))
    for i in 0...20 { p.record(Double(i), at: Double(i+100)) }
    #expect(p.watched == 90)
}

@Test @MainActor func kinorium() throws {
    let client = KinoriumClient.shared
    #expect(!KinoriumClient.hasSessionCookies("auth=x"))
    #expect(KinoriumClient.hasSessionCookies("auth=x; PHPSESSID=y"))
    #expect(throws: (any Error).self) { _ = try client.requireSuccess(["resultCode":401]) }
    #expect(throws: (any Error).self) { _ = try client.requireSuccess([:]) }
    let rows = try client.extractWatchItems(from: ["ulist_id":"7", "filters":[["title":"2026"]], "list":[["movie_id":1,"title":"Test","year":2024]]], listID:"7")
    #expect(rows.count == 1)
    let item = try #require(rows.first)
    let movie = try JSONDecoder().decode(TMDBMedia.self, from: Data(#"{"id":2,"title":"Test","release_date":"2024"}"#.utf8))
    let tv = try JSONDecoder().decode(TMDBMedia.self, from: Data(#"{"id":2,"name":"Test","first_air_date":"2024"}"#.utf8))
    #expect(Set([movie,tv]).count == 2)
    #expect(throws: (any Error).self) { _ = try CatalogMatch.match(item, in:[movie,tv]) }
    #expect(try CatalogMatch.match(item, in:[movie]).kinoriumID == "1")
}

@Test func serviceCheck() throws {
    let url = try #require(URL(string:"http://localhost/echo"))
    let data = Data("MatriX.130".utf8)
    #expect(ServiceProbe.accepts(url:url,status:200,data:data))
    #expect(!ServiceProbe.accepts(url:url,status:404,data:data))
    #expect(!ServiceProbe.accepts(url:url,status:200,data:Data("other".utf8)))
}

@Test func logging() {
    #expect(!LogManager.redacted("https://example.test/?apikey=value").contains("value"))
    #expect(!LogManager.redacted("callback://auth?secret=value").contains("value"))
}

@Test func paging() throws {
    func item(_ n: Int) -> KinoriumWatchItem {
        .init(id:String(n), title:"Film", originalTitle:nil, year:nil, posterURL:nil, kinoriumID:String(n), objectType:nil)
    }
    var pages = WatchlistPages()
    let first = try pages.append((1...50).map(item), pageSize:50, count:51, more:true)
    #expect(!first)
    let last = try pages.append([item(50),item(51)],pageSize:50,count:51,more:false)
    #expect(last)
    #expect(pages.items.count == 51)
    #expect(throws: (any Error).self) { _ = try pages.append([item(51)],pageSize:50,count:100,more:true) }
}

@Test func jackettRollback() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let old = root.appendingPathComponent("old")
    let stage = root.appendingPathComponent("stage")
    let backup = root.appendingPathComponent("backup")
    for folder in [old,stage] {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(folder.lastPathComponent.utf8).write(to: folder.appendingPathComponent("jackett"))
    }
    let config = old.appendingPathComponent("ServerConfig.json")
    try Data("custom".utf8).write(to:config)
    try ComponentInstall.commit(stage:stage,target:old,backup:backup,name:"jackett")
    #expect(try Data(contentsOf:config) == Data("custom".utf8))
    try ComponentInstall.restore(target:old,backup:backup,name:"jackett")
    #expect(try Data(contentsOf:old.appendingPathComponent("jackett")) == Data("old".utf8))
    #expect(try Data(contentsOf:config) == Data("custom".utf8))
}

@Test @MainActor func playerShutdown() {
    for _ in 0..<4 {
        var player: MpvPlayer? = MpvPlayer()
        weak var ref = player
        #expect(player?.getHandle() != nil)
        player?.destroy()
        player?.destroy()
        #expect(player?.getHandle() == nil)
        player = nil
        #expect(ref == nil)
    }
}

@Test func processOwnership() async throws {
    let other = Process()
    other.executableURL = URL(fileURLWithPath:"/bin/sleep")
    other.arguments = ["15"]
    try other.run()
    defer { if other.isRunning { other.terminate() } }
    let id = UUID().uuidString
    let service = Service(id:id, name:"Fixture", binaryName:"sleep", arguments:["10"],healthEndpoint:"")
    let supervisor = ProcessSupervisor.shared
    for _ in 0..<3 {
        try supervisor.launch(service: service, binaryPath: "/bin/sleep")
        #expect(supervisor.isAlive(serviceId:id))
        let stopped = await supervisor.terminateOwned(id)
        #expect(stopped)
        #expect(!supervisor.isAlive(serviceId:id))
        #expect(other.isRunning)
    }
}

@Test func settingsJSONExcludesCredentials() throws {
    var settings = AppSettings.defaultSettings
    let value = UUID().uuidString
    settings.cubToken = value
    settings.kinoriumToken = value
    settings.tmdbApiKey = value
    settings.externalJackettApiKey = value
    settings.traktClientSecret = value
    settings.traktToken = value
    #expect(try !String(decoding: JSONEncoder().encode(settings), as: UTF8.self).contains(value))
}
