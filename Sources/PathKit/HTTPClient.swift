import Foundation

/// Minimal URLSession-based REST client for PathKit. Uses async/await; no
/// third-party dependencies. JSON-only.
struct HTTPClient: @unchecked Sendable {
    let apiKey: String
    let baseURL: URL
    let session: URLSession

    init(apiKey: String, baseURL: URL, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.session = session
    }

    func post<T: Decodable>(_ path: String, body: [String: Any]) async throws -> T {
        try await request(path, method: "POST", body: body)
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await request(path, method: "GET", body: nil)
    }

    private func request<T: Decodable>(_ path: String, method: String, body: [String: Any]?) async throws -> T {
        var url = baseURL
        url.appendPathComponent(path.hasPrefix("/") ? String(path.dropFirst()) : path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("pathkit-ios/0.1.0", forHTTPHeaderField: "User-Agent")
        if let body = body, method != "GET" {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 {
            // Try to parse a structured PathKit error: { error: { code, message } }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = json["error"] as? [String: Any] {
                throw PathKitError.http(
                    status: status,
                    code: err["code"].map(String.init(describing:)),
                    message: err["message"] as? String
                )
            }
            throw PathKitError.http(status: status, code: nil, message: String(data: data, encoding: .utf8))
        }
        if T.self == EmptyResponse.self {
            // swiftlint:disable:next force_cast
            return EmptyResponse() as! T
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw PathKitError.decoding("\(error)")
        }
    }
}

// JSON response shapes used by the SDK
struct EmptyResponse: Decodable {}

struct MatchResponse: Decodable {
    let found: Bool
    let source: String?
    let code: String?
    let data: [String: AnyDecodable]?
    let destWeb: String?
    let destIos: String?
    let destAndroid: String?
    enum CodingKeys: String, CodingKey {
        case found, source, code, data
        case destWeb = "dest_web", destIos = "dest_ios", destAndroid = "dest_android"
    }
}

struct ShareResponse: Decodable {
    let url: String
    let short_url: String
    let code: String
    let share: SharePayload
}
