import Foundation
import Testing
@testable import TrackrKit

struct MentionTests {
    @Test func segmentsMentionsAndRefsInOrder() {
        let body = "Hi @[Anna Berg](u1), siehe ~[WEB-12](task:t-uuid) und ~[x](foo:y)."
        #expect(RichTokens.segments(body) == [
            .text("Hi "),
            .mention(id: "u1", name: "Anna Berg"),
            .text(", siehe "),
            .ref(type: .task, id: "t-uuid", display: "WEB-12"),
            .text(" und ~[x](foo:y)."),
        ])
        #expect(RichTokens.plain(body) == "Hi @Anna Berg, siehe WEB-12 und ~[x](foo:y).")
        #expect(!RichTokens.containsTokens("plain [link](https://x.y)"))
    }

    @Test func findsTriggerAtCaret() throws {
        let text = "Hallo @an"
        let query = try #require(MentionDraft.query(in: text, caret: (text as NSString).length))
        #expect(query.kind == .mention)
        #expect(query.text == "an")
        #expect(query.range == NSRange(location: 6, length: 3))

        // Mid-text caret, `!` ref trigger, empty query.
        let refs = "siehe ! bitte"
        let ref = try #require(MentionDraft.query(in: refs, caret: 7))
        #expect(ref.kind == .ref)
        #expect(ref.text.isEmpty)

        #expect(MentionDraft.query(in: "mail a@b", caret: 8) == nil)
        #expect(MentionDraft.query(in: "Super!", caret: 6) == nil)
        #expect(MentionDraft.query(in: "@anna berg", caret: 10) == nil)
    }

    @Test func serializesPicksBackToTokens() {
        var draft = MentionDraft()
        let anna = API.MentionUser(id: "u1", name: "Anna", color: "#000")
        let annaBerg = API.MentionUser(id: "u2", name: "Anna Berg", color: "#000")
        var text = "@An"
        (text, _) = draft.insertMention(anna, replacing: NSRange(location: 0, length: 3), in: text)
        #expect(text == "@Anna ")
        text += "und @"
        (text, _) = draft.insertMention(annaBerg, replacing: NSRange(location: 10, length: 1), in: text)
        #expect(text == "@Anna und @Anna Berg ")

        let ref = API.RefCandidate(type: "ticket", id: "k1", title: "Login", subtitle: nil, displayId: "SGP-2")
        let caretText = text + "!sg"
        let inserted = draft.insertRef(ref, replacing: NSRange(location: (text as NSString).length, length: 3), in: caretText)
        text = inserted?.text ?? text
        text += "@Annabell bleibt"
        #expect(draft.serialized(text) == "@[Anna](u1) und @[Anna Berg](u2) ~[SGP-2](ticket:k1) @Annabell bleibt")

        draft.prune("nur noch @Anna Berg")
        #expect(draft.picks.map(\.display) == ["@Anna", "@Anna Berg"])
        draft.prune("weg")
        #expect(draft.picks.isEmpty)
    }

    @Test func restoresStoredBodyForEditing() {
        let stored = "Bitte @[Anna](u1) ansehen: ~[WEB-12](task:t1)."
        let (text, draft) = MentionDraft.restoring(stored)
        #expect(text == "Bitte @Anna ansehen: WEB-12.")
        #expect(draft.serialized(text) == stored)
        // A renamed user comes back under the current name.
        let (renamed, again) = MentionDraft.restoring(stored) { $0 == "u1" ? "Anna Berg" : nil }
        #expect(renamed == "Bitte @Anna Berg ansehen: WEB-12.")
        #expect(again.serialized(renamed) == stored)
    }

    @Test func decodesDetailMentionDirectory() throws {
        let json = #"{"id":"u1","name":"Anna","color":"hsl(1 55% 60%)","internal":true}"#
        let user = try JSONDecoder().decode(API.MentionUser.self, from: Data(json.utf8))
        #expect(user.isInternal)
        let refs = #"{"results":[{"type":"task","id":"t1","title":"X","subtitle":null,"url":"/tasks","displayId":"WEB-1"},{"type":"wiki","id":"w","title":"W","subtitle":null,"url":"/wiki/w"}]}"#
        let decoded = try JSONDecoder().decode(API.SearchResults.self, from: Data(refs.utf8))
        #expect(decoded.results.compactMap(\.refType) == [.task])
    }
}
