import Foundation
import Testing
@testable import TrackrKit

struct GroupingTests {
    private func task(
        _ key: String, _ status: String = "todo", _ priority: String = "none",
        project: String = "P", due: String? = nil, title: String? = nil, assignees: [String]? = nil
    ) throws -> API.Task {
        var fields: [String: Any] = [
            "id": key, "uuid": key, "title": title ?? key, "status": status, "priority": priority, "project": project,
        ]
        fields["due"] = due
        fields["assignees"] = assignees
        return try JSONDecoder().decode(API.Task.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private func ticket(
        _ key: String, _ status: String = "open", _ priority: String = "medium",
        org: String = "o1", category: String? = nil, lastMessageAt: String? = nil
    ) throws -> API.Ticket {
        var fields: [String: Any] = [
            "id": key, "displayId": key, "orgId": org, "orgName": "Org \(org)", "subject": key,
            "status": status, "priority": priority,
        ]
        fields["category"] = category
        fields["lastMessageAt"] = lastMessageAt
        return try JSONDecoder().decode(API.Ticket.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    // MARK: Tasks

    @Test func taskStatusBucketsInWorkflowOrder() throws {
        let tasks = try [task("A-1", "todo"), task("A-2", "done"), task("A-3", "in_progress"), task("A-4", "backlog")]
        let buckets = Bucket.make(tasks, by: .status)
        #expect(buckets.map(\.kind) == [.taskStatus(.inProgress), .taskStatus(.todo), .taskStatus(.backlog), .taskStatus(.done)])
        #expect(buckets.map(\.kind.isCollapsedByDefault) == [false, false, false, true])
    }

    @Test func projectBucketsUseNamesSortedByName() throws {
        let tasks = try [task("B-1", project: "SIWEB"), task("A-1", project: "MOBILE"), task("B-2", project: "SIWEB")]
        let titles = GroupTitles(projectNames: ["SIWEB": "Checkout", "MOBILE": "Mobile App"])
        let buckets = Bucket.make(tasks, by: .project, titles: titles)
        #expect(buckets.map(\.title) == ["Checkout", "Mobile App"])
        #expect(buckets.first?.items.count == 2)
        #expect(Bucket.make(tasks, by: .project).map(\.title) == ["MOBILE", "SIWEB"])
    }

    @Test func assigneeBucketsByNameThenUnassigned() throws {
        let users = ["u1": API.DisplayUser(name: "Zoe", color: ""), "u2": API.DisplayUser(name: "Ann", color: "")]
        let tasks = try [task("A-1", assignees: ["u1", "u2"]), task("A-2", assignees: []), task("A-3")]
        let buckets = Bucket.make(tasks, by: .assignee, titles: GroupTitles(users: users))
        #expect(buckets.map(\.title) == ["Ann", "Zoe", "Unassigned"])
        #expect(buckets.last?.items.map(\.key) == ["A-2", "A-3"])
    }

    @Test func priorityBucketsUrgentFirst() throws {
        let tasks = try [task("A-1", "todo", "low"), task("A-2", "todo", "urgent")]
        #expect(Bucket.make(tasks, by: .priority).map(\.kind) == [.priority(.urgent), .priority(.low)])
    }

    @Test func tasksSortByPriorityThenDueThenKey() throws {
        let tasks = try [
            task("A-10", "todo", "low"),
            task("A-2", "todo", "low"),
            task("A-3", "todo", "low", due: "2026-12-01"),
            task("A-4", "todo", "urgent"),
            task("A-5", "todo", "low", due: "2026-11-30"),
        ]
        let keys = Bucket.make(tasks, by: .none).first?.items.map(\.key)
        #expect(keys == ["A-4", "A-5", "A-3", "A-2", "A-10"])
    }

    @Test func searchMatchesTitleAndKey() throws {
        let tasks = try [task("SIWEB-1", title: "Fix sync"), task("MOB-2", title: "Login")]
        #expect(tasks.filter { $0.matches(search: "sync") }.map(\.key) == ["SIWEB-1"])
        #expect(tasks.filter { $0.matches(search: "mob") }.map(\.key) == ["MOB-2"])
        #expect(tasks.filter { $0.matches(search: " ") }.count == 2)
    }

    // MARK: Tickets

    @Test func ticketStatusBucketsInWebOrder() throws {
        let tickets = try [ticket("T-1", "resolved"), ticket("T-2", "waiting_on_customer"), ticket("T-3", "open")]
        let buckets = Bucket.make(tickets, by: .status)
        #expect(buckets.map(\.kind) == [.ticketStatus(.open), .ticketStatus(.waitingOnCustomer), .ticketStatus(.resolved)])
        #expect(buckets.last?.kind.isCollapsedByDefault == true)
    }

    @Test func ticketsByOrganizationAndCategory() throws {
        let tickets = try [ticket("T-1", org: "b", category: "billing"), ticket("T-2", org: "a", category: "technical_issue")]
        let titles = GroupTitles(organizationNames: ["a": "Acme", "b": "Beta"])
        #expect(Bucket.make(tickets, by: .organization, titles: titles).map(\.title) == ["Acme", "Beta"])
        #expect(Bucket.make(tickets, by: .category).map(\.kind) == [.category(.billing), .category(.technicalIssue)])
    }

    @Test func ticketsSortByPriorityThenRecentActivity() throws {
        let tickets = try [
            ticket("T-1", "open", "low", lastMessageAt: "2026-11-25T10:00:00Z"),
            ticket("T-2", "open", "urgent", lastMessageAt: "2026-11-20T10:00:00Z"),
            ticket("T-3", "open", "low", lastMessageAt: "2026-11-25T12:00:00Z"),
        ]
        #expect(Bucket.make(tickets, by: .none).first?.items.map(\.key) == ["T-2", "T-3", "T-1"])
    }

    @Test func ticketDecodesDisplayIdAsKey() throws {
        let t = try ticket("SIWEB-7", "waiting_on_agent", "urgent", category: "technical_issue")
        #expect(t.key == "SIWEB-7")
        #expect(t.ticketStatus == .waitingOnAgent)
        #expect(t.ticketCategory == .technicalIssue)
    }
}
