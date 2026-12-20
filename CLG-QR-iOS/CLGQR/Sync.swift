import CryptoKit
import Foundation
import Security

enum ScanFailure: Error { case storage, invalidResponse, rejected, duplicate, unavailable }

enum Secrets {
    private static let service = "vn.clgcom.qrkho.inventory"
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name]
    }
    static func read(_ name: String) throws -> Data? {
        var request = query(name)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(request as CFDictionary, &value)
        if result == errSecItemNotFound { return nil }
        guard result == errSecSuccess, let data = value as? Data else { throw ScanFailure.storage }
        return data
    }
    static func write(_ name: String, _ data: Data) throws {
        let request = query(name)
        var item = request
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let result = SecItemUpdate(request as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            guard result == errSecSuccess else { throw ScanFailure.storage }
        } else if status != errSecSuccess { throw ScanFailure.storage }
    }
    static func protect(_ password: String) throws -> Data {
        let key: Data
        if let existing = try read("pwd-key") {
            key = existing
        } else {
            key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            try write("pwd-key", key)
        }
        guard let combined = try AES.GCM.seal(Data(password.utf8), using: SymmetricKey(data: key)).combined else {
            throw ScanFailure.storage
        }
        return combined
    }
    static func reveal(_ encrypted: Data) throws -> String {
        guard let key = try read("pwd-key") else { throw ScanFailure.storage }
        let box = try AES.GCM.SealedBox(combined: encrypted)
        let plain = try AES.GCM.open(box, using: SymmetricKey(data: key))
        guard let text = String(data: plain, encoding: .utf8) else { throw ScanFailure.storage }
        return text
    }
}

enum SheetConfig {
    static func url(_ input: String) -> URL? {
        guard let c = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", c.host?.lowercased() == "script.google.com",
              c.user == nil, c.password == nil, c.port == nil, c.query == nil, c.fragment == nil,
              c.path.range(of: #"^/macros/s/[A-Za-z0-9_-]+/exec$"#, options: .regularExpression) != nil else { return nil }
        return c.url
    }
    static func validToken(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil
    }
    static func generateToken() -> String {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

final class GoogleRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme == "https", url.host == "script.googleusercontent.com",
              request.httpMethod == "GET", url.user == nil, url.password == nil, url.port == nil else {
            completionHandler(nil); return
        }
        var clean = URLRequest(url: url)
        clean.httpMethod = "GET"
        clean.cachePolicy = .reloadIgnoringLocalCacheData
        completionHandler(clean)
    }
}

enum SheetSync {
    struct Row: Encodable {
        let project, mac, serial, scannedAt: String
        let pwd: String?
    }
    private struct Payload: Encodable {
        let token: String
        let row: Row?
    }
    private struct Result: Decodable {
        let ok: Bool
        let duplicate: Bool?
        let code: String?
    }

    static func send(_ row: Row?, to endpoint: URL, token: String) async throws -> Bool {
        var request = URLRequest(url: endpoint, timeoutInterval: 24)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Payload(token: token, row: row))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: GoogleRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= 4096, let result = try? JSONDecoder().decode(Result.self, from: data) else {
            throw ScanFailure.invalidResponse
        }
        guard result.ok else {
            if result.code == "DUPLICATE" { throw ScanFailure.duplicate }
            throw ScanFailure.rejected
        }
        return result.duplicate == true
    }
}
