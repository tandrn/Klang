public struct WheelState: Equatable, Sendable {
    public let items: [MenuItem]
    public private(set) var selection = 0
    public private(set) var detail: MenuItem?

    public init(count: Int = 50) {
        items = (0..<max(0, count)).map { MenuItem(id: $0 + 1) }
    }

    /// True exactly when the selected index changed.
    @discardableResult
    public mutating func scroll(by delta: Int) -> Bool {
        guard detail == nil, !items.isEmpty else { return false }
        let next = min(items.count - 1, max(0, selection + delta))
        guard next != selection else { return false }
        selection = next
        return true
    }

    public mutating func select() {
        guard detail == nil, items.indices.contains(selection) else { return }
        detail = items[selection]
    }

    public mutating func menu() { detail = nil }
}
