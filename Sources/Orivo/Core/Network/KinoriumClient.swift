import CryptoKit
import Combine
import Foundation

public struct KinoriumWatchItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let originalTitle: String?
    public let year: String?
    public let posterURL: URL?
    public let kinoriumID: String?
    public let objectType: String?
}

@MainActor
public final class KinoriumClient: ObservableObject {
    public static let shared = KinoriumClient()
    
    enum SessionState {
        case checking, authenticated, needsLogin, unavailable
    }

    enum SessionError: LocalizedError {
        case needsLogin

        var errorDescription: String? {
            "Войдите заново в Кинориум в разделе «Настройки → Синхронизация»."
        }
    }

    @Published private(set) var sessionState: SessionState = .checking
    private var checkID = UUID()

    private init() {}

    private let baseURL = URL(string: "https://api.kinorium.com/1.0.3/")!
    private let apiSalt = "Sole8dya$ovbDi9I$adta"
    private let userAgent = "Kinorium/1.56.0 (Android 16)"
    
    private var _cachedSession: URLSession?
    private var _cachedBypass: Bool?
    
    private var session: URLSession {
        let bypass = SettingsManager.shared.settings.kinoriumBypassVPN
        if let cached = _cachedSession, _cachedBypass == bypass {
            return cached
        }
        
        let session: URLSession
        if bypass {
            let configuration = URLSessionConfiguration.default
            configuration.connectionProxyDictionary = [:] // Clear proxy settings to bypass VPN
            session = URLSession(configuration: configuration)
            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: initialized proxy-bypass URLSession")
            
        } else {
            session = URLSession.shared
        }
        
        _cachedSession = session
        _cachedBypass = bypass
        return session
    }
    
    /// Authenticates with Kinorium using the same request signing scheme as the Android client.
    public func authenticate(email: String, password: String) async throws {
        guard !email.isEmpty, !password.isEmpty else {
            throw NSError(domain: "KinoriumClient", code: -1, userInfo: [NSLocalizedDescriptionKey: "Email и пароль не могут быть пустыми"])
        }
        
        let url = try signedURL(method: "userAuth")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "email", value: email),
            URLQueryItem(name: "password", value: password)
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        
        try await completeLogin(request, email: email)
    }

    public func authenticateWithApple(accessTokenID: String, email: String, secret: String) async throws {
        guard !accessTokenID.isEmpty, !secret.isEmpty else {
            throw NSError(domain: "KinoriumClient", code: -5, userInfo: [NSLocalizedDescriptionKey: "Apple ID не вернул токен авторизации"])
        }
        
        let url = try signedURL(method: "userConnectExternal")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "type", value: "apple"),
            URLQueryItem(name: "access_token", value: accessTokenID),
            URLQueryItem(name: "access_token[id]", value: accessTokenID),
            URLQueryItem(name: "access_token[email]", value: email),
            URLQueryItem(name: "secret", value: secret)
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        
        try await completeLogin(request, email: email)
    }

    public func authenticateWithGoogle(accessToken: String, email: String, secret: String) async throws {
        guard !accessToken.isEmpty, !secret.isEmpty else {
            throw NSError(domain: "KinoriumClient", code: -5, userInfo: [NSLocalizedDescriptionKey: "Google Sign-In не вернул токен авторизации"])
        }
        
        let url = try signedURL(method: "userConnectExternal")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "type", value: "google"),
            URLQueryItem(name: "access_token", value: accessToken),
            URLQueryItem(name: "email", value: email),
            URLQueryItem(name: "secret", value: secret)
        ]
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        
        try await completeLogin(request, email: email)
    }

    private func completeLogin(_ request: URLRequest, email: String) async throws {
        var request = request
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        if let code = json["resultCode"] as? Int, [401, 403].contains(code),
           !SettingsManager.shared.settings.kinoriumToken.isEmpty {
            throw SessionError.needsLogin
        }
        let profile = try requireSuccess(json)
        let cookies = sessionCookieHeader(from: http)
        try await loginWithCookies(cookies, email: firstString(in: profile, keys: ["email"]) ?? email)
    }

    func loginWithCookies(_ cookies: String, email: String) async throws {
        guard Self.hasSessionCookies(cookies) else { throw SessionError.needsLogin }
        let previous = SettingsManager.shared.settings.kinoriumToken
        _ = try await fetchLists(cookieHeader: cookies)
        try Task.checkCancellation()
        guard SettingsManager.shared.settings.kinoriumToken == previous else { throw CancellationError() }
        checkID = UUID()
        let oldEmail = SettingsManager.shared.settings.kinoriumEmail
        SettingsManager.shared.settings.kinoriumToken = cookies
        SettingsManager.shared.settings.kinoriumEmail = email
        SettingsManager.shared.saveSettings()
        if SettingsManager.shared.storageError != nil {
            SettingsManager.shared.settings.kinoriumToken = previous
            SettingsManager.shared.settings.kinoriumEmail = oldEmail
            throw CocoaError(.fileWriteNoPermission)
        }
        sessionState = .authenticated
    }

    func logout() {
        checkID = UUID()
        SettingsManager.shared.settings.kinoriumToken = ""
        SettingsManager.shared.settings.kinoriumEmail = ""
        SettingsManager.shared.saveSettings()
        sessionState = .needsLogin
    }

    static func hasSessionCookies(_ value: String) -> Bool {
        let parts = value.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        return ["auth=", "PHPSESSID="].allSatisfy { prefix in
            parts.contains { $0.hasPrefix(prefix) && $0.count > prefix.count }
        }
    }

    func checkSession() async {
        let id = UUID()
        checkID = id
        sessionState = .checking
        do {
            let cookies = try await validSessionCookieHeader()
            guard id == checkID else { return }
            _ = try await fetchLists(cookieHeader: cookies)
            guard id == checkID, !Task.isCancelled else { return }
            sessionState = .authenticated
        } catch {
            guard id == checkID, !Task.isCancelled else { return }
            sessionState = error is SessionError ? .needsLogin : .unavailable
        }
    }

    public func signedURL(method: String, queryItems: [URLQueryItem] = []) throws -> URL {
        var allItems = [URLQueryItem(name: "method", value: method)]
        allItems.append(contentsOf: queryItems)
        
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        let canonicalQuery = try allItems.map { item in
            let name = try Self.queryComponent(item.name)
            let value = try Self.queryComponent(item.value ?? "")
            return "\(name)=\(value)"
        }.joined(separator: "&")
        let key = sign(canonicalQuery: canonicalQuery)
        components.percentEncodedQuery = "\(canonicalQuery)&key=\(key)"
        
        guard let url = components.url else {
            throw NSError(domain: "KinoriumClient", code: -4, userInfo: [NSLocalizedDescriptionKey: "Не удалось собрать URL запроса Кинориум"])
        }
        return url
    }
    
    private func fetchLists(cookieHeader: String) async throws -> [[String: Any]] {
        let listsJSON = try await getJSON(
            method: "getUList",
            queryItems: [
                URLQueryItem(name: "user_id", value: "0"),
                URLQueryItem(name: "obj_ids", value: ""),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "perpage", value: "1000")
            ],
            cookieHeader: cookieHeader
        )
        
        let listsData = try requireSuccess(listsJSON)
        guard let lists = listsData["ulist"] as? [[String: Any]] else {
            throw URLError(.cannotParseResponse)
        }
        return lists
    }

    public func fetchFutureWatchlist(perPage: Int = 50) async throws -> [KinoriumWatchItem] {
        let cookieHeader = try await validSessionCookieHeader()
        let lists = try await fetchLists(cookieHeader: cookieHeader)
        guard cookieHeader == SettingsManager.shared.settings.kinoriumToken else { throw CancellationError() }
        sessionState = .authenticated
        guard let futureList = lists.first(where: { ($0["special"] as? String) == "future" || ($0["title"] as? String) == "Буду смотреть" }),
              let listID = firstString(in: futureList, keys: ["ulist_id"]) else {
            throw URLError(.cannotParseResponse)
        }
        
        var pages = WatchlistPages()
        for page in 1...1000 {
            try Task.checkCancellation()
            let listObjectJSON = try await getJSON(
                method: "getUListObj",
                queryItems: [
                    URLQueryItem(name: "ulist_id", value: listID),
                    URLQueryItem(name: "page", value: "\(page)"),
                    URLQueryItem(name: "perpage", value: "\(perPage)")
                ],
                cookieHeader: cookieHeader
            )

            guard cookieHeader == SettingsManager.shared.settings.kinoriumToken else { throw CancellationError() }
            let listObjectData = try requireSuccess(listObjectJSON)
            let batch = try extractWatchItems(from: listObjectData, listID: listID)
            let count = firstString(in: listObjectData, keys: ["cnt_obj"]).flatMap(Int.init)
            let more = (listObjectData["hasMore"] ?? listObjectData["has_more"]) as? Bool
            if try pages.append(batch, pageSize: perPage, count: count, more: more) { return pages.items }
        }
        throw URLError(.dataLengthExceedsMaximum)
    }
    
    // Match kinorium-api's URL encoding. URLComponents leaves punctuation such as
    // ":" unescaped and cannot distinguish a literal "+" from a form-space here.
    private static let queryCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/?"
    )

    private static func queryComponent(_ value: String) throws -> String {
        guard let encoded = value.addingPercentEncoding(withAllowedCharacters: queryCharacters) else {
            throw URLError(.badURL)
        }
        return encoded
    }
    
    private func sign(canonicalQuery: String) -> String {
        let input = "?\(canonicalQuery)\(apiSalt)"
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
    
    private func getJSON(method: String, queryItems: [URLQueryItem], cookieHeader: String) async throws -> [String: Any] {
        let url = try signedURL(method: method, queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        
        let (data, response) = try await session.data(for: request)
        return try await sessionResponse(data, response, cookieHeader: cookieHeader, checkingLists: method == "getUList")
    }

    private func sessionResponse(_ data: Data, _ response: URLResponse, cookieHeader: String, checkingLists: Bool = false) async throws -> [String: Any] {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let code = json?["resultCode"] as? Int
        let message = (json?["resultMessage"] as? String ?? "").lowercased()
        let challenge = message.contains("captcha") || message.contains("капч")
        let denied = !challenge && json?["key"] as? Bool != false && (code == 401 || code == 403)
        if denied && code == 403 && !checkingLists {
            // Access to an individual list or operation can be denied even for a valid user.
            if SettingsManager.shared.settings.kinoriumToken == cookieHeader {
                await checkSession()
                if sessionState == .needsLogin { throw SessionError.needsLogin }
            }
        } else if status == 401 || denied {
            if SettingsManager.shared.settings.kinoriumToken == cookieHeader {
                checkID = UUID()
                sessionState = .needsLogin
            }
            throw SessionError.needsLogin
        }
        guard status == 200, let json else { throw URLError(.badServerResponse) }
        return json
    }

    func requireSuccess(_ json: [String: Any]) throws -> [String: Any] {
        if let keyOK = json["key"] as? Bool, !keyOK {
            throw NSError(domain: "KinoriumClient", code: -8, userInfo: [NSLocalizedDescriptionKey: "Кинориум отклонил подпись запроса"])
        }
        guard let resultCode = json["resultCode"] as? Int else { throw URLError(.cannotParseResponse) }
        if resultCode != 0 {
            let msg = json["resultMessage"] as? String ?? "Ошибка API Кинориум"
            throw NSError(domain: "KinoriumClient", code: resultCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return (json["data"] as? [String: Any]) ?? [:]
    }
    
    private func validSessionCookieHeader() async throws -> String {
        let storedToken = SettingsManager.shared.settings.kinoriumToken
        if Self.hasSessionCookies(storedToken) {
            return storedToken
        }
        
        let parsed = parseTokenPayload(storedToken)
        if let token = parsed["token"], let secret = parsed["secret"] {
            let email = SettingsManager.shared.settings.kinoriumEmail
            try await authenticateWithApple(accessTokenID: token, email: email, secret: secret)
            let exchangedToken = SettingsManager.shared.settings.kinoriumToken
            if Self.hasSessionCookies(exchangedToken) {
                return exchangedToken
            }
        }
        
        sessionState = .needsLogin
        throw SessionError.needsLogin
    }

    private func parseTokenPayload(_ payload: String) -> [String: String] {
        payload.split(separator: ";").reduce(into: [String: String]()) { result, part in
            let pieces = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if pieces.count == 2 {
                result[pieces[0]] = pieces[1]
            }
        }
    }
    
    func extractWatchItems(from data: [String: Any], listID: String) throws -> [KinoriumWatchItem] {
        // Empty lists omit "list". Other arrays contain filters and list metadata.
        guard firstString(in: data, keys: ["ulist_id"]) == listID else {
            throw URLError(.cannotParseResponse)
        }
        guard let value = data["list"], !(value is NSNull) else {
            if let count = firstString(in: data, keys: ["cnt_obj", "cnt"]), (Int(count) ?? 0) > 0 {
                throw URLError(.cannotParseResponse)
            }
            return []
        }
        guard let rows = value as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        var seen = Set<String>()
        let items = rows.compactMap(parseWatchItem).filter { seen.insert($0.id).inserted }
        guard rows.isEmpty || !items.isEmpty else { throw URLError(.cannotParseResponse) }
        return items
    }

    private func parseWatchItem(_ rawItem: [String: Any]) -> KinoriumWatchItem? {
        let item = (rawItem["movie"] as? [String: Any]) ?? (rawItem["obj"] as? [String: Any]) ?? rawItem
        let title = firstString(in: item, keys: ["title", "name", "name_ru", "name_original", "original_title", "movie_title"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let keys = ["movie_id", "kinorium_id", "id", "obj_id"]
        guard let title, !title.isEmpty,
              let id = firstString(in: item, keys: keys) ?? firstString(in: rawItem, keys: keys),
              (Int(id) ?? 0) > 0 else { return nil }

        var poster: String? = nil
        if let posterValue = item["poster"] ?? rawItem["poster"] {
            if let posterStr = posterValue as? String {
                poster = posterStr
            } else if let posterDict = posterValue as? [String: Any],
                      let urlStr = firstString(in: posterDict, keys: ["url", "image", "path"]) {
                poster = urlStr
            }
        }
        
        if poster == nil {
            poster = firstString(in: item, keys: ["poster_url", "image", "image_url", "picture"])
                ?? firstString(in: rawItem, keys: ["poster_url", "image", "image_url", "picture"])
        }
        
        var posterURL: URL? = nil
        if let posterStr = poster, !posterStr.isEmpty {
            let replaced = posterStr.replacingOccurrences(of: "XXX", with: "300")
                                    .replacingOccurrences(of: "xxx", with: "300")
            let encodedStr = replaced.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? replaced
            if encodedStr.hasPrefix("http") {
                posterURL = URL(string: encodedStr)
            } else {
                let clean = encodedStr.hasPrefix("/") ? String(encodedStr.dropFirst()) : encodedStr
                posterURL = URL(string: "https://images-s.kinorium.com/\(clean)")
            }
        }
        
        return KinoriumWatchItem(
            id: id,
            title: title,
            originalTitle: firstString(in: item, keys: ["name_orig", "name_original", "original_title", "title_en"]),
            year: firstString(in: item, keys: ["year", "year_serial_b", "production_year", "date"]),
            posterURL: posterURL,
            kinoriumID: id,
            objectType: firstString(in: item, keys: ["obj_type", "type"])
        )
    }
    
    private func sessionCookieHeader(from response: HTTPURLResponse) -> String {
        let responseCookies = HTTPCookie.cookies(withResponseHeaderFields: response.allHeaderFields.reduce(into: [String: String]()) { result, item in
            if let key = item.key as? String, let value = item.value as? String {
                result[key] = value
            }
        }, for: baseURL)
        let sessionCookies = responseCookies.filter { $0.name == "auth" || $0.name == "PHPSESSID" }
        let uniqueCookies = Dictionary(sessionCookies.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
        
        return uniqueCookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
        .joined(separator: "; ")
    }
    
    public enum KinoriumStatus: String, Sendable {
        case watched = "done"
        case future = "future"
    }
    
    enum PublicationResult {
        case confirmed, unconfirmed
    }

    func publishRating(movieID: String, rating: Int, comment: String) async throws -> PublicationResult {
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...10).contains(rating), text.count <= 280 else { throw URLError(.badURL) }
        let cookie = try await validSessionCookieHeader()
        let profile = try requireSuccess(await getJSON(method: "getUserInfo", queryItems: [
            URLQueryItem(name: "user_id", value: "0")
        ], cookieHeader: cookie))
        guard let userID = firstString(in: profile, keys: ["user_id"]), (Int(userID) ?? 0) > 0,
              SettingsManager.shared.settings.kinoriumToken == cookie else { throw SessionError.needsLogin }
        let request = try statusRequest(movieID: movieID, status: .watched, rating: rating, comment: text, cookie: cookie)
        do {
            try await sendStatus(request, cookie: cookie)
        } catch is URLError {
            // A lost response doesn't imply that the server discarded the post.
        }
        for attempt in 0...1 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
            guard SettingsManager.shared.settings.kinoriumToken == cookie else { break }
            if let events = try? await userEvents(movieID: movieID, userID: userID, cookie: cookie),
               let event = events.first, confirmsRating(event, rating: rating, comment: text) {
                return .confirmed
            }
        }
        return .unconfirmed
    }

    private func confirmsRating(_ event: [String: Any], rating: Int, comment: String) -> Bool {
        guard firstString(in: event, keys: ["rating"]) == String(rating) else { return false }
        if comment.isEmpty { return true }
        guard let published = event["comment"] as? String else { return false }
        // Kinorium typesets submitted text with nonbreaking spaces.
        return published.split(whereSeparator: \.isWhitespace) == comment.split(whereSeparator: \.isWhitespace)
    }

    private func userEvents(movieID: String, userID: String, cookie: String) async throws -> [[String: Any]] {
        let data = try requireSuccess(await getJSON(method: "getStatusList", queryItems: [
            URLQueryItem(name: "movie_id", value: movieID),
            URLQueryItem(name: "user_id", value: userID),
            URLQueryItem(name: "type", value: "self"),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "perpage", value: "10")
        ], cookieHeader: cookie))
        return (data["list"] as? [[String: Any]] ?? []).compactMap { row in
            guard let user = row["user"] as? [String: Any], let movie = row["movie"] as? [String: Any],
                  firstString(in: user, keys: ["user_id"]) == userID,
                  firstString(in: movie, keys: ["movie_id"]) == movieID else { return nil }
            return row["event"] as? [String: Any]
        }
    }

    public func setMovieStatus(movieID: String, status: KinoriumStatus) async throws {
        let cookie = try await validSessionCookieHeader()
        let request = try statusRequest(movieID: movieID, status: status, cookie: cookie)
        try await sendStatus(request, cookie: cookie)
    }

    private func statusRequest(movieID: String, status: KinoriumStatus, rating: Int? = nil,
                               comment: String = "", cookie: String) throws -> URLRequest {
        guard (Int(movieID) ?? 0) > 0 else { throw URLError(.badURL) }
        var fields = [
            URLQueryItem(name: "movie_id", value: movieID),
            URLQueryItem(name: "status", value: status.rawValue)
        ]
        if let rating { fields.append(URLQueryItem(name: "rating", value: String(rating))) }
        if !comment.isEmpty { fields.append(URLQueryItem(name: "comment", value: comment)) }
        var request = URLRequest(url: try signedURL(method: "setMovieStatus"))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(cookie, forHTTPHeaderField: "Cookie")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        var form = URLComponents()
        form.queryItems = fields
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return request
    }

    private func sendStatus(_ request: URLRequest, cookie: String) async throws {
        let (data, response) = try await session.data(for: request)
        let json = try await sessionResponse(data, response, cookieHeader: cookie)
        _ = try requireSuccess(json)
    }

    func resolveMovieID(title: String, year: String?, originalTitle: String? = nil) async throws -> String? {
        let cookie = try await validSessionCookieHeader()
        let names = [title, originalTitle].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "Unknown Title" }
        var searched = Set<String>()
        for name in names where searched.insert(name.lowercased()).inserted {
            let data = try requireSuccess(await getJSON(method: "getSearchMovie", queryItems: [
                URLQueryItem(name: "str", value: name),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "perpage", value: "20")
            ], cookieHeader: cookie))
            let rows = data["list"] as? [[String: Any]] ?? []
            let matches = Set(rows.compactMap { row -> String? in
                guard let type = row["mixtype"] as? String, ["movie", "season"].contains(type),
                      let id = firstString(in: row, keys: ["id", "movie_id"]), (Int(id) ?? 0) > 0 else { return nil }
                if let year, !year.isEmpty, firstString(in: row, keys: ["year", "year_serial_b"]) != year { return nil }
                let titles = ["name", "name_orig", "title", "original_title"].compactMap { row[$0] as? String }
                return titles.contains { candidate in
                    names.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
                } ? id : nil
            })
            if !matches.isEmpty { return matches.count == 1 ? matches.first : nil }
        }
        return nil
    }

    public func searchMovieID(title: String, year: String?) async -> String? {
        try? await resolveMovieID(title: title, year: year)
    }

    private func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if dict[key] is NSNull { continue }
            if let value = dict[key] as? String {
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                return value
            }
            if let value = dict[key] as? CustomStringConvertible {
                return value.description
            }
        }
        return nil
    }
}
