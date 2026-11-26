//
//  The single low-level caller for the /api/v1 bearer surface. Every request
//  funnels through `perform` so auth headers, token rotation
//  (set-auth-token), JSON coding and error mapping live in exactly one place.
//  Typed endpoints are extensions grouped by domain (see API/).
//
//  The URLSession is cookie-less on purpose: better-auth's origin check only
//  fires when a cookie arrives without a matching Origin header, and
//  self-hosted instances run with an empty trustedOrigins — replayed cookies
//  would turn every POST into a 403.
//

import Foundation

public actor APIClient {
    public let baseURL: URL
    private var token: String?
    private let session: URLSession

    /// The server rotated the session token (set-auth-token) — persist it.
    private var onTokenRefresh: (@Sendable (String) -> Void)?
    /// An authenticated request came back 401 — the token is dead.
    private var onUnauthorized: (@Sendable () -> Void)?

    public init(baseURL: URL, token: String?) {
        self.baseURL = baseURL
        self.token = token
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    public var currentToken: String? { token }

    public func setCallbacks(
        onTokenRefresh: (@Sendable (String) -> Void)?,
        onUnauthorized: (@Sendable () -> Void)?
    ) {
        self.onTokenRefresh = onTokenRefresh
        self.onUnauthorized = onUnauthorized
    }

    // MARK: - JSON requests

    private struct NoBody: Encodable {}

    public func get<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        authenticated: Bool = true
    ) async throws -> T {
        try await send("GET", path, query: query, body: NoBody?.none, authenticated: authenticated)
    }

    @discardableResult
    public func post<T: Decodable>(
        _ path: String,
        body: some Encodable,
        authenticated: Bool = true
    ) async throws -> T {
        try await send("POST", path, body: body, authenticated: authenticated)
    }

    @discardableResult
    public func patch<T: Decodable>(_ path: String, body: some Encodable) async throws -> T {
        try await send("PATCH", path, body: body)
    }

    @discardableResult
    public func put<T: Decodable>(_ path: String, body: some Encodable) async throws -> T {
        try await send("PUT", path, body: body)
    }

    @discardableResult
    public func delete<T: Decodable>(_ path: String) async throws -> T {
        try await send("DELETE", path, body: NoBody?.none)
    }

    /// Undecoded variant for irregular responses (get-session's literal
    /// `null`, attachment bytes, 204s) — still gets the shared header,
    /// rotation and error handling.
    public func raw(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        authenticated: Bool = true,
        allowUnauthorized: Bool = false,
        timeout: TimeInterval? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(method, path, query: query, body: nil, authenticated: authenticated)
        if let timeout { request.timeoutInterval = timeout }
        return try await perform(request, authenticated: authenticated, allowUnauthorized: allowUnauthorized)
    }

    /// multipart/form-data POST (file uploads).
    public func multipart(_ path: String, form: MultipartForm) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest("POST", path, query: [], body: form.body, authenticated: true)
        request.setValue("multipart/form-data; boundary=\(form.boundary)", forHTTPHeaderField: "Content-Type")
        return try await perform(request, authenticated: true, allowUnauthorized: false)
    }

    // MARK: - Private

    private func send<T: Decodable, B: Encodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: B?,
        authenticated: Bool = true
    ) async throws -> T {
        let data = try body.map { try JSONEncoder().encode($0) }
        let request = try makeRequest(method, path, query: query, body: data, authenticated: authenticated)
        let (response, _) = try await perform(request, authenticated: authenticated, allowUnauthorized: false)
        return try JSONDecoder().decode(T.self, from: response)
    }

    private func makeRequest(
        _ method: String,
        _ path: String,
        query: [URLQueryItem],
        body: Data?,
        authenticated: Bool
    ) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)
        else { throw APIError.invalidURL }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authenticated, let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func perform(
        _ request: URLRequest,
        authenticated: Bool,
        allowUnauthorized: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidURL }

        // Adopt rotated tokens no matter which endpoint sent them.
        if let fresh = http.value(forHTTPHeaderField: "set-auth-token"), !fresh.isEmpty {
            token = fresh
            onTokenRefresh?(fresh)
        }

        if http.statusCode == 401 {
            if authenticated, !allowUnauthorized { onUnauthorized?() }
            throw APIError.unauthorized
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw APIError.server(status: http.statusCode, message: Self.errorMessage(from: data))
        }
        return (data, http)
    }

    /// SvelteKit `error()` and the API guard both answer `{ message }`.
    private static func errorMessage(from data: Data) -> String {
        struct ErrorBody: Decodable { let message: String? }
        if let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.message {
            return message
        }
        return String(data: data, encoding: .utf8) ?? "Request failed."
    }
}
