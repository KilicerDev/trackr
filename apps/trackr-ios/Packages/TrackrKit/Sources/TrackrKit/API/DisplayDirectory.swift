/// Name + color for a user id from a detail response: the authors
/// directory, else the assignable people (someone assigned on this device
/// isn't in `authors` until the next load).
public protocol DisplayDirectory {
    var authors: [String: API.DisplayUser] { get }
    var assignableUsers: [API.PickerUser] { get }
    var mentionUsers: [API.MentionUser]? { get }
}

extension DisplayDirectory {
    public func displayUser(_ id: String) -> API.DisplayUser? {
        if let author = authors[id] { return author }
        if let picker = assignableUsers.first(where: { $0.id == id }) {
            return API.DisplayUser(name: picker.name, color: picker.color)
        }
        return mentionUsers?.first { $0.id == id }.map { API.DisplayUser(name: $0.name, color: $0.color) }
    }
}

extension API.TaskDetail: DisplayDirectory {}
extension API.TicketDetail: DisplayDirectory {}
