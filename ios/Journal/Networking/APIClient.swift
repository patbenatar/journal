import Foundation

/// Errors the app distinguishes when talking to the API.
enum APIError: Error, LocalizedError, Equatable {
    case unauthenticated
    case notFound
    case server(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unauthenticated: "Please sign in again."
        case .notFound: "That couldn't be found."
        case .server(let message): message
        case .network: "Your journal can't be reached. Check your connection, then try again."
        }
    }
}

/// One request to the JSON API (`/api/...`).
struct APIRequest: Sendable, Equatable {
    let method: String
    let path: String
    let body: Data?
    /// Sent as `Idempotency-Key`: the server answers a repeat of this
    /// request (a retry that never heard back) without doing it twice.
    var idempotencyKey: String? = nil
}

/// Moves a request to the server and returns the status and body. The real
/// one is HTTP; UI tests swap in fixtures so screens render without a server.
protocol APITransport: Sendable {
    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data)
}

struct HTTPTransport: APITransport {
    let baseURL: URL

    func send(_ request: APIRequest, token: String?) async throws -> (status: Int, body: Data) {
        var urlRequest = URLRequest(url: URL(string: request.path, relativeTo: baseURL)!)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let key = request.idempotencyKey { urlRequest.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        urlRequest.timeoutInterval = 30
        do {
            let (data, response) = try await URLSession.shared.data(for: urlRequest)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
    }
}

/// The app's API client: the same JSON API as the web app, with a bearer
/// token for this device.
final class APIClient: Sendable {
    let transport: APITransport
    let tokenProvider: @Sendable () -> String?

    init(transport: APITransport, tokenProvider: @escaping @Sendable () -> String?) {
        self.transport = transport
        self.tokenProvider = tokenProvider
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = ISO8601.parse(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return d
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        try decode(try await raw("GET", path, body: nil))
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: some Encodable, as type: T.Type = T.self) async throws -> T {
        try decode(try await raw(method, path, body: try Self.encoder.encode(body)))
    }

    /// For calls whose response the app doesn't need.
    func send(_ method: String, _ path: String, body: some Encodable) async throws {
        _ = try await raw(method, path, body: try Self.encoder.encode(body))
    }

    func delete(_ path: String) async throws {
        _ = try await raw("DELETE", path, body: nil)
    }

    /// Sends a request as it is and returns the status and body, whatever
    /// they are (the outbox decides what a status means). Throws only when
    /// the server couldn't be reached.
    func perform(_ request: APIRequest) async throws -> (status: Int, body: Data) {
        try await transport.send(request, token: tokenProvider())
    }

    private func raw(_ method: String, _ path: String, body: Data?) async throws -> Data {
        let (status, data) = try await transport.send(APIRequest(method: method, path: path, body: body), token: tokenProvider())
        switch status {
        case 200..<300: return data
        case 401: throw APIError.unauthenticated
        case 404: throw APIError.notFound
        default:
            struct Problem: Decodable { let message: String?; let messages: [String]? }
            let problem = try? Self.decoder.decode(Problem.self, from: data)
            throw APIError.server(problem?.message ?? problem?.messages?.first ?? "Something went wrong. Try again in a moment.")
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.server("Your journal sent something unexpected. Try again in a moment.")
        }
    }
}

/// An empty JSON body (`{}`).
struct EmptyBody: Encodable, Sendable {}

enum ISO8601 {
    nonisolated(unsafe) private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

    static func parse(_ raw: String) -> Date? { withFraction.date(from: raw) ?? plain.date(from: raw) }
}
