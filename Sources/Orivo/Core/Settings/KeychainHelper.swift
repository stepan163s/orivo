import Foundation
import Security

// One item makes a settings snapshot atomic across all credentials.
@MainActor
enum KeychainHelper {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.orivo.manager",
        kSecAttrAccount as String: "credentials.v1"
    ]

    static func read() throws -> [String: String]? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    static func write(_ values: [String: String]) throws {
        let data = try JSONEncoder().encode(values)
        var attributes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            attributes.merge(query) { _, rhs in rhs }
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess, try read() == values else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    static func legacy(_ url: URL) throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let old = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: url))
        let salt = Array("SecretSaltKey99".utf8)
        return try old.mapValues { encoded in
            guard let data = Data(base64Encoded: encoded),
                  let value = String(bytes: data.enumerated().map({ $1 ^ salt[$0 % salt.count] }), encoding: .utf8)
            else { throw CocoaError(.fileReadCorruptFile) }
            return value
        }
    }
}
