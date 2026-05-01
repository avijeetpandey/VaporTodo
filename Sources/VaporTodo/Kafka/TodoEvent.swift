import Foundation

struct TodoEvent: Codable, Sendable {
    enum EventType: String, Codable, Sendable {
        case created = "todo.created"
        case updated = "todo.updated"
        case deleted = "todo.deleted"
        case dependencyAdded = "todo.dependency.added"
        case dependencyRemoved = "todo.dependency.removed"
    }

    let eventType: EventType
    let todoID: UUID
    let occurredAt: Date
    let title: String?
    let isCompleted: Bool?
    let description: String?

    init(
        eventType: EventType,
        todoID: UUID,
        title: String? = nil,
        isCompleted: Bool? = nil,
        description: String? = nil
    ) {
        self.eventType = eventType
        self.todoID = todoID
        self.occurredAt = Date()
        self.title = title
        self.isCompleted = isCompleted
        self.description = description
    }
}
