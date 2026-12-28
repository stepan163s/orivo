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
            
            // Log the actual outbound IP of the bypassed session
            Task {
                do {
                    if let ipURL = URL(string: "https://api.ipify.org?format=json") {
                        let (data, _) = try await session.data(from: ipURL)
                        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                           let ip = json["ip"] as? String {
                            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Bypassed session outbound IP = \(ip)")
                        }
                    }
                } catch {
                    LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Failed to fetch bypassed IP: \(error.localizedDescription)")
                }
            }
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
        SettingsManager.shared.settings.kinoriumToken = cookies
        SettingsManager.shared.settings.kinoriumEmail = email
        SettingsManager.shared.saveSettings()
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
        components.queryItems = allItems
        
        guard let encodedQuery = components.percentEncodedQuery else {
            throw NSError(domain: "KinoriumClient", code: -3, userInfo: [NSLocalizedDescriptionKey: "Не удалось собрать параметры запроса Кинориум"])
        }
        
        let canonicalQuery = canonicalize(encodedQuery: encodedQuery)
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

    public func fetchFutureWatchlist(page: Int = 1, perPage: Int = 50) async throws -> [KinoriumWatchItem] {
        let cookieHeader = try await validSessionCookieHeader()
        let lists = try await fetchLists(cookieHeader: cookieHeader)
        guard cookieHeader == SettingsManager.shared.settings.kinoriumToken else { throw CancellationError() }
        sessionState = .authenticated
        guard let futureList = lists.first(where: { ($0["special"] as? String) == "future" || ($0["title"] as? String) == "Буду смотреть" }),
              let listID = firstString(in: futureList, keys: ["ulist_id"]) else {
            return []
        }
        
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
        return extractWatchItems(from: listObjectData)
    }
    
    private func canonicalize(encodedQuery: String) -> String {
        encodedQuery
            .replacingOccurrences(of: "+", with: "%20")
            .replacingOccurrences(of: "%2F", with: "/")
            .replacingOccurrences(of: "%3F", with: "?")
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

    private func requireSuccess(_ json: [String: Any]) throws -> [String: Any] {
        if let keyOK = json["key"] as? Bool, !keyOK {
            throw NSError(domain: "KinoriumClient", code: -8, userInfo: [NSLocalizedDescriptionKey: "Кинориум отклонил подпись запроса"])
        }
        if let resultCode = json["resultCode"] as? Int, resultCode != 0 {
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
    
    private func extractWatchItems(from data: [String: Any]) -> [KinoriumWatchItem] {
        let candidateKeys = ["movie", "movies", "items", "objects", "obj", "list", "results", "ulist_obj", "ulistObj"]
        for key in candidateKeys {
            if let items = data[key] as? [[String: Any]] {
                let parsed = items.compactMap(parseWatchItem)
                if !parsed.isEmpty {
                    return parsed
                }
            }
        }
        
        for value in data.values {
            if let items = value as? [[String: Any]] {
                let parsed = items.compactMap(parseWatchItem)
                if !parsed.isEmpty {
                    return parsed
                }
            }
        }
        
        return []
    }
    
    private func parseWatchItem(_ rawItem: [String: Any]) -> KinoriumWatchItem? {
        LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Parsing raw watch item: \(rawItem)")
        
        let item = (rawItem["movie"] as? [String: Any]) ?? (rawItem["obj"] as? [String: Any]) ?? rawItem
        let title = firstString(in: item, keys: ["title", "name", "name_ru", "name_original", "original_title", "movie_title"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let title, !title.isEmpty, title != "Буду смотреть", title != "Избранное" else {
            return nil
        }
        
        let id = firstString(in: item, keys: ["movie_id", "id", "obj_id", "kinorium_id"])
            ?? firstString(in: rawItem, keys: ["movie_id", "id", "obj_id", "kinorium_id"])
            ?? title
            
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
            id: "\(id)-\(title)",
            title: title,
            originalTitle: firstString(in: item, keys: ["name_original", "original_title", "title_en"]),
            year: firstString(in: item, keys: ["year", "production_year", "date"]),
            posterURL: posterURL,
            kinoriumID: firstString(in: item, keys: ["movie_id", "kinorium_id", "id"]),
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
        case watched = "watched"
        case watching = "watching"
        case future = "future"
    }
    
    public func setMovieStatus(
        movieID: String,
        status: KinoriumStatus,
        rating: Int? = nil,
        comment: String? = nil
    ) async throws {
        let cookieHeader = try await validSessionCookieHeader()
        
        var queryItems = [
            URLQueryItem(name: "movie_id", value: movieID),
            URLQueryItem(name: "status", value: status.rawValue),
            URLQueryItem(name: "isNow", value: "1")
        ]
        
        if let rating = rating {
            queryItems.append(URLQueryItem(name: "rating", value: "\(rating)"))
        }
        
        if let comment = comment, !comment.isEmpty {
            queryItems.append(URLQueryItem(name: "comment", value: comment))
        }
        
        let url = try signedURL(method: "setMovieStatus", queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        
        var components = URLComponents()
        components.queryItems = queryItems
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        
        let (data, response) = try await session.data(for: request)
        let json = try await sessionResponse(data, response, cookieHeader: cookieHeader)
        _ = try requireSuccess(json)
    }

    public func searchMovieID(title: String, year: String?) async -> String? {
        do {
            let json = try await getJSON(
                method: "getSearchMovie",
                queryItems: [
                    URLQueryItem(name: "str", value: title),
                    URLQueryItem(name: "page", value: "1"),
                    URLQueryItem(name: "perpage", value: "20")
                ],
                cookieHeader: try await validSessionCookieHeader()
            )
            
            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: searchMovieID raw response keys: \(json.keys)")
            if let resultCode = json["resultCode"] as? Int, resultCode != 0 {
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: getSearchMovie returned API error \(resultCode): \(json["resultMessage"] ?? "")", isError: true)
                return nil
            }
            
            if let rawData = json["data"] {
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: raw data contents: \(rawData)")
            }
            
            guard let data = json["data"] as? [String: Any] else {
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Failed to extract data dictionary from response", isError: true)
                return nil
            }
            
            let candidateKeys = ["items", "list", "movies", "results", "objects"]
            var items: [Any] = []
            for key in candidateKeys {
                if let found = data[key] as? [Any] {
                    items = found
                    LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Extracted items using key '\(key)'")
                    break
                }
            }
            
            if items.isEmpty {
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Failed to find any items array using candidate keys", isError: true)
                return nil
            }
            
            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: Found \(items.count) search items for query '\(title)'")
            let cleanTitle = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            
            for rawItem in items {
                guard let item = rawItem as? [String: Any] else { continue }
                let mixtype = item["mixtype"] as? String ?? ""
                let itemId = firstString(in: item, keys: ["id", "movie_id"]) ?? "nil"
                let itemTitle = firstString(in: item, keys: ["name", "title"])?.lowercased() ?? ""
                let itemOrigTitle = firstString(in: item, keys: ["name_orig", "original_title"])?.lowercased() ?? ""
                let itemYear = firstString(in: item, keys: ["year", "year_serial_b"]) ?? ""
                
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: checking item '\(itemTitle)' / '\(itemOrigTitle)' (\(itemYear)), mixtype: \(mixtype), id: \(itemId)")
                
                guard mixtype == "movie" || mixtype == "season" else { continue }
                
                let matchesTitle = itemTitle == cleanTitle || itemOrigTitle == cleanTitle || cleanTitle.contains(itemTitle) || itemTitle.contains(cleanTitle)
                
                if matchesTitle {
                    if let year = year, !year.isEmpty, !itemYear.isEmpty {
                        if itemYear.contains(year) || year.contains(itemYear) {
                            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: matched item by title and year: \(itemId)")
                            return itemId
                        }
                    } else {
                        LogManager.shared.log(serviceId: "system", text: "KinoriumClient: matched item by title: \(itemId)")
                        return itemId
                    }
                }
            }
            
            // Fallback: return the first movie/season item if no exact match
            let dictItems = items.compactMap { $0 as? [String: Any] }
            if let firstMatch = dictItems.first(where: { ($0["mixtype"] as? String) == "movie" || ($0["mixtype"] as? String) == "season" }) {
                let firstId = firstString(in: firstMatch, keys: ["id", "movie_id"])
                LogManager.shared.log(serviceId: "system", text: "KinoriumClient: fallback to first match item id: \(firstId ?? "nil")")
                return firstId
            }
            
            return nil
        } catch {
            LogManager.shared.log(serviceId: "system", text: "KinoriumClient: searchMovieID failed: \(error.localizedDescription)", isError: true)
            return nil
        }
    }
    
    private func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] as? String {
                return value
            }
            if let value = dict[key] as? CustomStringConvertible {
                return value.description
            }
        }
        return nil
    }
}
