/// Which collapsible groups the user has opened or closed, on top of each
/// group's default (e.g. Done starts folded). Session-only.
struct FoldState {
    private var toggled: Set<String> = []

    func isFolded(_ id: String, byDefault folded: Bool) -> Bool {
        toggled.contains(id) != folded
    }

    mutating func toggle(_ id: String) {
        toggled.formSymmetricDifference([id])
    }
}
