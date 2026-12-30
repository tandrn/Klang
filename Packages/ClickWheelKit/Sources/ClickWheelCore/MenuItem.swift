import Foundation

public struct MenuItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public var title: String { id < 10 ? "Item 0\(id)" : "Item \(id)" }
    public init(id: Int) { self.id = id }
}
