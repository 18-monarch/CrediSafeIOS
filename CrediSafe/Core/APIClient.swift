import Foundation

final class APIClient {
    static let shared = APIClient()
    let baseURL: URL

    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(session: URLSession = .shared, baseURL: URL? = nil) {
        self.session = session
        let configuredBaseURL = Bundle.main.object(forInfoDictionaryKey: "CrediSafeAPIBaseURL") as? String
        self.baseURL = baseURL
            ?? configuredBaseURL.flatMap { URL(string: $0) }
            ?? URL(string: "https://credisafeandroid.onrender.com/v1/")!
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        self.decoder = JSONDecoder()
        // The trip-list endpoint uses snake_case and ServerTrip declares explicit
        // CodingKeys. Other API responses use camelCase. Do not double-convert keys.
    }

    func get<T: Decodable>(_ path: String, token: String, query: [URLQueryItem] = []) async throws -> T {
        try await request(path, method: "GET", token: token, query: query)
    }

    func post<Body: Encodable, Output: Decodable>(
        _ path: String,
        body: Body,
        token: String? = nil,
        as type: Output.Type = Output.self
    ) async throws -> Output {
        let data = try encoder.encode(body)
        return try await request(path, method: "POST", token: token, body: data)
    }

    func postEmpty<Output: Decodable>(_ path: String, token: String) async throws -> Output {
        try await request(path, method: "POST", token: token, body: Data("{}".utf8))
    }

    func encode<T: Encodable>(_ value: T) throws -> Data {
        try encoder.encode(value)
    }

    private func request<T: Decodable>(
        _ path: String,
        method: String,
        token: String?,
        body: Data? = nil,
        query: [URLQueryItem] = []
    ) async throws -> T {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else { throw CrediSafeError.invalidResponse }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw CrediSafeError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CrediSafe-iOS/1.0", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CrediSafeError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data)
            let message = envelope?.error?.message ?? "Request failed (HTTP \(http.statusCode))."
            if http.statusCode == 401 { throw CrediSafeError.notAuthenticated }
            throw CrediSafeError.server(message)
        }

        if T.self == EmptyResponse.self { return EmptyResponse() as! T }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw CrediSafeError.server("The response from \(path) could not be decoded: \(error.localizedDescription)")
        }
    }
}

struct EmptyResponse: Decodable {}
