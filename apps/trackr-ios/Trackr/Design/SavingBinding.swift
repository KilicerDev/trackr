import SwiftUI

extension Binding where Value: Sendable {
    /// Shows `value`; writes run `save` (a store call) and report failures
    /// to `message` — for pickers that edit server data directly.
    static func saving(
        _ value: Value,
        error message: Binding<String?>,
        _ save: @escaping (Value) async throws -> Void
    ) -> Binding<Value> {
        Binding(get: { value }, set: { newValue in
            Task { @MainActor in
                do { try await save(newValue) }
                catch { message.wrappedValue = error.localizedDescription }
            }
        })
    }
}
