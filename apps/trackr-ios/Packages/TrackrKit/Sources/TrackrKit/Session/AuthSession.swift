//
//  Sign-in state machine (server contract: web/src/lib/server/auth.ts):
//    1. the user types a host → GET /api/v1/instance must answer "trackr"
//    2. the app opens {host}/login?client=native in a web-auth session
//    3. the login 303s to dev.kilicer.trackr://auth?token=<signed token>
//    4. validate via /api/auth/get-session, then persist account + token
//
//  Several workspaces can be signed in; exactly one is active and is exposed
//  as `phase == .signedIn(workspace)`. Tokens slide (7 days) and every
//  rotated set-auth-token header is persisted via APIClient's callback.
//

import Foundation
import Observation

@Observable @MainActor
public final class AuthSession {
    public enum Phase {
        case launching
        case signedOut
        case signedIn(Workspace)
    }

    /// What the web-auth session needs; produced by `prepareSignIn`.
    public struct SignInRequest: Sendable {
        public let base: URL
        public let loginURL: URL
    }

    public static let callbackScheme = "dev.kilicer.trackr"

    public private(set) var phase: Phase = .launching
    /// Every signed-in workspace, most recently used first.
    public private(set) var accounts: [Account] = []

    public var lastHost: String { AccountStore.lastHost?.absoluteString ?? "" }
    public var workspace: Workspace? {
        if case .signedIn(let workspace) = phase { workspace } else { nil }
    }

    public init() {}

    // MARK: - Sign-in

    /// Normalizes the typed host and checks a trackr instance answers there.
    public func prepareSignIn(host raw: String) async throws -> SignInRequest {
        guard let base = ServerAddress.normalize(raw) else { throw APIError.invalidURL }
        guard (try? await APIClient(baseURL: base, token: nil).instance())?.name == "trackr" else {
            throw APIError.notATrackrServer
        }
        var login = base.appending(path: "/login")
        login.append(queryItems: [URLQueryItem(name: "client", value: "native")])
        return SignInRequest(base: base, loginURL: login)
    }

    /// Finishes sign-in with the callback URL the browser returned. The new
    /// workspace becomes active; other signed-in workspaces stay.
    public func completeSignIn(callbackURL: URL, request: SignInRequest) async throws {
        guard
            let token = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "token" })?.value,
            !token.isEmpty
        else { throw APIError.unauthorized }

        let client = APIClient(baseURL: request.base, token: token)
        guard (try? await client.validateSession()) == true else { throw APIError.unauthorized }

        KeychainStore.setToken(await client.currentToken ?? token, for: request.base)
        AccountStore.upsert(Account(host: request.base))
        AccountStore.lastHost = request.base
        await activate(client)
    }

    // MARK: - Launch

    /// Activates the stored session right away and probes it in the
    /// background. Gating the UI on the probe made cold starts hang whenever
    /// the first connection stalled; the 401 hook catches a dead token on
    /// the first real request anyway.
    public func restore() async {
        reloadAccounts()
        let host = AccountStore.activeHost.flatMap { hasToken(for: $0) ? $0 : nil }
            ?? accounts.first { hasToken(for: $0.host) }?.host
        guard let host, let token = KeychainStore.token(for: host) else {
            phase = .signedOut
            return
        }
        await activate(APIClient(baseURL: host, token: token))
        probeInBackground(host: host)
    }

    // MARK: - Switching

    /// Returns false when the workspace has no token and needs a fresh
    /// sign-in.
    @discardableResult
    public func switchTo(_ host: URL) async -> Bool {
        guard host != workspace?.host else { return true }
        guard let token = KeychainStore.token(for: host) else { return false }
        AccountStore.lastHost = host
        await activate(APIClient(baseURL: host, token: token))
        probeInBackground(host: host)
        return true
    }

    public func hasToken(for host: URL) -> Bool {
        KeychainStore.token(for: host) != nil
    }

    // MARK: - Sign-out

    /// Signs out of any workspace (default: the active one). If another
    /// workspace is still signed in it becomes active.
    public func signOut(of host: URL? = nil) async {
        guard let host = host ?? workspace?.host else { return }
        if host == workspace?.host {
            await workspace?.client.signOutRemote()
        } else if let token = KeychainStore.token(for: host) {
            await APIClient(baseURL: host, token: token).signOutRemote()
        }
        KeychainStore.setToken(nil, for: host)
        AccountStore.remove(host)
        await deactivateIfActive(host)
    }

    /// The token died server-side (401). The workspace stays listed so the
    /// user can sign in again; only its token goes.
    public func forgetSession(host: URL) async {
        KeychainStore.setToken(nil, for: host)
        await deactivateIfActive(host)
    }

    // MARK: - Private

    private static let probeTimeout: TimeInterval = 8

    private func probeInBackground(host: URL) {
        guard let client = workspace?.client else { return }
        Task { [weak self] in
            do {
                if try await client.validateSession(timeout: Self.probeTimeout) == false {
                    await self?.forgetSession(host: host)
                }
            } catch APIError.unauthorized {
                await self?.forgetSession(host: host)
            } catch {
                // Offline or slow — keep the session.
            }
        }
    }

    private func activate(_ client: APIClient) async {
        let host = client.baseURL
        await client.setCallbacks(
            onTokenRefresh: { KeychainStore.setToken($0, for: host) },
            onUnauthorized: { [weak self] in
                Task { @MainActor in await self?.forgetSession(host: host) }
            }
        )
        AccountStore.activeHost = host
        AccountStore.update(host) { $0.lastUsed = .now }
        reloadAccounts()
        phase = .signedIn(Workspace(client: client))
    }

    private func deactivateIfActive(_ host: URL) async {
        reloadAccounts()
        guard host == workspace?.host else { return }
        phase = .signedOut
        if let next = accounts.first(where: { hasToken(for: $0.host) }) {
            await switchTo(next.host)
        }
    }

    private func reloadAccounts() {
        accounts = AccountStore.accounts.sorted { $0.lastUsed > $1.lastUsed }
    }
}
