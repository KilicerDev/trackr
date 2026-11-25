//
//  Namespace for the server's wire shapes. Convention: one file per domain
//  (Session.swift, later Tasks.swift, Tickets.swift, …) holding both the
//  `API.*` response types and the matching `APIClient` endpoint functions,
//  so a domain is read and changed in one place.
//
//  `API.*` types mirror the JSON 1:1. If the UI needs a different shape,
//  map it in the app — don't bend the DTOs.
//

public enum API {
    public struct OK: Codable, Sendable {
        public let ok: Bool?
    }
}
