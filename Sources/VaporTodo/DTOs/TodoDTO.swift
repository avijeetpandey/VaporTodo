import Vapor
import Foundation

struct CreateTodoRequest: Content {
    let title: String
    let isCompleted: Bool?
}

extension CreateTodoRequest: Validatable {
    static func validations(_ validations: inout Validations) {
        validations.add("title", as: String.self, is: !.empty && .count(1...500))
    }
}

struct UpdateTodoRequest: Content {
    let title: String?
    let isCompleted: Bool?
}

struct TodoResponse: Content {
    let id: UUID
    let title: String
    let isCompleted: Bool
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
            createdAt: self.createdAt,
            updatedAt: self.updatedAt
        )
    }
}
