import AuthenticationServices
import AppKit

@MainActor
final class KinoriumAppleLogin: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?
    private var anchor: NSWindow?
    @Published private(set) var isActive = false

    struct Credentials: Sendable {
        let token: String
        let email: String
        let secret: String

        init?(_ callback: URL) {
            guard callback.scheme?.lowercased() == "kinorium",
                  let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
            var fields = [String: String]()
            for item in items {
                guard fields[item.name] == nil else { return nil }
                fields[item.name] = item.value ?? ""
            }
            guard fields["error"] == nil, fields["type"] == nil || fields["type"] == "apple",
                  let id = fields["access_token[id]"], !id.isEmpty,
                  let secret = fields["secret"], !secret.isEmpty else { return nil }
            self.token = id
            self.email = fields["access_token[email]"] ?? "Apple OAuth Profile"
            self.secret = secret
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? ASPresentationAnchor()
    }

    func start(completion: @escaping @MainActor (Result<Credentials, LoginError>?) -> Void) {
        guard !isActive else { return }
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow,
              let url = URL(string: "https://api.kinorium.com/api/apple/?action=auth") else {
            completion(.failure(.unavailable))
            return
        }
        anchor = window
        let request = ASWebAuthenticationSession(url: url, callbackURLScheme: "kinorium",
            completionHandler: Self.responseHandler { [weak self] result in
                guard let self, self.isActive else { return }
                self.reset()
                completion(result)
            })
        request.presentationContextProvider = self
        session = request
        isActive = true
        if !request.start() {
            reset()
            completion(.failure(.unavailable))
        }
    }

    // Safari can deliver the reply on its XPC queue, before any MainActor hop.
    nonisolated static func responseHandler(
        _ completion: @escaping @MainActor (Result<Credentials, LoginError>?) -> Void
    ) -> @Sendable (URL?, Error?) -> Void {
        { callback, error in
            Task { @MainActor in
                if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    completion(nil)
                } else if error != nil {
                    completion(.failure(.unavailable))
                } else if let callback, let credentials = Credentials(callback) {
                    completion(.success(credentials))
                } else {
                    completion(.failure(.invalidResponse))
                }
            }
        }
    }

    private func reset() {
        session = nil
        anchor = nil
        isActive = false
    }

    enum LoginError: Error { case unavailable, invalidResponse }
}
