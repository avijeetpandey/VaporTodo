import Vapor
import Foundation

struct UpdateTodoRequest: Content {
    let title: String?
    let isCompleted: Bool?
    let description: String?
    let dueDate: Date?
    let recurrenceRule: String?

    init(
        title: String? = nil,
        isCompleted: Bool? = nil,
        description: String? = nil,
        dueDate: Date? = nil,
        recurrenceRule: String? = nil
    ) {
        self.title = title
        self.isCompleted = isCompleted
        self.description = description
        self.dueDate = dueDate
        self.recurrenceRule = recurrenceRule
    }
}
