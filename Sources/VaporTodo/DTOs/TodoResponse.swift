import Vapor
import Foundation

struct TodoResponse: Content {
    let id: UUID
    let title: String
    let isCompleted: Bool
    let description: String?
    let parentId: UUID?
    let dueDate: Date?
    let recurrenceRule: String?
    let createdAt: Date?
    let updatedAt: Date?
}

extension Todo {
    func toResponse() throws -> TodoResponse {
        guard let id = self.id else {
            throw Abort(.internalServerError, reason: "Todo is missing an ID.")
        }
        return TodoResponse(
            id: id,
            title: self.title,
            isCompleted: self.isCompleted,
            description: self.description,
            parentId: self.$parent.id,
            dueDate: self.dueDate,
            recurrenceRule: self.recurrenceRule,
            createdAt: self.createdAt,
            updatedAt: self.updatedAt
        )
    }
}
