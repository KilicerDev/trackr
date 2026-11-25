import Foundation
import Testing
@testable import TrackrKit

struct ServerAddressTests {
    @Test(arguments: [
        ("trackr.example.com", "https://trackr.example.com"),
        ("  https://trackr.example.com/// ", "https://trackr.example.com"),
        ("http://localhost:5173", "http://localhost:5173"),
        ("example.com/trackr/", "https://example.com/trackr"),
    ])
    func normalizes(input: String, expected: String) {
        #expect(ServerAddress.normalize(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "ftp://example.com", "https://"])
    func rejects(input: String) {
        #expect(ServerAddress.normalize(input) == nil)
    }
}
