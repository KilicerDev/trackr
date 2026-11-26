import Testing
@testable import TrackrKit

struct ProjectKeyTests {
    @Test func suggestsLikeTheWeb() {
        #expect(ProjectKey.suggest(from: "Kunden Portal Relaunch") == "KPR")
        #expect(ProjectKey.suggest(from: "Askania") == "ASKAN")
        #expect(ProjectKey.suggest(from: "H&G Hochbau") == "HH")
        #expect(ProjectKey.suggest(from: "  ") == "")
    }

    @Test func normalizesLikeTheServer() {
        #expect(ProjectKey.normalize("kpr-2026") == "KPR20")
        #expect(ProjectKey.normalize("äb c") == "BC")
    }
}
